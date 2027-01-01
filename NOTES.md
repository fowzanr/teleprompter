# Project notes

A teleprompter for iPhone and Mac that records video while the script follows your voice. SwiftUI, iOS 17+ (iPhone, portrait) and macOS 14+, no third-party packages.

## Status

Builds with Xcode 27.3 and runs on an iPhone (iOS 18.1). Voice following, interrupted takes, the script list and fixing a line are confirmed there. It is for personal use, signed with a free Apple ID.

- **To put a change on the iPhone, always run `tools/install-on-iphone.sh`** with the phone connected and unlocked. Installing any other way leaves the automatic renewal with old code, which it would later put back on the phone.
- Never delete the app from the phone. That deletes the scripts and takes on it.
- The simulator has no camera, so the recording screen shows an error there. That is expected.

### Automatic renewal

Free signing lasts 7 days. `tools/renew.sh` renews it when fewer than 4 days are left. A launchd job (`~/Library/LaunchAgents/com.fowzanrazak.teleprompter.renewal.plist`) runs it hourly from `~/Library/Application Support/TeleprompterRenewal`, where `renewal.log` says what happened. It waits while the app may be in use, and shows a warning on the Mac when fewer than 2 days are left. To turn it off: `launchctl bootout gui/$(id -u)/com.fowzanrazak.teleprompter.renewal` and delete that plist.

## How it works

| File | Job |
|---|---|
| `AppModel` | Scripts, which one is open, settings, takes, which screen is showing. Saved in UserDefaults, videos in Documents |
| `ScriptText` | Splits the script into words and short lines. `[PLACEHOLDERS]` are shown but never matched |
| `ScriptMatcher` | Finds your place from the last six words heard. Bigger jumps need more matching words |
| `SpeechFollower` | Apple speech recognition, on-device when supported, English (US), restarts itself after silence |
| `CameraRecorder` | Camera, microphone and video file |
| `PrompterSession` | One recording: countdown, listening / waiting / lost, auto-scroll |
| `LineFixer` | Splices a new recording of one line into a copy of a take, cutting in the pauses. Works on whole sentences |
| `FixLineSheet` | Picks the line to fix |
| `ScriptsView`, `SetupView`, `RecordView`, `ReviewView` | The four screens. Importing always adds a script, never replaces one |

Key decision: the microphone is opened once, by `CameraRecorder`, which passes each audio buffer to both the video file and `SpeechFollower`. Don't add an `AVAudioEngine` tap for speech. Two owners of the microphone is what usually breaks this kind of app.

Tuning values are at the top of `PrompterSession` (`waitingAfter`, `lostAfter`, `lostWords`) and in `ScriptMatcher.evidenceNeeded`.

## Mac app

`TeleprompterMac/` is a separate Xcode project for macOS 14+, bundle ID `com.fowzanrazak.teleprompter.mac`. Plan: `docs/superpowers/specs/2027-01-01-mac-app-design.md`. Design: `design/mac-screens.png`.

- **To install a change, quit the app and run `tools/install-on-mac.sh`.** It goes in `/Applications`. It has no expiring profile, so it needs no weekly renewal.
- It uses these iPhone files directly, so a change to one changes both apps: `AppModel`, `ScriptText`, `ScriptMatcher`, `SpeechFollower`, `PrompterSession`, `LineFixer`, `Theme` and the fonts. Everything in `TeleprompterMac/App` is Mac only, including its own `CameraRecorder`.
- It films wide or vertical (`VideoShape`). Retakes and fixed lines use the shape of the original take.
- Tests: `xcodebuild test -project TeleprompterMac/TeleprompterMac.xcodeproj -scheme TeleprompterMac -destination 'platform=macOS,arch=arm64'`. They cover `ScriptText`, `ScriptMatcher`, `LineFixer` and `VideoShape`.
- Confirmed on a Mac: wide and vertical filming, voice following, review, recording one line again and saving a video.
- AirPods can send pure silence, and the app doesn't warn about it. Take 7 was lost that way.

## Design

`design/screens.png` is the source of truth: setup, recording, review, then listening, waiting, lost.

- All colours and fonts live in `Theme.swift`. Don't hard-code them elsewhere.
- Amber = the script and your place in it. Red = recording. Paper = the main button.
- Bricolage Grotesque for headings and script text, the system font for everything else.
- Tap targets are at least 44 pt.

Where the app differs from the design on purpose:
- The script list has no design yet. It follows the other screens, with the last opened script in amber and a film button once takes exist.
- Recording speed is changed in the settings sheet, not with − and + buttons.
- Review has a delete button, so takes don't fill the phone.
- "Lost your place" keeps the Voice / Auto switch instead of a separate button.

## Known gaps

- A phone call or leaving the app finishes the take and keeps it (leaving the app was confirmed on an iPhone; a call has only been simulated). If iOS kills the app outright, the video file survives in Documents but isn't added to the takes list.
- Auto-scroll moves line by line, not continuously.
- English only. Portrait only.
- Fixing a line only works on takes recorded in Voice mode throughout, because `PrompterSession.spokenLines` needs to hear each line. With almost no pause between sentences the cut can land in the wrong place. The picture jumps slightly at each join.
- `ScriptMatcher` is only tested through the Mac project's tests.

## Next ideas

1. Smart takes: compare each take with the script and suggest the best one.
