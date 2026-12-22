import AppKit
import ApplicationServices
import AVFoundation
import Foundation

private extension String {
    func appendLineToURL(fileURL: URL) {
        guard let data = (self + "\n").data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: fileURL.path),
           let handle = try? FileHandle(forWritingTo: fileURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: fileURL)
        }
    }
}

private func optionKeyTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else {
        return Unmanaged.passUnretained(event)
    }
    let app = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        "EVENT TAP DISABLED: \(type.rawValue)\n".appendLineToURL(
            fileURL: URL(fileURLWithPath: "/tmp/private-whisper-hotkey.log")
        )
        if let eventTap = app.eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    guard type == .flagsChanged else {
        return Unmanaged.passUnretained(event)
    }

    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags.rawValue
    "FLAGS_CHANGED keyCode=\(keyCode) flags=\(flags)\n".appendLineToURL(
        fileURL: URL(fileURLWithPath: "/tmp/private-whisper-hotkey.log")
    )

    guard keyCode == 58 || keyCode == 61 else {
        return Unmanaged.passUnretained(event)
    }
    let held = event.flags.contains(.maskAlternate)
    if held {
        let wasEmpty = app.heldOptionKeyCodes.isEmpty
        app.heldOptionKeyCodes.insert(keyCode)
        guard wasEmpty else {
            return Unmanaged.passUnretained(event)
        }
        DispatchQueue.main.async {
            app.startRecordingFromHotkey()
        }
    } else {
        app.heldOptionKeyCodes.remove(keyCode)
        guard app.heldOptionKeyCodes.isEmpty else {
            return Unmanaged.passUnretained(event)
        }
        DispatchQueue.main.async {
            app.stopRecordingFromHotkey()
        }
    }
    return Unmanaged.passUnretained(event)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var worker: Process?
    var workerInput: FileHandle?
    var targetPID: pid_t?
    var startItem: NSMenuItem?
    var stopItem: NSMenuItem?
    var stateMenuItem: NSMenuItem?
    var heldOptionKeyCodes: Set<Int64> = []
    var eventTap: CFMachPort?
    var runLoopSource: CFRunLoopSource?
    var eventTapRetryTimer: Timer?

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
        stateMenuItem = NSMenuItem(title: "Idle", action: nil, keyEquivalent: "")
        menu.addItem(stateMenuItem!)
        menu.addItem(NSMenuItem.separator())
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
                self.startOptionKeyMonitor()
            }
        }
    }

    func requestAccessibilityTrust() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
        _ = CGRequestListenEventAccess()
    }

    func startOptionKeyMonitor() {
        let logURL = URL(fileURLWithPath: "/tmp/private-whisper-hotkey.log")
        "STARTING EVENT TAP\n".appendLineToURL(fileURL: logURL)
        let listenAccess = CGPreflightListenEventAccess()
        "LISTEN EVENT ACCESS PREFLIGHT=\(listenAccess)\n".appendLineToURL(fileURL: logURL)
        if !listenAccess {
            let requested = CGRequestListenEventAccess()
            "LISTEN EVENT ACCESS REQUESTED=\(requested)\n".appendLineToURL(fileURL: logURL)
        }

        let mask = 1 << CGEventType.flagsChanged.rawValue
        let userInfo = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        eventTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: optionKeyTapCallback,
            userInfo: userInfo
        )
        guard let eventTap else {
            "EVENT TAP CREATION FAILED\n".appendLineToURL(fileURL: logURL)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.stateMenuItem?.title = "Enable Input Monitoring"
                if self.eventTapRetryTimer == nil {
                    self.eventTapRetryTimer = Timer.scheduledTimer(
                        withTimeInterval: 2,
                        repeats: true
                    ) { [weak self] _ in
                        guard let self, self.eventTap == nil else {
                            self?.eventTapRetryTimer?.invalidate()
                            self?.eventTapRetryTimer = nil
                            return
                        }
                        self.startOptionKeyMonitor()
                    }
                }
            }
            return
        }
        "EVENT TAP CREATED SUCCESSFULLY\n".appendLineToURL(fileURL: logURL)
        eventTapRetryTimer?.invalidate()
        eventTapRetryTimer = nil
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            CGEvent.tapEnable(tap: eventTap, enable: true)
            "EVENT TAP ENABLED\n".appendLineToURL(fileURL: logURL)
        }
    }


    func startWorker() {
        let repo = ProcessInfo.processInfo.environment["PRIVATE_WHISPER_REPO"]
            ?? NSHomeDirectory() + "/.local/share/private_whisper"
        let python = repo + "/.venv/bin/python"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-m", "private_whisper.worker"]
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
        stateMenuItem?.title = "Listening"
        sendToWorker("START")
    }

    @objc func stopRecordingFromMenu() {
        setMenuIcon("ellipsis.circle")
        stateMenuItem?.title = "Processing"
        sendToWorker("STOP")
    }

    func startRecordingFromHotkey() {
        targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        setMenuIcon("record.circle")
        stateMenuItem?.title = "Listening"
        startItem?.isHidden = true
        stopItem?.isHidden = false
        sendToWorker("START")
    }

    func stopRecordingFromHotkey() {
        setMenuIcon("ellipsis.circle")
        stateMenuItem?.title = "Processing"
        sendToWorker("STOP")
    }

    func handleWorkerLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = message["type"] as? String else { return }

        DispatchQueue.main.async {
            if type == "ready" {
                self.setMenuIcon("waveform")
                self.stateMenuItem?.title = "Idle"
            } else if type == "status", let text = message["text"] as? String {
                self.setMenuIcon(text == "Recording" ? "record.circle" : "waveform")
                self.startItem?.isHidden = text == "Recording"
                self.stopItem?.isHidden = text != "Recording"
                self.stateMenuItem?.title = text == "Recording" ? "Listening" : "Idle"
            } else if type == "partial", let text = message["text"] as? String {
                self.insertText(text)
            } else if type == "final", let text = message["text"] as? String {
                let replace = message["replace"] as? String
                self.insertFinalText(text, replaceWith: replace)
            } else if type == "text", let text = message["text"] as? String {
                self.insertText(text)
                self.setMenuIcon("waveform")
            } else if type == "session", let wav = message["wav"] as? String {
                print("Private Whisper saved:", wav)
                self.setMenuIcon("checkmark.circle")
                self.stateMenuItem?.title = "Saved"
                self.startItem?.isHidden = false
                self.stopItem?.isHidden = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    self.setMenuIcon("waveform")
                    self.stateMenuItem?.title = "Idle"
                }
            }
        }
    }

    @objc func openRecordings() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/PrivateWhisper/Recordings")
        NSWorkspace.shared.open(url)
    }

    func insertText(_ text: String) {
        if !AXIsProcessTrusted() {
            requestAccessibilityTrust()
            return
        }
        if let targetPID,
           let app = NSRunningApplication(processIdentifier: targetPID) {
            app.activate(options: [])
            Thread.sleep(forTimeInterval: 0.15)
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func insertFinalText(_ text: String, replaceWith oldText: String?) {
        if let oldText, !oldText.isEmpty {
            for _ in oldText {
                guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 51, keyDown: true),
                      let up = CGEvent(keyboardEventSource: nil, virtualKey: 51, keyDown: false) else { continue }
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
        }
        insertText(text)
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
