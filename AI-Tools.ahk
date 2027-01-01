; ai-tools-ahk - AutoHotkey scripts for AI tools
; https://github.com/ecornell/ai-tools-ahk
; MIT License

#Requires AutoHotkey v2.0
#singleInstance force
#Warn All, Off  ; Suppress false positive linter warnings

;# Include helper libraries
#Include "lib/_jxon.ahk"
#include "lib/_Cursor.ahk"
#Include "lib/_MD2HTML.ahk"

;# Include application modules
#Include "lib/Utils.ahk"
#Include "lib/Config.ahk"
#Include "lib/Selection.ahk"
#Include "lib/UI.ahk"
#Include "lib/API.ahk"
#Include "lib/VocabularySelection.ahk"
#Include "lib/VocabularyCore.ahk"
#Include "lib/Vocabulary.ahk"
#Include "lib/VocabularyChromeBridge.ahk"
#Include "lib/SubtitleTranslation.ahk"

Persistent
SendMode "Input"

;# Constants
SETTINGS_FILE := A_ScriptDir . "\settings.ini"
SETTINGS_DEFAULT_FILE := A_ScriptDir . "\settings.ini.default"
DEBUG_LOG_FILE := "./debug.log"

;## Text Processing Constants
MIN_TEXT_LENGTH := 1
MAX_TEXT_LENGTH := 16000

;## Timing Constants (milliseconds unless noted)
CLIPBOARD_WAIT_SHORT := 1           ; seconds - for quick clipboard operations
CLIPBOARD_WAIT_LONG := 2            ; seconds - for reliable clipboard capture
SLEEP_AFTER_SELECTION := 50         ; ms - delay after text selection
SLEEP_AFTER_CLIPBOARD := 50         ; ms - delay after clipboard operations
SLEEP_BEFORE_RESTORE := 500         ; ms - paste-consumption window
TOOLTIP_CLEAR_DELAY := 2000         ; ms - auto-clear tooltip after this time
WAIT_TOOLTIP_UPDATE_INTERVAL := 500 ; ms - update frequency for wait tooltip
SETTINGS_CHECK_INTERVAL := 30000    ; ms - poll interval for settings file changes
TRAY_TIP_DURATION := 5000           ; ms - duration for tray notifications
RESTART_DELAY := 2000               ; ms - delay before restarting on settings change
WINDOW_ACTIVATION_TIMEOUT := 2      ; seconds - timeout for WinWaitActive

;## Default API Timeout Values (seconds)
DEFAULT_API_TIMEOUT := 120          ; Total request timeout
DEFAULT_CONNECT_TIMEOUT := 10       ; Connection establishment timeout
DEFAULT_SEND_TIMEOUT := 30          ; Request send timeout
HTTP_RESOLVE_TIMEOUT := 5000        ; ms - DNS resolution timeout

;## Response Window UI Constants
RESPONSE_WINDOW_WIDTH := 800
RESPONSE_WINDOW_HEIGHT := 480
RESPONSE_BUTTON_WIDTH := 80
RESPONSE_GUI_MARGIN_RIGHT := 30
RESPONSE_GUI_MARGIN_BOTTOM := 55
RESPONSE_BUTTON_OFFSET := 40

;## Default Model Parameters
DEFAULT_MAX_TOKENS := 1000
DEFAULT_TEMPERATURE := 0.7
DEFAULT_TOP_P := 1.0

;## Input Validation Constants
MSGBOX_ERROR := 16                 ; Error icon for MsgBox

