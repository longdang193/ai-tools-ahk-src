; Config.ahk - Settings and configuration management
; Part of ai-tools-ahk - https://github.com/ecornell/ai-tools-ahk

;# Globals (shared with main script)
global _settingsCache := Map()
global _lastModified := ""
global _lastFailedModified := ""
global _debug := false
global _reload_on_change := false
global _configSnapshot := ""
global _configGeneration := 0
global _configPinned := false
global _configSourcePath := ""
global _pendingReload := false
global _pendingReloadSource := ""
global _captureActive := false
global _popupMenuOpen := false
global _reviewActive := false
global _hotkeySyncCallback := ""
global _reloadHooks := ""
global _lastReloadDiagnostics := []
global _lastReloadErrors := []

;# Register hotkey sync callback (provided by entry script)
SetHotkeySyncCallback(callback) {
    global _hotkeySyncCallback
    _hotkeySyncCallback := callback
}

;# Initialize configuration on startup (one validated generation)
InitConfig() {
    global _configPinned, _lastFailedModified, SETTINGS_FILE, TRAY_TIP_DURATION, MSGBOX_ERROR

    _configPinned := true
    _lastFailedModified := ""
    candidate := BuildConfigSnapshot(SETTINGS_FILE, true)
    if (candidate["errors"].Length > 0) {
        for _, errMsg in candidate["errors"]
            LogDebug("Error: Startup configuration validation failed: " errMsg)
        if (IsObject(candidate["parsed"]) && candidate["parsed"]["sections"].Count > 0)
            ActivateConfigSnapshot(candidate)
        errOpt := IsSet(MSGBOX_ERROR) ? MSGBOX_ERROR : 16
        NotifyConfigMessage("Configuration warning on startup:`n`n" JoinConfigMessages(candidate["errors"], "`n"), "AI-Tools-AHK : Configuration Error", errOpt, true)
        return candidate
    }

    ActivateConfigSnapshot(candidate)
    if (candidate["diagnostics"].Length > 0) {
        for _, diag in candidate["diagnostics"]
            LogDebug("Warning: " diag)
        ShowConfigTrayTip("Menu Configuration Warning", FormatDiagnosticsSummary(candidate["diagnostics"]))
    }
    return candidate
}

;# Ensure an unpinned configuration snapshot is loaded for the current SETTINGS_FILE
EnsureConfigSnapshot() {
    global _configPinned, _configSnapshot, _configSourcePath, SETTINGS_FILE
    if (_configPinned)
        return
    if (!IsObject(_configSnapshot) || _configSourcePath != SETTINGS_FILE) {
        if (FileExist(SETTINGS_FILE)) {
            snapshot := BuildConfigSnapshot(SETTINGS_FILE, false)
            ActivateConfigSnapshot(snapshot)
        }
    }
}

;# Get active configuration generation number
GetConfigGeneration() {
    global _configGeneration
    return _configGeneration
}

;# Get active configuration snapshot (or empty string if unavailable)
GetActiveConfigSnapshot() {
    global _configSnapshot
    EnsureConfigSnapshot()
    return _configSnapshot
}

;# Return whether wait cursor replacement is explicitly enabled
IsWaitCursorEnabled() {
    EnsureConfigSnapshot()
    global _configSnapshot
    if (IsObject(_configSnapshot) && _configSnapshot.Has("waitCursorEnabled"))
        return _configSnapshot["waitCursorEnabled"]
    return false
}

;# Get setting from active configuration generation without caching missing-key defaults
GetSetting(section, key, defaultValue := "") {
    global _settingsCache, _configSnapshot

    EnsureConfigSnapshot()
    exactKey := section "." key
    if (_settingsCache.Has(exactKey))
        return _settingsCache.Get(exactKey)

    lowerKey := StrLower(section) "." StrLower(key)
    if (_settingsCache.Has(lowerKey))
        return _settingsCache.Get(lowerKey)

    if (IsObject(_configSnapshot) && _configSnapshot["values"].Has(lowerKey))
        return _configSnapshot["values"].Get(lowerKey)

    ; Missing settings are never cached because callers provide their own defaults.
    return defaultValue
}

