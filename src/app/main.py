"""Hold Right Command, speak, release: proofread text is pasted at your cursor."""
import queue
import subprocess
import time
from pathlib import Path

import numpy as np
import sounddevice as sd
import mlx.core as mx
from parakeet_mlx import from_pretrained
from parakeet_mlx.audio import get_logmel
from pynput import keyboard

from app.proofread import proofread

HOTKEY = keyboard.Key.cmd_r
RATE = 16000


def paste(text, kb):
    old = subprocess.run(["pbpaste"], capture_output=True).stdout
    subprocess.run(["pbcopy"], input=text.encode("utf-8"))
    time.sleep(0.05)
    with kb.pressed(keyboard.Key.cmd):
        kb.press("v")
        kb.release("v")
    time.sleep(0.3)
    subprocess.run(["pbcopy"], input=old)


def main():
    chunks, jobs = [], queue.Queue()
    recording = False

    def on_audio(data, frames, time_info, status):
        if recording:
            chunks.append(data[:, 0].copy())

    def on_press(key):
        nonlocal recording
        if key == HOTKEY and not recording:
            chunks.clear()
            recording = True
            print("Listening...")

    def on_release(key):
        nonlocal recording
        if key == HOTKEY and recording:
            recording = False
            if chunks:
                jobs.put(np.concatenate(chunks))

    model = from_pretrained("mlx-community/parakeet-tdt-0.6b-v3")
    kb = keyboard.Controller()
    try:
        with sd.InputStream(samplerate=RATE, channels=1, dtype="float32",
                            callback=on_audio):
            keyboard.Listener(on_press=on_press, on_release=on_release).start()
            print("Ready. Hold Right Command to dictate. Ctrl+C to quit.")
            while True:
                try:
                    audio = jobs.get(timeout=0.2)
                except queue.Empty:
                    continue
                if len(audio) < RATE * 0.3:
                    continue
                mel = get_logmel(mx.array(audio), model.preprocessor_config)
                text = model.generate(mel)[0].text.strip()
                if text:
                    fixed = proofread(text)
                    print("Heard: ", text)
                    print("Pasted:", fixed)
                    paste(fixed + " ", kb)
    except KeyboardInterrupt:
        print("\nStopped.")