;# First-run setup
if not (FileExist(SETTINGS_FILE)) {
    ; Create GUI for provider selection
    providerGui := Gui("+AlwaysOnTop", "AI-Tools-AHK : Setup")
    providerGui.SetFont("s10")
    providerGui.Add("Text", "x20 y20 w360", "Choose your AI provider:")

    ; Add buttons for each provider
    openaiBtn := providerGui.Add("Button", "x20 y60 w360 h50", "OpenAI")
    geminiBtn := providerGui.Add("Button", "x20 y120 w360 h50", "Google Gemini")
    deepseekBtn := providerGui.Add("Button", "x20 y180 w360 h50", "DeepSeek")
    cancelBtn := providerGui.Add("Button", "x20 y240 w360 h40", "Cancel")

    ; Store selection in GUI object
    providerGui.selectedProvider := ""

    openaiBtn.OnEvent("Click", (*) => (providerGui.selectedProvider := "openai", providerGui.Hide()))
    geminiBtn.OnEvent("Click", (*) => (providerGui.selectedProvider := "gemini", providerGui.Hide()))
    deepseekBtn.OnEvent("Click", (*) => (providerGui.selectedProvider := "deepseek", providerGui.Hide()))
    cancelBtn.OnEvent("Click", (*) => (providerGui.selectedProvider := "cancel", providerGui.Hide()))
    providerGui.OnEvent("Close", (*) => (providerGui.selectedProvider := "cancel", providerGui.Hide()))
    providerGui.OnEvent("Escape", (*) => (providerGui.selectedProvider := "cancel", providerGui.Hide()))

    UIThemeApply(providerGui)
    providerGui.Show("w400 h300")

    ; Wait for user to make a selection
    while (providerGui.selectedProvider == "") {
        Sleep 100
    }

    selectedProvider := providerGui.selectedProvider
    providerGui.Destroy()

    if (selectedProvider == "cancel" or selectedProvider == "") {
        ExitApp
    }

    ; Determine provider and prompt for appropriate API key
    if (selectedProvider == "openai") {
        ; OpenAI selected
        api_key := InputBox("Enter your OpenAI API key`n`nGet your key from: https://platform.openai.com/account", "AI-Tools-AHK : Setup - OpenAI", "W500 H150").value
        if (api_key == "") {
            MsgBox("To use this script, you need to enter an API key. Please restart the script and try again.")
            ExitApp
        }
        defaultMode := "mode_chat_completion"
        settingsSection := "settings"
        apiKeyField := "default_api_key"
    } else if (selectedProvider == "deepseek") {
        api_key := InputBox("Enter your DeepSeek API key`n`nGet your key from: https://platform.deepseek.com/api_keys", "AI-Tools-AHK : Setup - DeepSeek", "W500 H150").value
        if (api_key == "") {
            MsgBox("To use this script, you need to enter an API key. Please restart the script and try again.")
            ExitApp
        }
        defaultMode := "mode_deepseek_flash"
        apiKeyField := "default_api_key_deepseek"
    } else {
        ; Google Gemini selected
        api_key := InputBox("Enter your Google Gemini API key`n`nGet your key from: https://aistudio.google.com/app/apikey", "AI-Tools-AHK : Setup - Google Gemini", "W500 H150").value
        if (api_key == "") {
            MsgBox("To use this script, you need to enter an API key. Please restart the script and try again.")
            ExitApp
        }
        defaultMode := "mode_gemini"
        settingsSection := "settings"
        apiKeyField := "default_api_key_gemini"
    }

    try {
        CreateFirstRunSettings(SETTINGS_FILE, SETTINGS_DEFAULT_FILE, api_key, defaultMode, apiKeyField)
    } catch as e {
        MsgBox("Error creating settings file: " e.Message, , MSGBOX_ERROR)
        ExitApp
    }
}

CreateFirstRunSettings(settingsFile, templateFile, apiKey, defaultMode, apiKeyField, faultInjector := unset) {
    if !FileExist(templateFile)
        throw Error("settings.ini.default not found. Please reinstall the script.")

    setupTempFile := settingsFile . ".setup.tmp"
    try {
        ; Build setup in a separate file so an interrupted write can be retried.
        FileCopy(templateFile, setupTempFile, 1)
        IniWrite(apiKey, setupTempFile, "settings", apiKeyField)
        if IsSet(faultInjector)
            faultInjector.Call("before_verify", setupTempFile, apiKeyField)

        IniWrite(defaultMode, setupTempFile, "settings", "default_mode")
        if (IniRead(setupTempFile, "settings", apiKeyField, "") != apiKey
            or IniRead(setupTempFile, "settings", "default_mode", "") != defaultMode) {
            throw Error("The selected provider settings could not be verified.")
        }

        ; FileMove without overwrite protects a settings file created by another process.
        FileMove(setupTempFile, settingsFile)
        return true
    } finally {
        if FileExist(setupTempFile)
            FileDelete(setupTempFile)
    }
}
global _registeredHotkeys := Map("hotkey_1", "", "hotkey_2", "", "menu_hotkey", "", "mine_hotkey", "", "cancel_hotkey", "", "ask_hotkey", "")
global _hotkeyHandlers := Map("hotkey_1", RunAutoPrompt, "hotkey_2", RunPopupMenuWithSelection, "menu_hotkey", RunPopupMenu, "mine_hotkey", VocabMine, "cancel_hotkey", CancelActiveRequest, "ask_hotkey", VocabAsk)

OnExit(HandleApplicationExit)
SetHotkeySyncCallback(SyncApplicationHotkeys)

;# Initialize configuration from modules
InitConfig()
; Load the persisted appearance lazily with the first real UI, not during startup.
UIThemeUsePreferenceLoader(() => VocabEnsureState().Get("appearance", "system"))

;# Start settings file monitoring
CheckSettings()

;# Initialize UI
InitPopupMenu()
InitTrayMenu()

