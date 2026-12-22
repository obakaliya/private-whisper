# Private Whisper

Private Whisper is a macOS dictation tool that transcribes speech locally and
pastes the corrected text into the app currently under your cursor.

Open the menu bar app and choose **Start Recording**. Speak, then choose
**Stop & Save**. The transcribed text
is proofread locally and inserted into the currently active app. Speech is
processed with a local MLX transcription model and a bundled ONNX grammar
model applies conservative, safety-checked corrections.

## Features

- Persistent native macOS menu-bar app
- Hold either Option key to record and release to stop
- Manual menu recording with Start and Stop & Save actions
- Automatic transcription after Stop & Save
- Live finalized-text insertion as audio is processed
- WAV and text session files in `Documents/PrivateWhisper/Recordings`
- Local grammar correction for a limited set of spelling and word-choice errors
- Direct text insertion into the active macOS app
- No audio-upload or cloud transcription step

## How It Works

1. `sounddevice` captures mono audio at 16 kHz while recording is active.
2. Parakeet MLX transcribes the recorded audio.
3. The bundled ONNX tokenizer and grammar model proofread the transcription.
4. Private Whisper inserts the corrected text at the active cursor position.
5. With live dictation enabled, stable finalized text is inserted as it becomes
   available. Draft text is held back to avoid flicker and duplicate insertion.
6. Choosing Stop & Save stops and archives the session as WAV and TXT files.

## Requirements

- macOS on Apple silicon
- Python 3.13 or newer
- [uv](https://docs.astral.sh/uv/)
- Microphone access
- An internet connection the first time the Parakeet model is downloaded

## Installation

### One-command macOS install

```bash
curl -fsSL https://raw.githubusercontent.com/obakaliya/private_whisper/main/scripts/install.sh | bash
```

The installer verifies macOS and Apple silicon, installs `uv` if needed,
downloads Private Whisper to `~/.local/share/private_whisper`, installs
dependencies, builds `/Applications/Private Whisper.app`, and starts it.

To keep a local checkout:

```bash
git clone https://github.com/obakaliya/private_whisper.git
cd private_whisper
./scripts/install.sh
```

## Usage

Open **Private Whisper** from `/Applications`.

The first run may take longer while
`mlx-community/parakeet-tdt-0.6b-v3` is downloaded and loaded.

Once the Private Whisper menu-bar icon appears:

1. Place the cursor in a text field.
2. Hold either the left or right Option key.
3. Speak.
4. Release Option to stop and transcribe.

The finalized transcription is inserted into the active app as it becomes ready.
Recordings shorter than 0.3 seconds are ignored.

The menu-bar icon changes to a recording symbol while recording.

You can also use the menu controls to start and stop manually. Recordings are
stored under:

```text
~/Documents/PrivateWhisper/Recordings
```

Each session produces:

- A 16 kHz mono `.wav` file containing the complete recording
- A `.txt` file containing finalized transcription

## Diarization and other speakers

Private Whisper currently transcribes the complete microphone recording. It
does not identify or remove other speakers yet. The saved WAV file is the input
for a later diarization step.

## Install
Build and reinstall the native app:

```bash
./scripts/install-app.sh
```

The installer also copies the app to `/Applications/Private Whisper.app`.
You can start or quit it like a normal macOS app.

The app appears in the Dock and menu bar after installation.

## macOS Microphone Permission

Allow Microphone access for Private Whisper or the terminal/Python environment
when macOS prompts for it.

Allow Accessibility access so the app can insert transcribed text into the
active application.

Allow Input Monitoring access for Private Whisper so it can detect the left
and right Option keys.

## Project Structure

```text
src/private_whisper/
  worker.py      Microphone capture and transcription worker
  proofread.py   Local ONNX grammar correction and change guard
  __main__.py    Worker module entry point
macos/PrivateWhisper/
  PrivateWhisperApp.swift  Native menu-bar app and recording menu
assets/icons/
  AppIcon.icns
  app-icon.svg
tests/
  test_proofread.py
models/grammar/  Bundled grammar ONNX models and tokenizer
scripts/          Native app builder and installer
pyproject.toml  Project metadata and dependencies
```

## Development

Common project tasks:

```bash
make setup
make test
make build
make run
make clean
```

Rebuild and launch the app directly:

```bash
./scripts/install-app.sh
open -n -a "/Applications/Private Whisper.app"
```

There is currently no automated test suite or lint configuration.