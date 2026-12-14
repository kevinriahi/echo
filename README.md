# Echo

A free, private meeting recorder for the Mac menu bar. Echo records both sides of any call (Zoom, Meet, Teams, a browser, anything that plays sound), transcribes it on your Mac with Whisper, and saves a clean transcript with names and timestamps.

Nothing leaves your Mac. There are no accounts, servers or subscriptions.

- **Next meeting in the menu bar.** Echo shows the next meeting from your calendar with a countdown, for example `Mike Smith  in 53m`.
- **Today and tomorrow at a glance.** Click the icon to see every meeting with its time. Click one to join its Zoom, Meet or Teams call.
- **Both sides, kept apart.** Your mic and the other person's audio are recorded as separate tracks, so the transcript knows who said what.
- **Named from your calendar.** When you stop, Echo suggests a name from the meeting that was on at the time.
- **Health checks.** The badge turns orange if your mic or the other side goes silent, so you don't find out afterwards.

## Install

You need macOS 14 or later, [Homebrew](https://brew.sh) and Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/kevinriahi/echo.git
cd echo
scripts/install.sh
```

The installer sets up the open-source speech engine ([whisper.cpp](https://github.com/ggml-org/whisper.cpp)), downloads the speech models (about 575 MB, once) and checks each one against its published SHA-256 fingerprint. It then builds Echo from source and puts it in `~/Applications`. It doesn't need admin rights.

To update later, run `git pull` and then `scripts/build.sh --install`.

## Use

1. Click the bulb in the menu bar and choose **Start recording** (or press ⌘R while the menu is open).
2. The first time, allow microphone, screen and system audio recording, and calendar access.
3. Choose **Stop recording**, confirm who the call was with, and about a minute later the transcript is in **Show transcripts**.

To see your meetings, your calendar has to be in the Mac's Calendar app. For Google Calendar, go to System Settings > Internet Accounts > Google and turn on Calendars.

Always tell people you are recording. In many places it is a legal requirement.

## Privacy and security

See [SECURITY.md](SECURITY.md). In short: audio and transcripts stay on your Mac in a folder only your user account can read, the audio is deleted once it has been transcribed, and the app makes no network connections.

## Project layout

| File | What it does |
| --- | --- |
| `Sources/AppDelegate.swift` | Menu bar, and the record, transcribe and save flow |
| `Sources/Recorder.swift` | Captures the mic and system audio as two aligned 16 kHz tracks |
| `Sources/Transcriber.swift` | Runs whisper.cpp locally and merges both sides into one conversation |
| `Sources/CalendarService.swift` | Reads the calendar (read-only) for the next meeting and call names |
| `Sources/Storage.swift` | Where files live, transcript format, date formatting |
| `Sources/Settings.swift` | Your name in transcripts, spoken language, menu bar options |
| `scripts/install.sh` | One-time setup with checksum-verified downloads |
| `scripts/build.sh` | Builds and signs the app (hardened runtime) |

## Licence

GNU AGPL v3. Free to use, change and share; anyone who builds a product or service on it must publish their changes. See [LICENSE](LICENSE).
