# Architecture

Private Whisper has two processes:

- `macos/PrivateWhisper/PrivateWhisperApp.swift` is the native macOS menu-bar app.
  It owns recording controls, menu state, text insertion, permissions, and the
  Python worker process.
- `src/private_whisper/worker.py` captures microphone audio, streams transcription,
  writes WAV/TXT session files, and emits worker messages over JSON lines.

The native app receives worker messages and inserts live/final text into the
currently active macOS application. The source package also contains the
proofreading guard and conservative ONNX grammar model integration.

## Recording flow

1. Start Recording creates a timestamped WAV and TXT session.
2. Audio is delivered to Parakeet streaming transcription.
3. Finalized text is emitted to the native app for insertion.
4. Stop & Save closes the files and writes the final proofread transcript.

## Directories

- `assets/icons/`: macOS app icon source and compiled ICNS
- `docs/`: architecture and project documentation
- `macos/`: native Swift app source
- `models/`: bundled grammar models and tokenizer
- `scripts/`: local macOS build/install scripts
- `src/private_whisper/`: Python worker and proofreading package
- `tests/`: focused unit tests