;# Parse an INI file once into structured sections and normalized values
ParseIniSnapshot(filePath) {
    result := Map(
        "sourcePath", filePath,
        "readable", false,
        "lastModified", "",
        "sections", Map(),
        "values", Map(),
        "errors", []
    )

    if (filePath == "" || !FileExist(filePath)) {
        result["errors"].Push("Settings file not found: " filePath)
        return result
    }

    try {
        result["lastModified"] := FileGetTime(filePath)
        content := FileRead(filePath, "UTF-8")
    } catch as e {
        result["errors"].Push("Unable to read settings file '" filePath "': " e.Message)
        return result
    }

    result["readable"] := true
    currentSection := ""
    currentLower := ""
    lineNum := 0

    loop parse content, "`n" {
        lineNum++
        line := Trim(A_LoopField, " `t`r")
        if (line == "")
            continue
        firstChar := SubStr(line, 1, 1)
        if (firstChar == ";" || firstChar == "#")
            continue

        if (firstChar == "[") {
            if !(line ~= "^\[([^\[\]]+)\]$") {
                result["errors"].Push("Malformed INI section header at line " lineNum ": " line)
                currentSection := ""
                currentLower := ""
                continue
            }
            secName := SubStr(line, 2, -1)
            secLower := StrLower(secName)
            currentSection := secName
            currentLower := secLower
            if !result["sections"].Has(secLower) {
                result["sections"][secLower] := Map(
                    "name", secName,
                    "rawLines", [],
                    "entries", Map(),
                    "rawEntries", Map()
                )
            }
            continue
        }

        if (currentLower == "") {
            result["errors"].Push("Setting entry outside any [section] at line " lineNum ": " line)
            continue
        }

        secObj := result["sections"][currentLower]
        secObj["rawLines"].Push(line)

        pos := InStr(line, "=")
        if (pos) {
            key := Trim(SubStr(line, 1, pos - 1))
            if (key == "") {
                result["errors"].Push("Missing key before '=' in [" currentSection "] at line " lineNum)
                continue
            }
            rawVal := Trim(SubStr(line, pos + 1))
            secObj["rawEntries"][key] := UnescapeSetting(rawVal)

            stripped := StripIniQuotes(rawVal)
            normVal := IsNumber(stripped) ? Number(stripped) : UnescapeSetting(stripped)
            keyLower := StrLower(key)
            secObj["entries"][keyLower] := normVal
            result["values"][currentLower "." keyLower] := normVal
        }
    }

    if (result["sections"].Count == 0 && result["errors"].Length == 0)
        result["errors"].Push("Settings file contains no INI sections: " filePath)

    return result
}

StripIniQuotes(val) {
    if (StrLen(val) >= 2) {
        first := SubStr(val, 1, 1)
        last := SubStr(val, -1)
        if (first == '"' && last == '"')
            return SubStr(val, 2, -1)
    }
    return val
}

