# Security and privacy

## What Echo does with your data

- **Audio** is recorded to `~/Library/Application Support/Echo/recordings` and deleted once it has been transcribed. If transcription fails, the audio is kept so you don't lose the call.
- **Transcripts** are saved as plain text in `~/Library/Application Support/Echo/Calls`. The folder is readable only by your user account (`0700`) and each file only by you (`0600`).
- **Calendar** access is read-only. It is used for the next-meeting label and to suggest a name for each call.
- **Network:** the app itself makes no network connections. Only `scripts/install.sh` uses the internet, to install whisper.cpp with Homebrew and to download the speech models from Hugging Face.

## How it is protected

- Built from source on your own Mac, so you can read every line that runs.
- Signed with the hardened runtime, with only two entitlements: microphone and calendars.
- Speech models are checked against pinned SHA-256 fingerprints before use. A file that doesn't match is deleted.
- Downloads are HTTPS only (TLS 1.2 or later), and redirects to plain HTTP are refused.
- The speech engine is started directly with fixed arguments, never through a shell, so a file name can't inject commands.
- Settings are stored with `UserDefaults`. No passwords, keys or tokens are used or stored.

## Reporting a problem

Please open a private security advisory on GitHub (Security > Report a vulnerability) instead of a public issue.
