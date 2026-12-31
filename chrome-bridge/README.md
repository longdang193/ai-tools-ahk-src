# Subtitle Mine Chrome integration

Use your existing AI-Tools.ahk or AI-Tools.exe. Open AI Tools tray menu → Chrome subtitle mining, or Vocabulary Capture → Settings → **Enable / repair Chrome integration**. This creates a small, single-use native messaging host in the current user's local application data and registers only the fixed Subtitle Mine Chrome extension. Disable integration in the same settings. No additional script, administrator access, network service, or new AHK installation.

The registry is the opt-in flag. On reload, an enabled integration checks the local source and executable hashes, compiles only if missing or changed, and repairs its fixed-origin manifest only if necessary. A failed compile cannot replace the previous executable. Disabled installations do not compile or create a receiver.

The existing review-only window receives the exact original sentence and selected expression without taking Chrome focus. Both native host and AHK validate the bounded JSON and exact UTF-16 range; no automatic mining AI calls, Anki writes, clipboard access, or caption logs. The helper is not a security boundary against other software already running as the same Windows user.

## Optional online subtitle translation

When the updated Chrome extension explicitly selects **Online AI (sends text)**, the bridge accepts a separate bounded translation request (up to eight captions, 6,000 UTF-16 characters total). It uses the provider mode and effective model already selected in Vocabulary Capture settings, including a model override; without an override, it uses the selected mode's model. Translation keeps its own prompt and generation settings. The default AI Tools mode is used when no Vocabulary Capture mode is configured. No credential is copied into Chrome. Caption text is sent to that provider and may incur charges. The original mining protocol remains unchanged.

The native host gives each request a one-use, current-user-only Windows named pipe for the result, with a fixed timeout; no server or listening network port is added. A single background request may run concurrently with ordinary mining. It never writes to the clipboard, opens a response popup, logs captions, or automatically retries a failed request. The extension requests only the current and nearby upcoming subtitles, caches results in memory, and lets the user retry explicitly on provider errors. Disabling Chrome integration cancels the outstanding local request (a provider may already have received it).


Provider responses are checked against a 256 KiB raw-byte ceiling before JSON parsing (MSXML may already have buffered the HTTP body), and the encoded native reply must fit 64 KiB. Oversized responses return an explicit error; they are never silently dropped or retried. The response preserves escaped Unicode and literal string values such as "true" and "false".

Offline verification: tests/subtitle-translation-check.ahk runs in the standard Windows CI checks. On Windows, run python tests/subtitle-translation-native-check.py --ahk "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe" to exercise the compiled native host with an isolated copy of the real AI Tools entry point and local mock OpenAI-compatible and Gemini providers. No paid calls, production settings, or Chrome registry changes are made.
