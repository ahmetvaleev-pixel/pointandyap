# Recording feedback for macOS
Run `scripts/local.sh` with CMake, Git and Swift installed. It creates Point and Yap Local.app in ~/Applications. Set POINT_DEST to an empty staging directory for a new build. Quit the original GUI before starting the local one. Grant the new app microphone, screen recording and Accessibility permissions. Both apps use the same recordings. Automatic upstream updates are inactive at this location.

Double Control starts and stops. Green bars measure audio written to disk. A red warning and the optional Basso sound indicate a missing signal, low volume, failed write or language problem. Five-second chunks are checked locally with multilingual Whisper Base. Private temporary WAVs are removed after each check. Language identification is approximate. Transcription still uses the configured Apple speech locale.

For OpenCode v2 with an existing mcp.servers configuration, back up ~/.config/opencode/opencode.json before running `python3 scripts/opencode-local.py`. This changes the pointandyap server to use a shared local process, fixed working directory and explicit session directory. Check with `opencode mcp list`. Restore the backup to revert.

Smoke test with the bundled executable and `--check-audio clip.wav` using at least five seconds of audio. The diagnostic only prints a status.

Choose a microphone above Start recording. The built-in microphone is the default. External selections persist across launches by Core Audio device UID. If a selected device disappears, reconnect it or pick another before recording. Input changes are locked during recording. The macOS default stays unchanged.

## Keeping macOS permissions across local updates

Build with `POINT_DEST="$(mktemp -d)" scripts/local.sh`. Quit the idle app and replace the copy in ~/Applications with the verified staged bundle. The signing step checks the designated requirement against the installed identity. Never re-sign the result ad hoc.

This Mac uses a dedicated self-signed code-signing certificate. Keep the existing Signing directory in ~/Library/Application Support/PointAndYap private (0700). It contains rcodesign 0.29.0, cert.pem and the matching owner-only key.pem (0600). Keep the key out of source control and build artifacts. Only run trusted builds with access to it. Losing or rotating the key can require new grants. No system trust changes are needed. For a first installation on a different Mac, provision a separate local identity there before building. macOS can still request consent after system or privacy changes.

## Menu bar and local clipboard
The waveform menu stays available when the window closes. Menu bar only hides the Dock icon by default. Toggle it in the main window, Settings or the menu. Closing the window releases its views and stops input polling. The menu can start or stop recording, reopen the window, copy the latest completed recording or reveal recordings in Finder.

Copy all puts session.md and all screenshot and crop files on the Mac-only clipboard, with the full Markdown text for text editors. Use Folder → Copy folder for the original session including audio and events. Check attachment counts before sending, especially for remote agents. The destination chooses which representation to use. Original files must remain available until pasted. Audio, screenshots, source URLs and window titles can contain sensitive information. The app does not upload them. Use Copy for agent for the shorter pointer. Settings can switch the automatic post-recording copy to Copy all.