;# Setup hotkeys
ApplyInitialHotkeys()
SetTimer(VocabChromeStartup, -1)

HandleApplicationExit(exitReason, exitCode) {
    SetTimer(CheckSettings, 0)
    SetTimer(CheckPendingReload, 0)
    ClearWaitTooltip()
    RestoreCursor()
    CloseAllResponseWindows()
}

ApplyInitialHotkeys() {
    global _registeredHotkeys, _hotkeyHandlers, MSGBOX_ERROR
    for hkName, handler in _hotkeyHandlers {
        try {
            hkVal := (hkName = "mine_hotkey" || hkName = "cancel_hotkey" || hkName = "ask_hotkey") ? GetActiveConfigSnapshot()["hotkeys"][hkName] : Trim(String(GetSetting("settings", hkName, "")))
            if (hkVal != "") {
                try {
                    SetApplicationHotkey(hkName, hkVal, handler, true)
                    _registeredHotkeys[hkName] := hkVal
                } catch as e {
                    MsgBox("Error setting " hkName " '" hkVal "': " e.Message, , MSGBOX_ERROR)
                }
            }
        } catch as e {
            MsgBox("Error reading " hkName " setting: " e.Message, , MSGBOX_ERROR)
        }
    }
}

SetApplicationHotkey(name, key, handler, enabled) {
    ; Only capture the global cancel chord while a request can actually be cancelled.
    if name = "cancel_hotkey"
        HotIf(CanCancelActiveRequest)
    else
        HotIf()
    try {
        if enabled
            Hotkey(key, handler, "On")
        else
            Hotkey(key, "Off")
    } finally HotIf()
}

SyncApplicationHotkeys(candidateHotkeys) {
    global _registeredHotkeys, _hotkeyHandlers
    disabledOld := []
    enabledNew := []

    try {
        for hkName, handler in _hotkeyHandlers {
            oldKey := _registeredHotkeys.Get(hkName, "")
            newKey := Trim(String(candidateHotkeys.Get(hkName, "")))
            if (oldKey != "" && StrLower(oldKey) != StrLower(newKey)) {
                try SetApplicationHotkey(hkName, oldKey, handler, false)
                disabledOld.Push(Map("name", hkName, "key", oldKey, "handler", handler))
            }
        }

        for hkName, handler in _hotkeyHandlers {
            oldKey := _registeredHotkeys.Get(hkName, "")
            newKey := Trim(String(candidateHotkeys.Get(hkName, "")))
            if (newKey != "" && (StrLower(oldKey) != StrLower(newKey))) {
                SetApplicationHotkey(hkName, newKey, handler, true)
                enabledNew.Push(Map("name", hkName, "key", newKey, "handler", handler))
            }
        }

        for hkName, handler in _hotkeyHandlers
            _registeredHotkeys[hkName] := Trim(String(candidateHotkeys.Get(hkName, "")))
        return Map("ok", true)
    } catch as e {
        for _, item in enabledNew {
            try SetApplicationHotkey(item["name"], item["key"], item["handler"], false)
        }
        for _, item in disabledOld {
            try SetApplicationHotkey(item["name"], item["key"], item["handler"], true)
        }
        return Map("ok", false, "error", "Invalid hotkey configuration: " e.Message)
    }
}

RunAutoPrompt(*) {
    global _captureActive
    if (IsRequestOrCaptureBusy()) {
        ShowBusyTooltip()
        return
    }
    _captureActive := true
    try {
        captured := SelectText()
    } finally {
        _captureActive := false
        SchedulePendingReloadIfIdle()
    }
    PromptHandler(GetSetting("settings", "hotkey_1_prompt"), false, captured)
    SchedulePendingReloadIfIdle()
}

RunPopupMenuWithSelection(*) {
    global _captureActive, _popupMenuOpen, _pendingSelection, _pendingSelectionReady
    if (IsRequestOrCaptureBusy()) {
        ShowBusyTooltip()
        return
    }
    _captureActive := true
    try {
        _pendingSelection := SelectText()
        _pendingSelectionReady := true
        _popupMenuOpen := true
    } finally {
        _captureActive := false
        if (!_popupMenuOpen) {
            ClearPendingCaptureContext()
            SchedulePendingReloadIfIdle()
        }
    }
    if (!_popupMenuOpen)
        return
    try {
        ShowPopupMenu()
    } finally {
        _popupMenuOpen := false
        if (_pendingSelectionReady) {
            ClearPendingCaptureContext()
        } else {
            _pendingSelection := ""
            _pendingSelectionReady := false
        }
        SchedulePendingReloadIfIdle()
    }
}

RunPopupMenu(*) {
    ExecutePopupMenuHotkey()
}
