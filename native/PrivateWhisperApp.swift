import AppKit
import ApplicationServices
import AVFoundation
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var worker: Process?
    var workerInput: FileHandle?
    var targetPID: pid_t?
    var startItem: NSMenuItem?
    var stopItem: NSMenuItem?

    func setMenuIcon(_ name: String) {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: "Private Whisper") else { return }
        image.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.title = ""
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setMenuIcon("waveform")

        let menu = NSMenu()
        startItem = NSMenuItem(title: "Start Recording", action: #selector(startRecordingFromMenu), keyEquivalent: "")
        stopItem = NSMenuItem(title: "Stop & Save", action: #selector(stopRecordingFromMenu), keyEquivalent: "")
        menu.addItem(startItem!)
        menu.addItem(stopItem!)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Open Recordings", action: #selector(openRecordings), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        stopItem?.isHidden = true

        startWorker()
        requestAccessibilityTrust()
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async {
                if !granted {
                    self.presentAlert(
                        "Microphone access is required",
                        "Allow Private Whisper to use the microphone in System Settings > Privacy & Security > Microphone."
                    )
                }
            }
        }
    }

    func requestAccessibilityTrust() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
        _ = CGRequestListenEventAccess()
    }


    func startWorker() {
        let repo = ProcessInfo.processInfo.environment["PRIVATE_WHISPER_REPO"]
            ?? "/Users/uvaishbakaliya/Documents/code_base/private_whisper"
        let python = repo + "/.venv/bin/python"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-m", "app.worker"]
        process.currentDirectoryURL = URL(fileURLWithPath: repo)

        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            if let text = String(data: data, encoding: .utf8) {
                for line in text.split(separator: "\n") {
                    self?.handleWorkerLine(String(line))
                }
            }
        }

        do {
            try process.run()
            worker = process
            workerInput = input.fileHandleForWriting
        } catch {
            presentAlert("Private Whisper could not start", error.localizedDescription)
        }
    }

    func sendToWorker(_ command: String) {
        print("Private Whisper: sending", command)
        try? command.write(toFile: "/tmp/private-whisper-command", atomically: true, encoding: .utf8)
        guard workerInput != nil else {
            presentAlert("Recording could not start", "The transcription worker is not ready.")
            return
        }
        workerInput?.write((command + "\n").data(using: .utf8)!)
    }

    @objc func startRecordingFromMenu() {
        targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        setMenuIcon("record.circle")
        sendToWorker("START")
    }

    @objc func stopRecordingFromMenu() {
        setMenuIcon("waveform")
        sendToWorker("STOP")
    }

    func handleWorkerLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = message["type"] as? String else { return }

        DispatchQueue.main.async {
            if type == "ready" {
                self.setMenuIcon("waveform")
            } else if type == "status", let text = message["text"] as? String {
                self.setMenuIcon(text == "Recording" ? "record.circle" : "waveform")
                self.startItem?.isHidden = text == "Recording"
                self.stopItem?.isHidden = text != "Recording"
            } else if type == "partial", let text = message["text"] as? String {
                self.insertText(text)
            } else if type == "final", let text = message["text"] as? String {
                self.insertText(text)
            } else if type == "text", let text = message["text"] as? String {
                self.insertText(text)
                self.setMenuIcon("waveform")
            } else if type == "session", let wav = message["wav"] as? String {
                print("Private Whisper saved:", wav)
            }
        }
    }

    @objc func openRecordings() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/PrivateWhisper/Recordings")
        NSWorkspace.shared.open(url)
    }

    func startRecordingWithHotkey() {
        targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        setMenuIcon("record.circle")
        sendToWorker("START")
    }

    func stopRecordingWithHotkey() {
        setMenuIcon("waveform")
        sendToWorker("STOP")
    }

    func insertText(_ text: String) {
        if !AXIsProcessTrusted() {
            requestAccessibilityTrust()
            return
        }
        if let targetPID,
           let app = NSRunningApplication(processIdentifier: targetPID) {
            app.activate(options: [])
            Thread.sleep(forTimeInterval: 0.35)
        }

        Array(text.utf16).withUnsafeBufferPointer { buffer in
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let address = buffer.baseAddress else { return }
            down.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: address)
            down.post(tap: .cghidEventTap)
            guard let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return }
            up.post(tap: .cghidEventTap)
        }
    }

    func presentAlert(_ title: String, _ message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.runModal()
        }
    }
}

@main
struct PrivateWhisperMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
