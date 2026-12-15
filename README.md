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

On first launch, the setup wizard offers **OpenAI** and **Google Gemini**, asks for that provider's API key, and creates `settings.ini` with the matching provider selected. If setup cannot finish writing the file, launch the script again to retry. An existing `settings.ini` is left in place.

If you set up manually by copying `settings.ini.default` to `settings.ini`, its configured default provider is **9Router**. Edit `default_mode` and the matching API key setting to use another configured provider. The wizard choices and the template's manual setup default are separate configuration paths.

For API keys, see:
- **OpenAI**: [https://platform.openai.com/](https://platform.openai.com/)
- **Google Gemini**: [https://aistudio.google.com/app/apikey](https://aistudio.google.com/app/apikey)



## Usage

The default hotkeys and prompts are set to the following:

`Ctrl+Shift+k` - (Prompt Menu) - Opens prompt menu to run chosen prompt on currently selected text.

In the default prompt menu, press `G` to open the German submenu, then press `1` for natural German, `2` for German at B1–B2, or `3` for German at B2–C1. Press `Esc` to close the submenu without running a prompt. Press `E` for German Explanation; it remains a direct menu action and opens its response in a separate window.

Auto-select hotkeys (`hotkey_1`, `hotkey_2`) optional and blank by default in `settings.ini.default`.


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
items=prompt_german_natural, prompt_german_b1_b2, prompt_german_b2_c1
```

To add the German rewrite levels to an existing installation, copy `[group_german]` and the `[prompt_german_b1_b2]` and `[prompt_german_b2_c1]` sections from `settings.ini.default`, then add `group_german` to `[popup_menu]` in the desired position. Keep your existing Natural German prompt and place it in `group_german` as the first item. If you already have a German explanation prompt such as `[prompt_explain_german]`, preserve its prompt instructions, set `menu_text="&E - German Explanation"` and `response_type=popup`, and keep that prompt's name in `[popup_menu]`. Otherwise, copy `[prompt_german_explanation]` from the default file and add it to `[popup_menu]`. Save the file, then choose **Reload settings** from the tray menu. The application does not merge or replace an existing `settings.ini`.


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

Individual prompts can override the mode by setting `mode=mode_gemini` in their prompt section.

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

