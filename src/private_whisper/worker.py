"""Line-oriented microphone worker for the native macOS menu-bar app."""
import json
import queue
import sys
import threading
import time
import wave
from datetime import datetime
from pathlib import Path

import mlx.core as mx
import numpy as np
import sounddevice as sd
from parakeet_mlx import from_pretrained
from parakeet_mlx.audio import get_logmel

from private_whisper.proofread import proofread

RATE = 16000


def emit(message):
    print(json.dumps(message), flush=True)
    log_path = Path("/tmp/private-whisper-worker.log")
    with log_path.open("a", encoding="utf-8") as log_file:
        log_file.write(json.dumps(message) + "\n")


def read_wav_frames(path):
    with wave.open(str(path), "rb") as wav_file:
        return wav_file.readframes(wav_file.getnframes())


def main():
    recording = False
    audio_queue = queue.Queue()
    command_queue = queue.Queue()
    session_chunks = []
    wav_file = None
    wav_path = None
    text_path = None
    streaming = None
    live_text = ""
    live_audio_buffer = np.zeros(0, dtype=np.float32)
    command_path = Path("/tmp/private-whisper-command")
    model = from_pretrained("mlx-community/parakeet-tdt-0.6b-v3")

    def on_audio(data, frames, time_info, status):
        if status:
            emit({"type": "status", "text": f"Audio status: {status}"})
        if recording:
            audio_queue.put(data[:, 0].copy())

    def stdin_reader():
        for line in sys.stdin:
            command_queue.put(line.strip())
        command_queue.put("QUIT")

    def start_session():
        nonlocal recording, wav_file, wav_path, text_path, streaming, live_text, session_chunks, live_audio_buffer
        session_chunks = []
        live_text = ""
        live_audio_buffer = np.zeros(0, dtype=np.float32)
        output_dir = Path.home() / "Documents" / "PrivateWhisper" / "Recordings"
        output_dir.mkdir(parents=True, exist_ok=True)
        timestamp = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
        wav_path = output_dir / f"private-whisper_{timestamp}.wav"
        text_path = output_dir / f"private-whisper_{timestamp}.txt"
        wav_file = wave.open(str(wav_path), "wb")
        wav_file.setnchannels(1)
        wav_file.setsampwidth(2)
        wav_file.setframerate(RATE)
        emit({"type": "status", "text": "Recording"})
        streaming = model.transcribe_stream(context_size=(256, 256), depth=1)
        streaming.__enter__()
        recording = True

    def stop_session():
        nonlocal recording, wav_file, streaming, live_text
        recording = False
        if streaming is not None:
            streaming.__exit__(None, None, None)
            streaming = None
        if wav_file is not None:
            wav_file.close()
            wav_file = None
        text = ""
        if wav_path is not None:
            try:
                mel = get_logmel(
                    mx.array(np.frombuffer(
                        read_wav_frames(wav_path),
                        dtype="<i2",
                    ).astype(np.float32) / 32767.0),
                    model.preprocessor_config,
                )
                text = model.generate(mel)[0].text.strip()
                text = proofread(text)
            except Exception as exc:
                emit({"type": "status", "text": f"Final transcription failed: {exc}"})
        if not text:
            text = proofread(live_text.strip())
        if text:
            emit({
                "type": "final",
                "text": text + " ",
                "replace": live_text,
            })
        if text_path is not None:
            text_path.write_text(text + ("\n" if text else ""), encoding="utf-8")
        emit({
            "type": "session",
            "wav": str(wav_path) if wav_path is not None else "",
            "txt": str(text_path) if text_path is not None else "",
        })
        live_text = ""

    stream = sd.InputStream(
        samplerate=RATE,
        channels=1,
        dtype="float32",
        callback=on_audio,
        device=0,
    )
    stream.start()
    emit({"type": "ready"})
    threading.Thread(target=stdin_reader, daemon=True).start()

    while True:
        command = None
        if command_path.exists():
            try:
                command = command_path.read_text(encoding="utf-8").strip()
                command_path.unlink(missing_ok=True)
            except Exception as exc:
                emit({"type": "status", "text": f"Command file error: {exc}"})
        else:
            try:
                command = command_queue.get_nowait()
            except queue.Empty:
                command = None

        if command == "START":
            if not recording:
                start_session()
        elif command == "STOP":
            if recording:
                stop_session()
        elif command == "QUIT":
            break

        audio_blocks = []
        while True:
            try:
                audio_blocks.append(audio_queue.get_nowait())
            except queue.Empty:
                break

        if recording and audio_blocks:
            block = np.concatenate(audio_blocks).astype(np.float32)
            pcm = np.clip(block, -1.0, 1.0)
            pcm16 = (pcm * 32767).astype("<i2")
            if wav_file is not None:
                wav_file.writeframes(pcm16.tobytes())
            session_chunks.append(block.copy())

            if streaming is not None:
                live_audio_buffer = np.concatenate((live_audio_buffer, block))
                if len(live_audio_buffer) >= RATE:
                    streaming.add_audio(mx.array(live_audio_buffer))
                    mx.eval()
                    live_audio_buffer = np.zeros(0, dtype=np.float32)
                    finalized = "".join(
                        token.text
                        for token in streaming.finalized_tokens
                        if token.text
                    ).strip()
                    if finalized and len(finalized) > len(live_text):
                        new_text = finalized[len(live_text):]
                        live_text = finalized
                        emit({"type": "partial", "text": new_text})

        time.sleep(0.05)

    stream.stop()
    stream.close()


if __name__ == "__main__":
    main()
