# Teleprompter for Mac: plan

Status: Approved and built. See the Mac app section of `NOTES.md` for what has been confirmed.

## What and why

A Mac app for recording yourself at your desk while the script follows your voice, like the iPhone app. For personal use.

The look is `design/mac-screens.png`.

## What it does

- **Scripts and set-up in one window.** Write, import and delete scripts. Speed, text size, mirror and countdown work as on iPhone.
- **Camera and microphone menus,** including external ones. The choice is remembered.
- **Wide or vertical video.** A switch beside the camera menu, remembered for next time. Wide is 1920 × 1080 and vertical is 1080 × 1920.
- **Recording.** In wide, the picture fills the window. In vertical, it is a tall picture in the middle with the controls beside it, so you see exactly what is being filmed. Either way, the script is at the top centre. The window moves to the top of the screen so the script is under the camera. Listening, waiting, lost and the Voice / Auto switch work as on iPhone.
- **Keys while recording.** Space pauses or resumes the script (the video keeps recording). Up and down move a line. 1, 2, 3 pick a line when lost. Esc stops and keeps the take.
- **Review.** Play, retake, delete, click a line to hear it, record one line again, and save the video to a folder you choose. Vertical takes get a taller layout, and both shapes can be in the same list of takes.
- **Retaking a take or fixing one of its lines** uses that take's shape, whatever the switch says.

Added since the mockup:
- A film button beside Import opens your takes, once there are some.
- Right-click a script to delete it, with a confirmation.

## Not included

- The floating script for calls.
- Syncing scripts or takes with the iPhone.
- Languages other than English.
- Sharing the app with other people.
- Turning a finished wide take into a vertical one, or the reverse. The shape is chosen before recording.

## How it is built

- **The iPhone app's files are not edited.** The Mac app is its own Xcode project in `TeleprompterMac/`. A second target in the iPhone project was rejected: that project is copied for the automatic renewal, so changing it could break renewals.
- **Used as they are from `Teleprompter/`:** `AppModel`, `ScriptText`, `ScriptMatcher`, `SpeechFollower`, `PrompterSession`, `LineFixer`, `Theme` and the fonts. All of these passed a compile check against the Mac tools.
- **Written for the Mac:** the four screens and a Mac `CameraRecorder` with the same functions as the iPhone one, so `PrompterSession` works with either. It still opens the microphone once.
- **Vertical video:** the built-in camera on this Mac lists a 1080 × 1920 size, so vertical uses it directly. A camera without a vertical size, such as the iPhone used as a camera, has the middle of its wide picture cut out instead, which is less sharp (about 608 × 1080).
- SwiftUI, macOS 14 or later, no third-party packages.
- **Sandboxed**, so takes live in the app's own private folder. Without this they would land loose in the Documents folder.
- **Signed with the existing Apple Development certificate**, so the Mac remembers the camera permission between builds.

## Steps

1. Set up the Mac project, with automatic tests for `ScriptMatcher` and `ScriptText`.
2. Camera (wide and vertical), microphone and speech in a bare window. This is the riskiest part, so it comes first.
3. The scripts and set-up window.
4. The recording screen and keys.
5. Review, fix a line and save.
6. `tools/install-on-mac.sh` to put it in Applications. Check that the iPhone app still builds. Update `NOTES.md`.

## Done when

- The tests pass and the iPhone app still builds, with none of its files changed.
- On this Mac: a take records in wide and in vertical, the script follows a real voice, one line can be fixed in each shape, and the saved videos play in QuickTime the right way up.

Testing needs a person to click Allow for the camera, microphone and speech, and read a script aloud.

## Risks

- Apple's speech recognition on a Mac may need Dictation or Siri switched on. If it is unavailable, the app falls back to Auto, as on iPhone.
- Fixing a line needs the same video size as the original take, so use the same camera. The app keeps the shape the same by itself.
- The built-in camera's vertical size is listed by the Mac but hasn't been filmed with yet. Step 2 tests it. If it doesn't work, vertical falls back to cutting out the middle.
- A Mac app signed this way should not need the iPhone's weekly renewal. Step 6 confirms it by checking that the built app carries no expiring profile.
