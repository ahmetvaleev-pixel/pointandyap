# Recording feedback for macOS
Run `scripts/local.sh` with CMake, Git and Swift installed. It creates Point and Yap Local.app in ~/Applications. Set POINT_DEST to an empty staging directory for a new build. Quit the original GUI before starting the local one. Grant the new app microphone, screen recording and Accessibility permissions. Both apps use the same recordings. Automatic upstream updates are inactive at this location.

Double Control starts and stops. Green bars measure audio written to disk. A red warning and the optional Basso sound indicate a missing signal, low volume, failed write or language problem. Five-second chunks are checked locally with multilingual Whisper Base. Private temporary WAVs are removed after each check. Language identification is approximate. Transcription still uses the configured Apple speech locale.

For OpenCode v2 with an existing mcp.servers configuration, back up ~/.config/opencode/opencode.json before running `python3 scripts/opencode-local.py`. This changes the pointandyap server to use a shared local process, fixed working directory and explicit session directory. Check with `opencode mcp list`. Restore the backup to revert.

Smoke test with the bundled executable and `--check-audio clip.wav` using at least five seconds of audio. The diagnostic only prints a status.

Choose a microphone above Start recording. The built-in microphone is the default. External selections persist across launches by Core Audio device UID. If a selected device disappears, reconnect it or pick another before recording. Input changes are locked during recording. The macOS default stays unchanged.
