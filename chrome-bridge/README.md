# Subtitle Mine Chrome integration

Use your existing AI-Tools.ahk or AI-Tools.exe. Open AI Tools tray menu → Chrome subtitle mining, or Vocabulary Capture → Settings → **Enable / repair Chrome integration**. This creates a small, single-use native messaging host in the current user's local application data and registers only the fixed Subtitle Mine Chrome extension. Disable integration in the same settings. No additional script, administrator access, network service, or new AHK installation.

The registry is the opt-in flag. On reload, an enabled integration checks the local source and executable hashes, compiles only if missing or changed, and repairs its fixed-origin manifest only if necessary. A failed compile cannot replace the previous executable. Disabled installations do not compile or create a receiver.

The existing review-only window receives the exact original sentence and selected expression without taking Chrome focus. Both native host and AHK validate the bounded JSON and exact UTF-16 range; no automatic AI calls, Anki writes, clipboard access, or caption logs. The helper is not a security boundary against other software already running as the same Windows user.
