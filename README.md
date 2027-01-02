# AI-Tools-AHK

<a href="url"><img src="./res/AI-Tool-AHK.gif"></a><br></br>

### Table of Contents

- [What's this?](#whats-this)  
- [Installation](#installation)  
- [Usage](#usage)  
- [Options](#options)  
- [Credits](#credits)  
&nbsp;

## What's this?

This is a Windows tool that enables running custom AI prompts on text in any window using global hotkeys.

i.e. Low-friction AI text editing ("spicy autocomplete") anywhere in Windows.

**Where can it be used?**  

Almost anywhere in Windows where you can enter text.
&nbsp;  


## Installation  

To get started, first download and extract the [latest release](https://github.com/ecornell/ai-tools-ahk/releases) .zip file. If you already have [AutoHotkey](https://www.autohotkey.com) installed, simply run `AI-Tools.ahk`. If not, use the .exe version, which allows you to use the script without having AutoHotkey installed. The script doesn't install anything and is portable, so you can run it from any location. 

On first launch, the setup wizard offers **OpenAI**, **Google Gemini**, and **DeepSeek**, asks for that provider's API key, and creates `settings.ini` with the matching provider selected. If setup cannot finish writing the file, launch the script again to retry. An existing `settings.ini` is left in place.

If you set up manually by copying `settings.ini.default` to `settings.ini`, its configured default provider is **9Router**. Edit `default_mode` and the matching API key setting to use another configured provider. The wizard choices and the template's manual setup default are separate configuration paths.

For API keys, see:
- **OpenAI**: [https://platform.openai.com/](https://platform.openai.com/)
- **Google Gemini**: [https://aistudio.google.com/app/apikey](https://aistudio.google.com/app/apikey)



## Usage

The default hotkeys and prompts are set to the following:

`Ctrl+Shift+k` - (Prompt Menu) - Opens prompt menu to run chosen prompt on currently selected text.

In the default prompt menu, press `G` to open the German submenu, then choose:
- `1` — **Natural German** (idiomatic German learning feedback without a fixed CEFR target)
- `2` — **Learn German B1–B2** (sentence-level corrections, practical vocabulary, and reusable structures)
- `3` — **Learn German B2–C1** (sentence-level corrections, precision, nuance, and grammatical flexibility)
- `4` — **Writing B1–B2** (complete improved German text plus coaching on clarity, audience, sentence flow, and short-text organization)
- `5` — **Writing B2–C1** (complete improved German text plus coaching on cohesion, information flow, register, and argumentation)

All five German learning and writing modes open in a separate response window (`response_type=popup`) without modifying your source selection so you can review, copy, and paste manually. Press `Esc` to close the submenu without running a prompt. Press `E` for **German Explanation**; it remains a direct menu action and opens its response in a separate window.

If a request is taking too long, press **Ctrl+Alt+Esc** while it is running; the generating tooltip displays the current cancellation shortcut. Set `cancel_hotkey` in `[settings]` to change it (blank disables it). It is inactive when no request is running. You can also use **Cancel AI** (or Esc while mining) and the existing tray **Cancel active request** action.

Auto-select hotkeys (`hotkey_1`, `hotkey_2`) optional and blank by default in `settings.ini.default`.

### Mine vocabulary (Anki Desktop)

Select a word or phrase in a reading app, browser or chat window, then press **Ctrl+Alt+M**. Alternatively, open the existing **Ctrl+Shift+K** prompt menu and choose **Mine vocabulary** (M, when available). No existing prompt shortcuts change. If a custom hotkey already uses Ctrl+Alt+M, the mining shortcut is skipped rather than replacing it. Configure or disable it with `mine_hotkey` in `[settings]`.

1. Review the recovered original sentence and choose **Generate**. **Regenerate** makes a fresh AI request even when the sentence is cached, replacing cached results only after successful validation. Generation is manual by default. In Vocabulary Capture Settings, enable **Auto-generate on capture** to generate once for each newly captured verified UI Automation sentence or validated Subtitle Mine caption, without a separate review click. This is a separate opt-in from the general Review Before Send setting; it sends the captured text to the configured AI provider. Unverified selections, pasted/manual text and Ask & Mine always require a manual Generate click. Cached results are reused. Windows UI Automation reads a bounded range around the actual selection without changing it. When context is unavailable, the existing capture-only clipboard fallback supplies the selected text for review; otherwise paste the sentence manually. No invented context or background screen scanning.
2. Mining examines the entire reviewed sentence or multi-sentence passage for useful words and phrases, normally 3–8 when supported by the text, without filler. For a passage, each result can retain the complete original passage or an exact, contiguous selection of original sentences or semicolon-separated clauses; its translation and bold highlights refer to that example, not to an unrelated sentence. Select a result to see its meaning, original sentence (verified spans in bold), and sentence translation. **+ Add expression** corrects and enriches a typed expression in the same source; close matches appear in the existing results list.
3. In **Settings → Language pairs**, add one or more learning/translation pairs (for example German–English and English–English). Select **Automatic** to detect the captured text locally or choose an enabled language as the fixed override. Ask & Mine and image requests use the configured default in Automatic mode. Short, mixed, unsupported and uncertain captures require a fixed choice; even a single enabled pair does not force a guess. Automatic can accept a lower-confidence longer English/German sentence or clause when both halves independently agree with the highest-scoring language. Multi-sentence captures and other languages retain the strict confidence check. Unsupported and disabled languages still compete in detection, and the status distinguishes uncertainty from a confidently detected but disabled language. Existing settings migrate to the original fixed pair. With Anki Desktop running and [AnkiConnect](https://ankiweb.net/shared/info/2055492159) installed, configure the existing deck, note type and four distinct fields for each learning language using the Settings destination selector. New languages never inherit another language's note type automatically. Separate note types help prevent cross-language homograph conflicts. No new decks, fields or note types are created.

   **Settings → Learning profiles:** General, Medicine & Nursing, The Lord of the Rings, or a custom named profile. Edit its learning prompt preferences (up to 1,600 characters), optional Anki tags and optional existing deck override, then Save & use and save Settings. The active profile applies to Mine, Ask & Mine, image mining and new examples, but the shared source-grounding and output requirements take precedence. Same-language pairs request definitions and natural paraphrases rather than translations. The source panel has no language/profile selectors. Profile or language changes discard stale suggestions without changing the source or queued/exported notes. Explicitly adding an identical pending draft under a different profile updates its unsent tags atomically; already-added and uncertain receipts never change. Cross-language note-type conflicts reject only the affected selected entry. An unavailable or incomplete Anki mapping is retained until repaired and never blocks saving other Settings.
4. Select one or more entries with Ctrl+click, Shift+click, or Ctrl+A while the result list has focus (or **Select all**), then click **+ Add N to Anki**. Only highlighted, addable entries are exported, and the button displays their count. The **Anki status** column marks each result **Added** once Anki confirms the note and the local export receipt is saved; **Pending** remains retryable, and **Check Anki** means an uncertain write must be checked before retrying. Already-added entries remain selectable for review but cannot be added again. The status follows the selected example and current configured destination; clearing local export history removes its local receipts (Anki notes remain and duplicate checks still apply). Only the four mapped fields are populated, with escaped HTML and semantic bolding in the example. Anki's duplicate check runs before adding. If Anki is unavailable, the entry stays pending; **Export list** allows retrying pending entries, removing a local row, or clearing the list without deleting Anki notes. A timed-out add that may have succeeded is marked uncertain and is never retried automatically.

**Ask & Mine:** Press **Ctrl+Alt+Shift+M** to open a blank question (or your current Ask draft), without copying any selected text. Configure or disable this shortcut with `ask_hotkey` in `[settings]`; existing prompt, Mine and cancellation shortcuts take precedence if they conflict. Alternatively, open the same prompt menu and choose **Ask & Mine**, or press **Ctrl+Alt+M** and click **Ask & Mine** at the top of the mining popup. No selection is required. Type a communication question or situation (e.g. "How do I confirm the train's direction?"), then Generate. Each suggestion has a natural generated example and translation in your configured languages. Select one or multiple rows and click **+ Add to Anki**; Regenerate skips the cache. Use **Mine sentence** to return to captured-sentence mining. The two modes keep separate input drafts and reuse results independently; editing the question invalidates old results.

**Resizable panes:** Drag the window edges to resize the popup, or drag either horizontal divider (the pointer becomes a vertical resize cursor) to change the results, example or translation height. The window remembers its size and pane proportions while the app runs, including when switching between Mine and Ask. Long examples and translations wrap and scroll vertically.

**Edit results (both modes):** Double-click the word/phrase or meaning cell, type your correction, and press Enter (or click elsewhere) to save; Esc cancels. For example, change `es` to `es (note)` before adding it. Duplicate checking uses the edited value exactly, while the example and its verified emphasis remain unchanged. Editing an already-added entry creates a new local draft rather than changing the existing Anki note; an uncertain export must be checked first. An unsent matching pending entry follows the edit. Edits are session-only and retained for the same cached results, but regenerating a new result set or changing the source discards them.

**New example (both modes):** Select exactly one vocabulary row and click **New example** above the example preview. The app requests one fresh contextual example and its translation for that same expression and meaning, with verified highlighting. **Use original** / **Use new** switches between the original and the latest generated alternative without another request. Only the displayed choice is exported when you explicitly add the selected row to Anki. Existing queued or exported notes are never modified. Generating a new set or changing the source discards session-only alternatives.

**Auto-fix sentence typos before enrichment** is an independent, opt-in Vocabulary Capture setting (off by default). It uses the same configured AI provider to proofread the complete captured text before mining. The original editor is unchanged; accepted corrected examples and the **View corrected text** control show the study source. Unchanged text, horizontal whitespace, and the narrowly scoped German numeral-pronoun correction (e.g. `1 ihrer` → `einer ihrer`) can proceed automatically. Other small edits require explicit review. For German speech-transcription captures, a contextual `so 1 Situation` → `so einer Situation` article repair is allowed for review without treating it as a factual number change; actual values such as `auf 4` must stay unchanged. Changed factual numeric sequences, changed common negations, lost sentence boundaries, missing clause boundaries with changed words, and substantial rewrites are rejected. You can accept a valid proposed correction, mine the original, or cancel. If proofreading fails or the provider is unavailable, the recovery dialog explains why and lets you **Use original text**, **Edit original**, or **Retry proofreading**. A rejected candidate is never mined. Both successful corrections and an explicit choice to use the original are retained for the current capture, even if enrichment fails or you regenerate. **Details...** beside the status line opens the full selectable, scrollable diagnostic and an explicit retry option for the current failed proofreading decision. Ask & Mine and existing saved notes are unaffected.

**Appearance.** Open Vocabulary Capture → Settings → Appearance and choose **System**, **Light**, or **Dark**. System follows the Windows app appearance setting. The theme is previewed immediately; Save persists the choice locally and Cancel returns to the previous choice. The existing native vocabulary, Ask & Mine, image/crop review, settings, export, prompt review, and response windows share the palette, including the editable text, result list, buttons and verified example highlights. Windows High Contrast takes precedence. OS-owned controls such as file selection and system dialogs retain their native appearance; older Windows versions may render some non-client/control decorations with the system style. No changes to saved text or AI requests.

**Capture vocabulary from images (vision models).** In the same Mine vocabulary window, click **Capture image...**, choose or drop a PNG/JPEG/BMP file, or copy a screenshot (Win+Shift+S) and click **Paste image**. Drag a rectangle around the text; the preview and selected pixel size show which region will be sent. **Full image** explicitly restores the full selection. Choose the existing configured vision model (the effective Vocabulary Capture model is selected by default); DeepSeek Flash (including compatible versioned aliases), Gemini vision models, and image-capable OpenAI-compatible endpoints use their existing profiles and keys. Image requests never follow redirects; configure the final provider URL instead. No text-only fallback is sent. **Generate from image** sends that selected region only, as an inline PNG (resized to at most 2,400 pixels per edge, 8 MB PNG limit; source files ≤20 MB and images ≤24 megapixels). No separate OCR model, script, screenshot monitor, or image files are created by AI Tools. Review the editable recognized source against its cropped preview. Click **Inspect full crop...** to view the transmitted crop at 100% pixel size and pan locally without uploading again; no vocabulary is applied/exportable until you accept it. If you edit the transcription, change the expression, or automatic detection identifies a different or uncertain learning language, generate again from the reviewed text instead of retaining stale entries. The crop and confirmation remain available; the selected expression persists for text-only Generate retries until successful enrichment, explicit cancellation or clearing the field. If auto-fix is enabled, the same vision call requests a proposed correction and source-grounded entries; invalid changes are discarded and the reviewed correction/original decision is reused by later text enrichment. The usual Anki export requires a separate explicit action. Image capture is never auto-generated on opening or pasting, even if text Smart Mine is enabled. Only select images you want to send to the chosen provider.

The mining popup is reused. AI uses the existing provider/API settings (optionally override `mode`, model parameters or the token limit in `[vocabulary_capture]`); no extra API key is required. The in-memory cache reuses up to 32 exact source/language/learning-focus/provider/configuration/request combinations, and is cleared by exiting the script. Mining settings (including the language pairs, learning profiles, auto-generate preference) and the export list are retained locally in the ignored `vocabulary-capture.local.json` beside `settings.ini`. This file contains vocabulary text, not API credentials. AI requests send only the reviewed or explicitly opted-in captured sentence and selected/requested expression, the explicitly submitted Ask & Mine question, or the explicitly selected image crop, to the configured provider, while AnkiConnect is restricted to local loopback. Custom-rendered or protected applications may not provide the source sentence.

The offline language resource is the same pinned Optimaize model data used by Android Vocabulary Capture (Apache-2.0, notice and license in `res/language-id`). It is loaded only in Automatic mode, with no background process, new dependency or AI request. The detector checks confident sentence/clause boundaries, the full supported passage and overlapping word windows; it is deliberately conservative, not a universal language classifier. Automatic Latin-script detection supports English, German, Vietnamese, French, Spanish and Italian, with distinctive Japanese/Korean scripts and conservative Han-only detection. Other learning languages can be fixed manually. If the model is missing, Automatic abstains; keep the release's `res/language-id` files alongside the executable. Regenerate the data using `python tools/build-vocab-language-model.py <pinned-optimaize-checkout>`.

For local performance checks, run `AutoHotkey64.exe /ErrorStdOut tests\vocabulary-performance-check.ahk` in a Windows checkout. This synthetic benchmark measures bounded queue lookup and repeated native preview refresh without accessing real settings, providers or Anki.



## Options

The `settings.ini` file contains the settings for the script. You can edit this file to change the prompts, the API mode and model to use, and individual model settings.

### Prompt groups and updating existing settings

Prompt groups use a `group_*` section with a display label and a comma-separated list of prompt section names. Add the group name to `[popup_menu]` where it should appear:

```ini
[popup_menu]
group_german
prompt_german_explanation

[group_german]
menu_text="&G - German"
items=prompt_german_natural, prompt_german_b1_b2, prompt_german_b2_c1, prompt_german_writing_b1_b2, prompt_german_writing_b2_c1
```

To adopt the expanded German learning and writing submenu in an existing installation safely (the application never merges or replaces an existing `settings.ini`):
1. Back up your existing `settings.ini` before making edits.
2. Merge only `[group_german]` and the five German prompt sections (`[prompt_german_natural]`, `[prompt_german_b1_b2]`, `[prompt_german_b2_c1]`, `[prompt_german_writing_b1_b2]`, `[prompt_german_writing_b2_c1]`) from `settings.ini.default` into your `settings.ini`, keeping `group_german` in `[popup_menu]` where you want it to appear. Keep all unrelated prompts, hotkeys, and provider/inference settings untouched.
3. Keep any existing custom German explanation prompt (such as `[prompt_explain_german]` or `[prompt_german_explanation]`): preserve its custom prompt instructions and keep that prompt's name as a direct entry in `[popup_menu]` (not inside `group_german`) with `menu_text="&E - German Explanation"` and `response_type=popup`. Otherwise, copy `[prompt_german_explanation]` from `settings.ini.default` and add it to `[popup_menu]`.
4. Save `settings.ini`, then choose **Reload settings** from the tray menu.


### Safe response delivery and wait indicator

Before pasting an asynchronous response, the app checks that the original window and focused control still match. Windows controls do not reliably expose the identity of the selected text, so the default unverified_target_policy=popup shows the response in a separate window when that selection cannot be confirmed. Set it to clipboard to copy the response for manual recovery, or to paste only if you explicitly accept automatic paste into an unverified selection. A demonstrably changed target is never pasted into.

The wait indicator uses a tooltip by default. To replace the Windows system cursors while a request runs, set wait_cursor=true; optionally set cursor_wait_file to a cursor name or file. Cursor replacement is restored after normal request completion and orderly script exit.

**Start with windows**  

To have the script start when windows boots up, select "Start With Windows" from the tray icon.  
&nbsp;


## Supported API Providers

This tool supports multiple AI API providers:

### OpenAI
- **Endpoint**: `https://api.openai.com/v1/chat/completions`
- **Models**: gpt-4, gpt-4-turbo, gpt-3.5-turbo, etc.
- **API Key**: [https://platform.openai.com/](https://platform.openai.com/)

### Azure OpenAI
- **Endpoint**: `https://[resource].openai.azure.com/openai/deployments/[model]/chat/completions`
- **Models**: Your deployed models
- **Documentation**: [Azure OpenAI Quickstart](https://docs.microsoft.com/en-us/azure/openai/quickstart)

### Google Gemini
- **Endpoint**: `https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent`
- **Models**: gemini-2.5-flash, gemini-2.5-flash-lite, etc.
- **API Key**: [https://aistudio.google.com/app/apikey](https://aistudio.google.com/app/apikey)
- **Documentation**: [Gemini API Docs](https://ai.google.dev/gemini-api/docs)

### DeepSeek
- **Endpoint**: `https://api.deepseek.com/chat/completions`
- **Models**: `deepseek-flash` and `deepseek-v4-pro` (see [current official model list](https://api-docs.deepseek.com/quick_start/pricing/)).
- **API key**: [DeepSeek platform](https://platform.deepseek.com/api_keys), configured as `default_api_key_deepseek` in [settings] or `api_key` in the relevant mode. It is never taken from the OpenAI/9Router or Gemini default key.
- **Profiles**: `mode_deepseek_flash` and `mode_deepseek_v4_pro`. Both default to non-thinking mode (`reasoning_effort=none`); optionally use `low`, `high`, or `max` for tasks that need reasoning. This may increase latency and output-token usage.
- For existing settings.ini, add the key and desired profile sections from settings.ini.default (do not overwrite your file). Set the desired task's mode and optionally model, then reload settings. For existing custom direct DeepSeek routes, keep the mode-specific key or move its existing DeepSeek key to this new dedicated field.

### 9Router (OpenAI-compatible proxy)
- **Endpoint**: `http://127.0.0.1:20128/v1/chat/completions` (example)
- **Models**: whatever your 9Router exposes (example: `cx/gpt-5.2`)
- **API Key**: use your 9Router key (not OpenAI `sk-...`)

### Configuration

To switch providers, edit the `default_mode` setting in `settings.ini`:

```ini
[settings]
default_mode = mode_chat_completion_9router ; 9Router (template default)
; default_mode = mode_chat_completion        ; OpenAI
; default_mode = mode_chat_completion_azure  ; Azure OpenAI
; default_mode = mode_gemini                 ; Google Gemini
```

Each task can use its own provider profile (`mode`) and model. A profile holds the endpoint, model, and optional API key; credentials are reused from the profile or the existing provider-specific default. For example, keep general AI prompts on 9Router, Vocabulary Capture on Gemini Flash-Lite, and Subtitle Mine online translation on Gemini Flash:

```ini
[settings]
default_mode=mode_chat_completion_9router

[vocabulary_capture]
mode=mode_gemini
model=gemini-2.5-flash-lite

[subtitle_translation]
mode=mode_gemini_2_5_flash
model=gemini-2.5-flash
```

Edit the existing sections in `settings.ini` (do not duplicate them), configure the corresponding API keys and profiles, then choose **Reload settings** in the AI Tools tray menu. These examples use existing template profiles; custom OpenAI-compatible endpoints can be configured in additional mode sections. Individual prompts can also override `mode` and `model` in their own prompt section. An omitted prompt or vocabulary mode inherits the default; an omitted or empty subtitle translation mode inherits the effective vocabulary provider **and model** for compatibility. To select a different subtitle model, set its mode explicitly, even when it is the same provider; otherwise the subtitle model setting is ignored. No automatic provider fallback occurs on errors.

### Review Before Send

Show modal review window before any API call (enabled by default in `settings.ini.default`):

```ini
[settings]
confirm_before_send=true
```

Disable globally:

```ini
confirm_before_send=false
```

Per-prompt override (inside a `[prompt_*]` section):

```ini
confirm_before_send=true
```

Clipboard capture settings (in `[settings]`):

```ini
allow_unverified_clipboard_owner=false
allow_select_all_fallback=false
```

With `allow_unverified_clipboard_owner=false` (the default), clipboard text whose owner cannot be verified against the invocation target is shown in Review Before Send before it can be submitted. Set it to `true` to allow fresh text with uncertain owner evidence to continue without this extra review.

`allow_select_all_fallback` stays off by default. When enabled, Ctrl+A is used only if the copy produced no fresh clipboard update and the original target is still active; an update that arrives at the capture deadline prevents the fallback.


## Compatibility
Tested on:
* Windows 10 Pro 22H2 64-bit
* Windows 11 Pro 25H2 

## Credits

TheArkive (JXON_ahk2, M-ArkDown_ahk2), iseahound (SetSystemCursor), and the AHK community.

- https://github.com/iseahound/SetSystemCursor
- https://github.com/TheArkive/JXON_ahk2
- https://github.com/TheArkive/M-ArkDown_ahk2


### Subtitle Mine for Chrome

The optional local bridge in [chrome-bridge](chrome-bridge/README.md) lets the matching Subtitle Mine Chrome extension open the existing Vocabulary Capture review window with the original sentence and selected expression. Opening Vocabulary Capture never automatically calls AI or writes to Anki. The optional online subtitle translation mode uses its configured task route only when selected in Chrome; if no independent mode is configured, it inherits the effective Vocabulary Capture route. The optional Smart Merge mode reconciles two aligned caption sources via the existing effective Vocabulary Capture provider/model, using an opaque configuration receipt, bounded evidence, and conservative review on conflicts. It sends a request only when enabled in Subtitle Mine; no new API settings or script are needed. In the AI Tools tray menu > Chrome subtitle mining, or Vocabulary Capture > Settings, click Enable / repair Chrome integration once. AI Tools maintains the helper automatically on subsequent reloads.