;# Build and validate one complete configuration snapshot from filePath
BuildConfigSnapshot(filePath, strictValidation := true) {
    parsed := ParseIniSnapshot(filePath)
    errors := []
    for _, errMsg in parsed["errors"]
        errors.Push(errMsg)

    selectionMappings := Map(
        "selection_process", BuildNormalizedSelectionMap(parsed, "selection_process", true),
        "selection_class", BuildNormalizedSelectionMap(parsed, "selection_class", false),
        "selection_title", BuildNormalizedSelectionMap(parsed, "selection_title", true)
    )

    popupMenu := ReadPopupMenuConfigurationFromParsed(parsed)
    diagnostics := []
    for _, diag in popupMenu["diagnostics"]
        diagnostics.Push(diag)

    values := parsed["values"]
    debugFlag := values.Has("settings.debug") ? ParseBooleanValue(values["settings.debug"], false) : false
    reloadFlag := values.Has("settings.reload_on_change") ? ParseBooleanValue(values["settings.reload_on_change"], false) : false

    waitCursorEnabled := false
    cursorWaitFile := values.Has("settings.cursor_wait_file") ? Trim(String(values["settings.cursor_wait_file"])) : ""
    if (values.Has("settings.wait_cursor") && Trim(String(values["settings.wait_cursor"])) != "") {
        waitCursorEnabled := ParseBooleanValue(values["settings.wait_cursor"], false)
    } else if (cursorWaitFile != "") {
        waitCursorEnabled := true
    }

    if (waitCursorEnabled && cursorWaitFile != "" && !(cursorWaitFile ~= "^(IDC_)?(?i:AppStarting|Arrow|Cross|Hand|Help|IBeam|No|SizeAll|SizeNESW|SizeNS|SizeNWSE|SizeWE|UpArrow|Wait)$")) {
        if (!FileExist(cursorWaitFile) && !FileExist(A_ScriptDir "\" cursorWaitFile))
            diagnostics.Push("Configured cursor_wait_file was not found: " cursorWaitFile)
    }

    hotkeys := Map(
        "hotkey_1", values.Has("settings.hotkey_1") ? Trim(String(values["settings.hotkey_1"])) : "",
        "hotkey_2", values.Has("settings.hotkey_2") ? Trim(String(values["settings.hotkey_2"])) : "",
        "menu_hotkey", values.Has("settings.menu_hotkey") ? Trim(String(values["settings.menu_hotkey"])) : "",
        "hotkey_1_prompt", values.Has("settings.hotkey_1_prompt") ? Trim(String(values["settings.hotkey_1_prompt"])) : "",
        "mine_hotkey", values.Has("settings.mine_hotkey") ? Trim(String(values["settings.mine_hotkey"])) : "^!m",
        "cancel_hotkey", values.Has("settings.cancel_hotkey") ? Trim(String(values["settings.cancel_hotkey"])) : "^!Escape",
        "ask_hotkey", values.Has("settings.ask_hotkey") ? Trim(String(values["settings.ask_hotkey"])) : "^!+m"
    )

    ; Never replace an existing shortcut on upgrade, including modifier-order aliases.
    for _, name in ["hotkey_1", "hotkey_2", "menu_hotkey"] {
        if hotkeys["mine_hotkey"] != "" && NormalizeMineHotkey(hotkeys[name]) = NormalizeMineHotkey(hotkeys["mine_hotkey"]) {
            diagnostics.Push("Vocabulary Capture shortcut conflicts with " name "; use Mine vocabulary in the menu instead.")
            hotkeys["mine_hotkey"] := ""
        }
    }

    ; The new cancellation shortcut must not replace any existing binding.
    for _, name in ["hotkey_1", "hotkey_2", "menu_hotkey", "mine_hotkey"] {
        if hotkeys["cancel_hotkey"] != "" && NormalizeMineHotkey(hotkeys[name]) = NormalizeMineHotkey(hotkeys["cancel_hotkey"]) {
            diagnostics.Push("Cancel request shortcut conflicts with " name "; use Cancel AI or the tray menu instead.")
            hotkeys["cancel_hotkey"] := ""
        }
    }

    ; The Ask shortcut is new; preserve every existing prompt, Mine and
    ; cancellation binding, including equivalent modifier-order aliases.
    for _, name in ["hotkey_1", "hotkey_2", "menu_hotkey", "mine_hotkey", "cancel_hotkey"] {
        if hotkeys["ask_hotkey"] != "" && NormalizeMineHotkey(hotkeys[name]) = NormalizeMineHotkey(hotkeys["ask_hotkey"]) {
            diagnostics.Push("Ask & Mine shortcut conflicts with " name "; use Ask & Mine in the menu instead.")
            hotkeys["ask_hotkey"] := ""
        }
    }

    if (strictValidation && parsed["readable"]) {
        if !parsed["sections"].Has("settings") {
            errors.Push("Missing required [settings] section.")
        } else {
            defaultMode := values.Has("settings.default_mode") ? Trim(String(values["settings.default_mode"])) : ""
            if (defaultMode == "") {
                errors.Push("Missing required [settings] default_mode.")
            } else if !parsed["sections"].Has(StrLower(defaultMode)) {
                errors.Push("Configured default_mode '" defaultMode "' has no [" defaultMode "] section.")
            }
        }

        seenHotkeys := Map()
        for _, hkName in ["hotkey_1", "hotkey_2", "menu_hotkey"] {
            hkVal := hotkeys[hkName]
            if (hkVal == "")
                continue
            hkNorm := StrLower(hkVal)
            if (seenHotkeys.Has(hkNorm)) {
                errors.Push("Duplicate hotkey '" hkVal "' configured for both " seenHotkeys[hkNorm] " and " hkName ".")
            } else {
                seenHotkeys[hkNorm] := hkName
            }
        }

        if (hotkeys["hotkey_1"] != "") {
            h1Prompt := hotkeys["hotkey_1_prompt"]
            if (h1Prompt == "") {
                errors.Push("hotkey_1 is configured without [settings] hotkey_1_prompt.")
            } else if (!parsed["sections"].Has(StrLower(h1Prompt)) || Trim(String(values.Get(StrLower(h1Prompt) ".prompt", ""))) == "") {
                errors.Push("Configured hotkey_1_prompt '" h1Prompt "' is missing or has an empty 'prompt' value.")
            }
        }
    }

    return Map(
        "generation", 0,
        "sourcePath", filePath,
        "lastModified", parsed["lastModified"],
        "parsed", parsed,
        "values", values,
        "selectionMappings", selectionMappings,
        "popupMenu", popupMenu,
        "hotkeys", hotkeys,
        "debug", debugFlag,
        "reloadOnChange", reloadFlag,
        "waitCursorEnabled", waitCursorEnabled,
        "cursorWaitFile", cursorWaitFile,
        "diagnostics", diagnostics,
        "errors", errors
    )
}

BuildNormalizedSelectionMap(parsed, sectionName, lowercaseKeys := false) {
    result := Map()
    secLower := StrLower(sectionName)
    if (!parsed["sections"].Has(secLower))
        return result
    for rawKey, val in parsed["sections"][secLower]["rawEntries"] {
        normKey := lowercaseKeys ? StrLower(rawKey) : rawKey
        result[normKey] := val
    }
    return result
}

;# Publish a validated snapshot atomically as the active configuration generation
ActivateConfigSnapshot(snapshot) {
    global _settingsCache, _configSnapshot, _configGeneration, _configSourcePath
    global _lastModified, _debug, _reload_on_change

    _configGeneration += 1
    snapshot["generation"] := _configGeneration
    _configSnapshot := snapshot
    _configSourcePath := snapshot["sourcePath"]
    _lastModified := snapshot["lastModified"]
    _debug := snapshot["debug"]
    _reload_on_change := snapshot["reloadOnChange"]

    _settingsCache.Clear()
    for lowerKey, val in snapshot["values"]
        _settingsCache.Set(lowerKey, val)
}

;# Validate that a setting is not empty or a placeholder
IsValidSetting(value, fieldName := "") {
    ; Check if setting is empty, unset (matches field name), or still has default placeholder
    if (value == "" or value == fieldName or value == "model" or value == "endpoint" or value == "default_api_key" or value == "default_api_key_gemini" or value == "default_api_key_deepseek") {
        return false
    }
    return true
}

;# Unescape setting values (handle \n, etc.)
UnescapeSetting(obj) {
    obj := StrReplace(obj, "\n", "`n")
    return obj
}

;# Load selection mapping from active configuration generation (normalized once)
LoadSelectionMapping(sectionName) {
    global _configSnapshot
    EnsureConfigSnapshot()
    secLower := StrLower(sectionName)
    if (IsObject(_configSnapshot) && _configSnapshot["selectionMappings"].Has(secLower))
        return _configSnapshot["selectionMappings"][secLower]
    return Map()
}

;# Return true when capture, popup menu, review, or an active request owns mutable state
IsConfigReloadDeferred() {
    global _running, _activeRequestContext, _captureActive, _popupMenuOpen, _pendingSelectionReady, _reviewActive
    requestRunning := IsSet(_running) && _running
    hasActiveCtx := IsSet(_activeRequestContext) && IsObject(_activeRequestContext)
    selectionReady := IsSet(_pendingSelectionReady) && _pendingSelectionReady
    return requestRunning || hasActiveCtx || _captureActive || _popupMenuOpen || selectionReady || _reviewActive
}

;# Request a configuration reload (safe around capture, review, popup, and requests)
RequestSettingsReload(source := "manual") {
    global _pendingReload, _pendingReloadSource, TRAY_TIP_DURATION
    if (IsConfigReloadDeferred()) {
        _pendingReload := true
        _pendingReloadSource := (source == "manual" || _pendingReloadSource == "manual") ? "manual" : "auto"
        if (source == "manual")
            ShowConfigTrayTip("Reload Settings", "Settings reload deferred until active work finishes.")
        SetTimer(CheckPendingReload, 250)
        return false
    }
    return ApplySettingsReload(source)
}

;# Timer callback for deferred reloads
CheckPendingReload(*) {
    global _pendingReload, _pendingReloadSource
    if (!_pendingReload) {
        SetTimer(CheckPendingReload, 0)
        return
    }
    if (IsConfigReloadDeferred())
        return
    SetTimer(CheckPendingReload, 0)
    src := _pendingReloadSource != "" ? _pendingReloadSource : "manual"
    _pendingReload := false
    _pendingReloadSource := ""
    ApplySettingsReload(src)
}

;# Promptly process a deferred reload when owned work ends
SchedulePendingReloadIfIdle() {
    global _pendingReload
    if (_pendingReload && !IsConfigReloadDeferred())
        SetTimer(CheckPendingReload, -10)
}

;# Validate candidate settings and atomically swap active generation on success
ApplySettingsReload(source := "manual") {
    global _configPinned, _hotkeySyncCallback, _lastFailedModified, _reload_on_change
    global _lastReloadDiagnostics, _lastReloadErrors
    global SETTINGS_FILE, SETTINGS_CHECK_INTERVAL, MSGBOX_ERROR

    _configPinned := true
    _lastReloadDiagnostics := []
    _lastReloadErrors := []

    errOpt := IsSet(MSGBOX_ERROR) ? MSGBOX_ERROR : 16
    checkInterval := IsSet(SETTINGS_CHECK_INTERVAL) ? SETTINGS_CHECK_INTERVAL : 30000

    candidate := BuildConfigSnapshot(SETTINGS_FILE, true)
    if (candidate["errors"].Length > 0) {
        _lastReloadErrors := candidate["errors"]
        errText := JoinConfigMessages(candidate["errors"], "`n")
        LogDebug("Error: Settings reload rejected (" source "): " JoinConfigMessages(candidate["errors"], "; "))
        if (source == "manual") {
            NotifyConfigMessage("Settings reload failed. Keeping active configuration.`n`n" errText, "AI-Tools-AHK : Reload Error", errOpt, true)
        } else {
            if (_lastFailedModified != candidate["lastModified"] || candidate["lastModified"] == "") {
                _lastFailedModified := candidate["lastModified"]
                ShowConfigTrayTip("Settings Reload Failed", errText)
            }
        }
        return false
    }

    if (IsObject(_hotkeySyncCallback)) {
        syncResult := _hotkeySyncCallback.Call(candidate["hotkeys"])
        if (IsObject(syncResult) && !syncResult.Get("ok", true)) {
            errMsg := syncResult.Get("error", "Failed to apply configured hotkeys.")
            _lastReloadErrors := [errMsg]
            LogDebug("Error: Settings reload rejected during hotkey sync (" source "): " errMsg)
            if (source == "manual") {
                NotifyConfigMessage("Settings reload failed. Keeping active configuration.`n`n" errMsg, "AI-Tools-AHK : Reload Error", errOpt, true)
            } else {
                if (_lastFailedModified != candidate["lastModified"]) {
                    _lastFailedModified := candidate["lastModified"]
                    ShowConfigTrayTip("Settings Reload Failed", errMsg)
                }
            }
            return false
        }
    }

    ActivateConfigSnapshot(candidate)
    _lastFailedModified := ""
    _lastReloadDiagnostics := candidate["diagnostics"]

    InvalidateResponseCSSCache()
    InitPopupMenu()

    if (_reload_on_change)
        SetTimer(CheckSettings, -checkInterval)
    else
        SetTimer(CheckSettings, 0)

    if (candidate["diagnostics"].Length > 0) {
        for _, diag in candidate["diagnostics"]
            LogDebug("Warning: " diag)
        ShowConfigTrayTip("Settings Reloaded with Warnings", FormatDiagnosticsSummary(candidate["diagnostics"]))
    } else {
        ShowConfigTrayTip("Settings Reloaded", "Configuration reloaded (generation " GetConfigGeneration() ").")
    }
    return true
}

;# Check for settings file changes and reload using the unified validated path
CheckSettings(*) {
    global _reload_on_change, _lastModified, SETTINGS_FILE, SETTINGS_CHECK_INTERVAL
    checkInterval := IsSet(SETTINGS_CHECK_INTERVAL) ? SETTINGS_CHECK_INTERVAL : 30000

    if (_reload_on_change and FileExist(SETTINGS_FILE)) {
        lastModified := FileGetTime(SETTINGS_FILE)
        if (lastModified != _lastModified) {
            RequestSettingsReload("auto")
        }
        if (_reload_on_change)
            SetTimer(CheckSettings, -checkInterval)
    } else {
        SetTimer(CheckSettings, 0)
    }
}

;# Clear settings cache (for tests / explicit cache invalidation)
ReloadSettingsCache() {
    global _settingsCache, _configSnapshot, _configSourcePath
    _settingsCache.Clear()
    _configSnapshot := ""
    _configSourcePath := ""
}

ShowConfigTrayTip(title, message) {
    global _reloadHooks, TRAY_TIP_DURATION
    if (IsObject(_reloadHooks) && _reloadHooks.Has("trayTip")) {
        _reloadHooks["trayTip"].Call(title, message)
        return
    }
    duration := IsSet(TRAY_TIP_DURATION) ? TRAY_TIP_DURATION : 5000
    TrayTip(title, message, duration)
}

NotifyConfigMessage(message, title := "", options := "", isError := false) {
    global _reloadHooks
    if (IsObject(_reloadHooks) && _reloadHooks.Has("notify")) {
        _reloadHooks["notify"].Call(message, title, options, isError)
        return
    }
    MsgBox(message, title, options)
}

JoinConfigMessages(items, delimiter := "`n") {
    result := ""
    for index, item in items
        result .= (index == 1 ? "" : delimiter) item
    return result
}

FormatDiagnosticsSummary(diagnostics) {
    if (diagnostics.Length == 0)
        return ""
    if (diagnostics.Length == 1)
        return diagnostics[1]
    return diagnostics[1] "`n(+" (diagnostics.Length - 1) " more warning(s); enable debug=true for full log)"
}


; Compare the normal Ctrl/Alt/Shift/Win shortcut spelling independent of order.
NormalizeMineHotkey(key) {
    key := StrLower(Trim(key))
    if !RegExMatch(key, "^([~*$<>^!+#]*)(.+)$", &m)
        return key
    normal := ""
    for _, symbol in ["^", "!", "+", "#"] {
        if InStr(m[1], symbol)
            normal .= symbol
    }
    keyName := m[2] = "esc" ? "escape" : m[2]
    return normal keyName
}
