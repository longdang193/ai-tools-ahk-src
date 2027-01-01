; UI.ahk - User interface (menus, GUI, tray)
; Part of ai-tools-ahk - https://github.com/ecornell/ai-tools-ahk

#Include %A_LineFile%\..\Appearance.ahk

;# Globals (shared with main script)
global _iMenu := ""
global _displayResponse := false
global RESPONSE_FONT_SIZE := 20
global _responseViewers := Map()
global _responseViewerPool := []
global _responseHotkeyRefCounts := Map("^a", 0, "^c", 0)
global _responseCssCache := unset
global _lastMenuOpenMetrics := ""

;# Return popup menu configuration from active generation when pinned, otherwise parse SETTINGS_FILE
GetPopupMenuConfiguration() {
    global _configPinned, _configSnapshot, _configSourcePath, SETTINGS_FILE
    if (_configPinned && IsObject(_configSnapshot) && _configSnapshot.Has("popupMenu") && _configSourcePath == SETTINGS_FILE)
        return _configSnapshot["popupMenu"]
    return ReadPopupMenuConfiguration()
}

;# Parse popup_menu into validated prompt, group, and separator records.
ReadPopupMenuConfiguration() {
    global SETTINGS_FILE
    parsed := ParseIniSnapshot(SETTINGS_FILE)
    if (!parsed["readable"])
        return Map("entries", [], "diagnostics", [])
    config := ReadPopupMenuConfigurationFromParsed(parsed)
    for _, diagnostic in config["diagnostics"]
        LogDebug("Warning: " diagnostic)
    return config
}

ReadPopupMenuConfigurationFromParsed(parsed) {
    entries := []
    diagnostics := []

    if (!IsObject(parsed) || !parsed["sections"].Has("popup_menu"))
        return Map("entries", entries, "diagnostics", diagnostics)

    for _, reference in parsed["sections"]["popup_menu"]["rawLines"] {
        if (reference == "")
            continue
        if (reference == "-") {
            entries.Push(Map("type", "separator"))
            continue
        }

        if (SubStr(reference, 1, 6) == "group_") {
            groupEntry := ReadPromptGroup(reference, diagnostics, parsed)
            if IsObject(groupEntry)
                entries.Push(groupEntry)
            continue
        }

        promptEntry := ReadPromptMenuEntry(reference, diagnostics, "popup_menu", parsed)
        if IsObject(promptEntry)
            entries.Push(promptEntry)
    }

    entries := ValidatePopupMenuLevel(entries, diagnostics)
    nonEmptyEntries := []
    for _, entry in entries {
        if (entry["type"] == "group") {
            entry["items"] := ValidatePopupMenuLevel(entry["items"], diagnostics, entry["name"])
            if (entry["items"].Length == 0) {
                diagnostics.Push("Prompt group has no valid prompt entries: " entry["name"])
                continue
            }
        }
        nonEmptyEntries.Push(entry)
    }
    entries := nonEmptyEntries

    return Map("entries", entries, "diagnostics", diagnostics)
}

ReadIniSectionField(sectionName, keyName, fallbackValue, parsed := "") {
    global SETTINGS_FILE
    if (IsObject(parsed)) {
        secLower := StrLower(sectionName)
        if (parsed.Has("sections") && IsObject(parsed["sections"]) && parsed["sections"].Has(secLower)) {
            sec := parsed["sections"][secLower]
            keyLower := StrLower(keyName)
            if (sec.Has("entries") && IsObject(sec["entries"]) && sec["entries"].Has(keyLower))
                return String(sec["entries"][keyLower])
        }
        return fallbackValue
    }
    return IniRead(SETTINGS_FILE, sectionName, keyName, fallbackValue)
}

ReadPromptGroup(groupName, diagnostics, parsed := "") {
    if !(groupName ~= "^group_[A-Za-z0-9_]+$") {
        diagnostics.Push("Malformed group reference: " groupName)
        return ""
    }

    missing := Chr(1) "missing" Chr(1)
    label := ReadIniSectionField(groupName, "menu_text", missing, parsed)
    promptList := ReadIniSectionField(groupName, "items", missing, parsed)
    if (label == missing || Trim(label) == "" || promptList == missing || Trim(promptList) == "") {
        diagnostics.Push("Malformed prompt group " groupName ": menu_text and items are required in [" groupName "]")
        return ""
    }

    children := []
    seenPrompts := Map()
    for _, rawPromptName in StrSplit(promptList, ",") {
        promptName := Trim(rawPromptName, " `t`r")
        if (promptName == "") {
            diagnostics.Push("Malformed prompt reference in " groupName ": empty item in items list")
            continue
        }
        if (seenPrompts.Has(promptName)) {
            diagnostics.Push("Duplicate prompt reference in " groupName ": " promptName " (skipped duplicate)")
            continue
        }
        seenPrompts[promptName] := true
        child := ReadPromptMenuEntry(promptName, diagnostics, groupName, parsed)
        if !IsObject(child)
            continue
        children.Push(child)
    }

    if (children.Length == 0) {
        diagnostics.Push("Malformed prompt group " groupName ": no valid prompt references")
        return ""
    }
    return Map("type", "group", "name", groupName, "label", label, "items", children)
}

ReadPromptMenuEntry(promptName, diagnostics, parentName := "popup_menu", parsed := "") {
    if !(promptName ~= "^prompt_[A-Za-z0-9_]+$") {
        diagnostics.Push("Malformed prompt reference in " parentName ": " promptName)
        return ""
    }
    missing := Chr(1) "missing" Chr(1)
    prompt := ReadIniSectionField(promptName, "prompt", missing, parsed)
    if (prompt == missing || Trim(prompt) == "") {
        diagnostics.Push("Missing or malformed prompt reference in " parentName ": [" promptName "] requires a non-empty 'prompt' setting")
        return ""
    }
    label := ReadIniSectionField(promptName, "menu_text", promptName, parsed)
    if (Trim(label) == "")
        label := promptName
    return Map("type", "prompt", "name", promptName, "label", label)
}

; Return the single declared accelerator, ignoring escaped literal && markers.
GetDeclaredMenuAccelerator(label) {
    key := ""
    count := 0
    index := 1
    while (index <= StrLen(label)) {
        if (SubStr(label, index, 1) != "&") {
            index++
            continue
        }
        if (SubStr(label, index + 1, 1) == "&") {
            index += 2
            continue
        }
        count++
        if (index < StrLen(label))
            key := StrLower(SubStr(label, index + 1, 1))
        index += 2
    }
    return Map("count", count, "key", key)
}

EscapeMenuAmpersands(label) {
    return StrReplace(label, "&", "&&")
}

ValidatePopupMenuLevel(entries, diagnostics, levelName := "popup_menu") {
    firstOwner := Map()
    collisionNames := Map()
    colliding := Map()
    malformed := Map()
    used := Map()

    for _, entry in entries {
        if (entry["type"] == "separator")
            continue
        accelerator := GetDeclaredMenuAccelerator(entry["label"])
        entry["declaredAccelerator"] := accelerator["key"]
        if (accelerator["count"] > 1 || (accelerator["count"] == 1 && accelerator["key"] == "")) {
            malformed[entry["name"]] := true
            diagnostics.Push("Malformed accelerator in " entry["name"] " at " levelName " ('" entry["label"] "'); keeping item mouse-selectable without accelerator")
        } else if (accelerator["count"] == 1) {
            key := accelerator["key"]
            if !firstOwner.Has(key) {
                firstOwner[key] := entry["name"]
                used[key] := true
            } else {
                colliding[entry["name"]] := key
                if !collisionNames.Has(key)
                    collisionNames[key] := [firstOwner[key]]
                collisionNames[key].Push(entry["name"])
            }
        }
    }

    for key, names in collisionNames {
        diagnostics.Push("Conflicting accelerator &" key " at " levelName ": " JoinArray(names, ", ") " (kept '" firstOwner[key] "'; remaining entries stay mouse-selectable without &" key ")")
    }

    filtered := []
    autoIndex := 1
    for _, entry in entries {
        if (entry["type"] == "separator") {
            filtered.Push(entry)
            continue
        }
        if (malformed.Has(entry["name"]) || colliding.Has(entry["name"])) {
            entry["label"] := EscapeMenuAmpersands(StripMenuAccelerators(entry["label"]))
            entry["declaredAccelerator"] := ""
            filtered.Push(entry)
            continue
        }
        if (entry["declaredAccelerator"] == "") {
            loop 36 {
                key := GetAutomaticMenuAccelerator(autoIndex)
                autoIndex++
                if (key == "")
                    break
                if !used.Has(key) {
                    used[key] := true
                    entry["label"] := "&" key " - " entry["label"]
                    break
                }
            }
        } else {
            used[entry["declaredAccelerator"]] := true
        }
        filtered.Push(entry)
    }
    return filtered
}

GetAutomaticMenuAccelerator(index) {
    if (index >= 1 && index <= 9)
        return String(index)
    if (index == 10)
        return "0"
    if (index >= 11 && index <= 36)
        return Chr(index + 86)
    return ""
}

JoinArray(items, delimiter) {
    result := ""
    for index, item in items
        result .= (index == 1 ? "" : delimiter) item
    return result
}

GetPopupMenuPromptNames() {
    names := []
    for _, item in BuildReviewPromptItems(GetPopupMenuConfiguration()["entries"])
        names.Push(item["promptName"])
    return names
}

BuildReviewPromptItems(entries) {
    items := []
    for _, entry in entries {
        if (entry["type"] == "prompt")
            items.Push(Map("promptName", entry["name"], "label", StripMenuAccelerators(entry["label"])))
        else if (entry["type"] == "group") {
            for _, child in entry["items"]
                items.Push(Map("promptName", child["name"], "label", StripMenuAccelerators(child["label"])))
        }
    }
    return items
}

;# Build review prompt list while preserving an invoked prompt absent from popup_menu
BuildReviewPromptList(entries, initialPromptName := "") {
    items := BuildReviewPromptItems(entries)
    if (initialPromptName != "" && FindReviewPromptIndex(items, initialPromptName) == 0) {
        rawLabel := GetSetting(initialPromptName, "menu_text", initialPromptName)
        cleanLabel := StripMenuAccelerators(String(rawLabel))
        if (Trim(cleanLabel) == "")
            cleanLabel := initialPromptName
        items.Push(Map("promptName", initialPromptName, "label", cleanLabel))
    } else if (items.Length == 0) {
        items.Push(Map("promptName", initialPromptName, "label", initialPromptName))
    }
    return items
}

FindReviewPromptIndex(items, promptName) {
    for index, item in items {
        if (item["promptName"] == promptName)
            return index
    }
    return 0
}

CreatePromptMenuCallback(promptName, dispatchFn := "") {
    return DispatchPromptMenuItem.Bind(promptName, dispatchFn)
}

DispatchPromptMenuItem(promptName, dispatchFn := "", *) {
    if IsObject(dispatchFn)
        return dispatchFn.Call(promptName)
    return DispatchPromptMenuSelection(promptName)
}

DispatchPromptMenuSelection(promptName) {
    global _pendingSelection, _pendingSelectionReady, _pendingTargetHwnd, _pendingTargetContext
    global _pendingCaptureHooks, _pendingInvocationActive, _captureActive
    if (_pendingSelectionReady) {
        captured := _pendingSelection
        _pendingSelection := ""
        _pendingSelectionReady := false
        if (IsObject(captured)) {
            targetContext := captured.Get("targetContext", "")
            PromptHandler(promptName, false, captured, targetContext)
        } else {
            PromptHandler(promptName, false, captured)
        }
    } else if (_pendingInvocationActive) {
        targetHwnd := _pendingTargetHwnd
        targetContext := _pendingTargetContext
        if !targetHwnd {
            captured := BuildSelectionCaptureResult(false, "", "missing_target", targetContext, A_TickCount)
        } else {
            _captureActive := true
            try captured := CaptureMenuSelection(targetHwnd, CLIPBOARD_WAIT_SHORT, _pendingCaptureHooks, targetContext)
            finally _captureActive := false
        }
        PromptHandler(promptName, false, captured, targetContext)
    } else {
        PromptHandler(promptName)
    }
}

IsRequestOrCaptureBusy() {
    global _running, _captureActive, _popupMenuOpen, _vocabBusy
    return (IsSet(_running) && _running)
        || (IsSet(_captureActive) && _captureActive)
        || (IsSet(_popupMenuOpen) && _popupMenuOpen)
        || (IsSet(_vocabBusy) && _vocabBusy)
}

ShowBusyTooltip(message := "Request already in progress. Please wait for it to complete.", hooks := "") {
    global TOOLTIP_CLEAR_DELAY
    if (IsObject(hooks) && hooks.Has("busyNotify")) {
        hooks["busyNotify"].Call(message)
        return
    }
    clearDelay := IsSet(TOOLTIP_CLEAR_DELAY) ? TOOLTIP_CLEAR_DELAY : 2000
    ToolTip(message)
    SetTimer(() => ToolTip(), -clearDelay)
}

ClearPendingCaptureContext() {
    global _pendingSelection, _pendingSelectionReady, _pendingTargetHwnd, _pendingTargetContext, _pendingCaptureHooks
    global _pendingInvocationActive
    global _lastInputAcquisitionMs, _lastInputAcquisitionStart, _activeTargetContext
    _pendingSelection := ""
    _pendingSelectionReady := false
    _pendingTargetHwnd := 0
    _pendingTargetContext := ""
    _pendingCaptureHooks := ""
    _pendingInvocationActive := false
    _lastInputAcquisitionMs := 0
    _lastInputAcquisitionStart := 0
    _activeTargetContext := ""
}

GetMenuTargetWindow(hooks := "") {
    if (IsObject(hooks) && hooks.Has("getTargetWindow"))
        return hooks["getTargetWindow"].Call()
    try return WinGetID("A")
    catch
        return 0
}

GetMenuTargetProcessName(targetHwnd, hooks := "") {
    if (IsObject(hooks) && hooks.Has("getProcessName"))
        return hooks["getProcessName"].Call(targetHwnd)
    if (!targetHwnd)
        return ""
    try return WinGetProcessName("ahk_id " targetHwnd)
    catch
        return ""
}

CaptureMenuSelection(targetHwnd, waitSeconds, hooks := "", targetContext := "") {
    if (IsObject(hooks) && hooks.Has("captureSelection"))
        return hooks["captureSelection"].Call(targetHwnd, waitSeconds)
    return CaptureExistingSelection(targetHwnd, waitSeconds, targetContext)
}

ShowMenuForHotkey(hooks := "") {
    if (IsObject(hooks) && hooks.Has("showMenu"))
        return hooks["showMenu"].Call()
    ShowPopupMenu()
}

RecordMenuOpenMetrics(captureBeforeMenu, startedAt, captureElapsedMs := 0, outcome := "shown") {
    global _lastMenuOpenMetrics
    menuOpenMs := A_TickCount - startedAt
    _lastMenuOpenMetrics := Map(
        "captureBeforeMenu", !!captureBeforeMenu,
        "menuOpenMs", menuOpenMs,
        "captureMs", captureElapsedMs,
        "outcome", outcome
    )
    LogDebug(Format("menu_open_metrics outcome={} capture_before_menu={} menu_open_ms={} capture_ms={}", outcome, captureBeforeMenu ? 1 : 0, menuOpenMs, captureElapsedMs))
    return _lastMenuOpenMetrics
}

ExecutePopupMenuHotkey(hooks := "") {
    global _captureActive, _popupMenuOpen, _pendingSelection, _pendingSelectionReady
    global _pendingTargetHwnd, _pendingTargetContext, _pendingCaptureHooks, _pendingInvocationActive
    global CLIPBOARD_WAIT_SHORT

    if (IsRequestOrCaptureBusy()) {
        ShowBusyTooltip("Request already in progress. Please wait for it to complete.", hooks)
        return false
    }

    menuEntryStart := A_TickCount
    targetHwnd := GetMenuTargetWindow(hooks)
    targetContext := targetHwnd ? CaptureTargetContext(targetHwnd) : ""
    processName := GetMenuTargetProcessName(targetHwnd, hooks)
    strategy := GetSelectionStrategy(processName)
    waitSeconds := IsSet(CLIPBOARD_WAIT_SHORT) ? CLIPBOARD_WAIT_SHORT : 1
    captureElapsedMs := 0
    _pendingTargetHwnd := targetHwnd
    _pendingTargetContext := targetContext
    _pendingCaptureHooks := hooks
    _pendingInvocationActive := true

    if (strategy["captureBeforeMenu"]) {
        _captureActive := true
        try {
            capture := CaptureMenuSelection(targetHwnd, waitSeconds, hooks, targetContext)
            captureElapsedMs := IsObject(capture) ? capture.Get("elapsedMs", 0) : 0
            _pendingSelection := capture
            _pendingSelectionReady := true
            _popupMenuOpen := true
        } finally {
            _captureActive := false
            if (!_popupMenuOpen) {
                RecordMenuOpenMetrics(true, menuEntryStart, captureElapsedMs, "capture_error")
                ClearPendingCaptureContext()
                SchedulePendingReloadIfIdle()
            }
        }
    } else {
        ClearPendingCaptureContext()
        _pendingTargetHwnd := targetHwnd
        _pendingTargetContext := targetContext
        _pendingCaptureHooks := hooks
        _pendingInvocationActive := true
        _popupMenuOpen := true
    }

    if (!_popupMenuOpen)
        return false

    RecordMenuOpenMetrics(strategy["captureBeforeMenu"], menuEntryStart, captureElapsedMs, "shown")
    try {
        ShowMenuForHotkey(hooks)
    } finally {
        _popupMenuOpen := false
        if (_pendingSelectionReady) {
            ClearPendingCaptureContext()
        } else if (_pendingInvocationActive) {
            _pendingSelection := ""
            _pendingSelectionReady := false
            _pendingTargetHwnd := 0
            _pendingTargetContext := ""
            _pendingCaptureHooks := ""
            _pendingInvocationActive := false
        }
        SchedulePendingReloadIfIdle()
    }
    return true
}

;# Strip AHK menu accelerator markers from a label (single &, keep literal && as &)
StripMenuAccelerators(label) {
    if (label == "")
        return label

    placeholder := Chr(0xE000)  ; private-use marker unlikely to appear
    label := StrReplace(label, "&&", placeholder)
    label := StrReplace(label, "&", "")
    label := StrReplace(label, placeholder, "&")
    return label
}

;# Review prompt + selected text before sending to API
; Returns Map with keys: cancelled, promptName, templateText, selectedText, extraContext
ShowReviewBeforeSend(initialPromptName, selectedText) {
    global _reviewActive
    global _reviewHooks
    if (IsSet(_reviewHooks) && IsObject(_reviewHooks) && _reviewHooks.Has("showReview"))
        return _reviewHooks["showReview"].Call(initialPromptName, selectedText)
    _reviewActive := true
    try {
        items := BuildReviewPromptList(GetPopupMenuConfiguration()["entries"], initialPromptName)
        labels := []
        for _, item in items
            labels.Push(item["label"])

        ; Pick initial index (always retains initialPromptName when valid)
        initialIndex := FindReviewPromptIndex(items, initialPromptName)
        if (initialIndex == 0)
            initialIndex := 1

        result := Map("cancelled", true)

        ; Use relative layout (no hard-coded y math) so row-count changes never overlap.
        reviewGui := Gui("", "Review Before Send")
        reviewGui.MarginX := 12
        reviewGui.MarginY := 12
        reviewGui.SetFont("s9", "Segoe UI")

        txtHint := reviewGui.Add("Text", "w720", "Edits not saved to settings.ini")

        reviewGui.Add("Text", "xm w720", "Template")
        ddl := reviewGui.Add("DropDownList", "xm w720 Choose" initialIndex, labels)

        reviewGui.Add("Text", "xm w720", "Template text")
        editTemplate := reviewGui.Add("Edit", "xm w720 r5 -Wrap", "")

        reviewGui.Add("Text", "xm w720", "Selected text")
        editSelected := reviewGui.Add("Edit", "xm w720 r5 -Wrap", selectedText)

        reviewGui.Add("Text", "xm w720", "Extra context")
        editExtra := reviewGui.Add("Edit", "xm w720 r5 -Wrap", "")

        btnSend := reviewGui.Add("Button", "xm w110 Default", "Send")
        btnCopy := reviewGui.Add("Button", "x+10 w110", "Copy")
        btnCancel := reviewGui.Add("Button", "x+10 w110", "Cancel")

        LoadTemplate(idx) {
            promptName := items[idx]["promptName"]
            editTemplate.Value := GetSetting(promptName, "prompt", "")
        }

        ddl.OnEvent("Change", (*) => LoadTemplate(ddl.Value))

        btnSend.OnEvent("Click", (*) => (
            result["cancelled"] := false,
            result["promptName"] := items[ddl.Value]["promptName"],
            result["templateText"] := editTemplate.Value,
            result["selectedText"] := editSelected.Value,
            result["extraContext"] := editExtra.Value,
            reviewGui.Destroy()
        ))

        btnCopy.OnEvent("Click", (*) => (
            A_Clipboard := (
                editTemplate.Value
                . editSelected.Value
                . (editExtra.Value != "" ? "`n`nExtra context:`n" editExtra.Value : "")
                . GetSetting(items[ddl.Value]["promptName"], "prompt_end", "")
            ),
            ToolTip("Copied"),
            SetTimer(() => ToolTip(), -1000)
        ))

        CancelNow(*) {
            result["cancelled"] := true
            reviewGui.Destroy()
        }

        btnCancel.OnEvent("Click", CancelNow)
        reviewGui.OnEvent("Escape", CancelNow)
        reviewGui.OnEvent("Close", CancelNow)

        ; Initial load
        LoadTemplate(initialIndex)

        UIThemeApply(reviewGui, [btnSend])
        reviewGui.Show("AutoSize Center")
        ; Block until user closes window (Send/Cancel destroys GUI)
        try {
            WinWaitClose("ahk_id " reviewGui.Hwnd)
        } catch {
            ; ignore
        }
        return result
    } finally {
        _reviewActive := false
        SchedulePendingReloadIfIdle()
    }
}

;# Show popup menu at cursor
ShowPopupMenu() {
    global _iMenu
    _iMenu.Show()
}

;# Initialize popup menu from active configuration generation
InitPopupMenu() {
    global _iMenu, _displayResponse
    newMenu := Menu()

    newMenu.add "&`` - Display response in new window", MenuNewWindowCheckHandler
    if (_displayResponse)
        newMenu.Check "&`` - Display response in new window"
    newMenu.Add  ; Add a separator line.

    configuration := GetPopupMenuConfiguration()
    AddPromptMenuEntries(newMenu, configuration["entries"])
    global _vocabMenuHandler, _vocabAskMenuHandler
    if IsSet(_vocabMenuHandler) && IsObject(_vocabMenuHandler) {
        label := "&M - Mine vocabulary"
        for _, entry in configuration["entries"] {
            if entry["type"] != "separator" && StrLower(GetDeclaredMenuAccelerator(entry["label"])["key"]) = "m" {
                label := "Mine vocabulary"
                break
            }
        }
        newMenu.Add()
        newMenu.Add(label, _vocabMenuHandler)
        if IsSet(_vocabAskMenuHandler) && IsObject(_vocabAskMenuHandler)
            newMenu.Add("Ask && Mine", _vocabAskMenuHandler)
    }
    _iMenu := newMenu
}

AddPromptMenuEntries(parentMenu, entries, dispatchFn := "") {
    for _, entry in entries {
        if (entry["type"] == "separator") {
            parentMenu.Add
        } else if (entry["type"] == "prompt") {
            parentMenu.Add(entry["label"], CreatePromptMenuCallback(entry["name"], dispatchFn))
        } else if (entry["type"] == "group") {
            submenu := Menu()
            AddPromptMenuEntries(submenu, entry["items"], dispatchFn)
            parentMenu.Add(entry["label"], submenu)
        }
    }
}

;# Toggle display mode (popup vs paste)
MenuNewWindowCheckHandler(*) {
    global _iMenu, _displayResponse
    _iMenu.ToggleCheck "&`` - Display response in new window"
    _displayResponse := !_displayResponse
    _iMenu.Show()
}

;# Initialize system tray menu
InitTrayMenu() {
    tray := A_TrayMenu
    tray.add
    tray.add "Open settings", OpenSettings
    tray.add "Reload settings", ReloadSettings
    tray.add "Chrome subtitle mining...", VocabChromeSettingsDialog
    tray.add "Cancel active request", CancelActiveRequest
    tray.add
    tray.add "Github readme", OpenGithub
    TrayAddStartWithWindows(tray)
}

;# Add "Start with Windows" option to tray menu
TrayAddStartWithWindows(tray) {
    tray.add "Start with Windows", StartWithWindowsAction
    SplitPath a_scriptFullPath, , , , &script_name
    _sww_shortcut := a_startup "/" script_name ".lnk"
    if FileExist(_sww_shortcut) {
        fileGetShortcut _sww_shortcut, &target  ;# update if script has moved
        if (target != a_scriptFullPath) {
            fileCreateShortcut a_scriptFullPath, _sww_shortcut
        }
        tray.Check("Start with Windows")
    } else {
        tray.Uncheck("Start with Windows")
    }
    StartWithWindowsAction(*) {
        if FileExist(_sww_shortcut) {
            fileDelete(_sww_shortcut)
            tray.Uncheck("Start with Windows")
            trayTip("Start With Windows", "Shortcut removed", TRAY_TIP_DURATION)
        } else {
            fileCreateShortcut(a_scriptFullPath, _sww_shortcut)
            tray.Check("Start with Windows")
            trayTip("Start With Windows", "Shortcut created", TRAY_TIP_DURATION)
        }
    }
}

;# Open GitHub readme in browser
OpenGithub(*) {
    Run "https://github.com/ecornell/ai-tools-ahk#usage"
}

;# Open settings.ini in default editor
OpenSettings(*) {
    Run A_ScriptDir . "/settings.ini"
}

;# Reload settings from file using the unified validated reload lifecycle
ReloadSettings(*) {
    RequestSettingsReload("manual")
}

;# Handle response window resize
ResponseGui_Size(thisGui, MinMax, Width, Height) {
    if MinMax = -1  ; The window has been minimized. No action needed.
        return
    ; Otherwise, the window has been resized or maximized. Resize the controls to match.
    try {
        ogcActiveXWBC := thisGui["IE"]
        xClose := ""
        ; Find the close button
        for ctrlName, ctrl in thisGui {
            if (ctrl.Type = "Button") {
                xClose := ctrl
                break
            }
        }
        if (ogcActiveXWBC)
            ogcActiveXWBC.Move(,, Width - RESPONSE_GUI_MARGIN_RIGHT, Height - RESPONSE_GUI_MARGIN_BOTTOM)
        if (xClose)
            xClose.Move(Width / 2 - RESPONSE_BUTTON_OFFSET, Height - RESPONSE_BUTTON_OFFSET,,)
    }
}

IsResponseViewerWindowActive(*) {
    global _responseViewers
    hwnd := WinActive("A")
    return hwnd && _responseViewers.Has(hwnd)
}

HandleResponseSelectAllHotkey(*) {
    global _responseViewers
    hwnd := WinActive("A")
    if (hwnd && _responseViewers.Has(hwnd))
        SelectResponseText(_responseViewers[hwnd]["browser"])
}

HandleResponseCopyHotkey(*) {
    global _responseViewers
    hwnd := WinActive("A")
    if (hwnd && _responseViewers.Has(hwnd))
        CopyResponseSelection(_responseViewers[hwnd]["browser"])
}

RegisterResponseHotkey(key, handler) {
    global _responseHotkeyRefCounts
    current := _responseHotkeyRefCounts.Get(key, 0)
    if (current == 0) {
        HotIf(IsResponseViewerWindowActive)
        try {
            HotKey(key, handler, "On")
        } finally {
            HotIf()
        }
    }
    _responseHotkeyRefCounts[key] := current + 1
}

UnregisterResponseHotkey(key) {
    global _responseHotkeyRefCounts
    current := _responseHotkeyRefCounts.Get(key, 0)
    if (current <= 0)
        return
    next := current - 1
    _responseHotkeyRefCounts[key] := next
    if (next == 0) {
        HotIf(IsResponseViewerWindowActive)
        try {
            HotKey(key, "Off")
        } finally {
            HotIf()
        }
    }
}

RegisterViewerEvent(viewer, targetObj, eventName, handler) {
    targetObj.OnEvent(eventName, handler)
    viewer["events"].Push(Map("obj", targetObj, "name", eventName, "fn", handler))
}

MaybeInjectViewerInitFailure(hooks, stageName) {
    if (IsObject(hooks) && hooks.Get("failAt", "") == stageName)
        throw Error("Simulated response viewer failure at stage: " stageName)
}

PoolResponseViewerRecord(viewer, *) {
    global _responseViewers, _responseViewerPool
    if (!IsObject(viewer) || viewer.Get("pooled", false) || viewer.Get("destroyed", false))
        return

    hwnd := viewer.Get("hwnd", 0)
    if (hwnd && _responseViewers.Has(hwnd))
        _responseViewers.Delete(hwnd)

    if (viewer.Has("hotkeys")) {
        for _, key in viewer["hotkeys"] {
            try UnregisterResponseHotkey(key)
        }
        viewer["hotkeys"] := []
    }

    for _, ev in viewer.Get("events", []) {
        try ev["obj"].OnEvent(ev["name"], ev["fn"], 0)
    }
    viewer["events"] := []

    browser := viewer.Get("browser", "")
    if (IsObject(browser)) {
        try browser.Stop()
        try browser.document.body.innerHTML := ""
    }
    guiObj := viewer.Get("gui", "")
    if (IsObject(guiObj)) {
        ; MSHTML host destruction leaks a USER object; reuse closed hosts to keep resources at the active-viewer high-water mark.
        try guiObj.Hide()
        viewer["pooled"] := true
        _responseViewerPool.Push(viewer)
    } else {
        DestroyResponseViewerRecord(viewer)
    }
}

DestroyResponseViewerRecord(viewer) {
    global _responseViewers
    if (!IsObject(viewer) || viewer.Get("destroyed", false))
        return
    viewer["destroyed"] := true

    hwnd := viewer.Get("hwnd", 0)
    if (hwnd && _responseViewers.Has(hwnd))
        _responseViewers.Delete(hwnd)

    for _, key in viewer.Get("hotkeys", []) {
        try UnregisterResponseHotkey(key)
    }
    viewer["hotkeys"] := []

    for _, ev in viewer.Get("events", []) {
        try ev["obj"].OnEvent(ev["name"], ev["fn"], 0)
    }
    viewer["events"] := []

    browser := viewer.Get("browser", "")
    if (IsObject(browser)) {
        try browser.Stop()
    }
    viewer["browser"] := ""
    viewer["browserControl"] := ""

    guiObj := viewer.Get("gui", "")
    viewer["gui"] := ""
    if (IsObject(guiObj)) {
        try guiObj.Destroy()
    }
}

CreateResponseViewer(text, hooks := "") {
    global _responseViewers, _responseViewerPool, RESPONSE_WINDOW_WIDTH, RESPONSE_WINDOW_HEIGHT, RESPONSE_BUTTON_WIDTH, RESPONSE_BUTTON_OFFSET
    viewer := _responseViewerPool.Length ? _responseViewerPool.Pop() : Map(
        "hwnd", 0,
        "gui", "",
        "browserControl", "",
        "browser", "",
        "closeButton", "",
        "events", [],
        "hotkeys", [],
        "documentInitialized", false,
        "pooled", false,
        "destroyed", false
    )
    viewer["pooled"] := false
    try {
        MyGui := viewer["gui"]
        isNewGui := !IsObject(MyGui)
        if (isNewGui) {
            MyGui := Gui(, "Response")
            viewer["gui"] := MyGui
            viewer["hwnd"] := MyGui.Hwnd
            MyGui.SetFont("s13")
            MyGui.Opt("+AlwaysOnTop +Owner +Resize")
        }
        MaybeInjectViewerInitFailure(hooks, "gui")

        browserControl := viewer["browserControl"]
        if !IsObject(browserControl) {
            browserControl := MyGui.Add("ActiveX", "xm w" RESPONSE_WINDOW_WIDTH " h" RESPONSE_WINDOW_HEIGHT " vIE", "Shell.Explorer")
            viewer["browserControl"] := browserControl
        }
        browser := viewer.Get("browser", "")
        if !IsObject(browser)
            browser := browserControl.Value
        if !IsObject(browser)
            throw Error("Response browser control could not be initialized")
        viewer["browser"] := browser
        MaybeInjectViewerInitFailure(hooks, "activex")

        options := {css:GetResponseCSS(), font_name:"Segoe UI", font_size:RESPONSE_FONT_SIZE, font_weight:400, line_height:"1.6"}
        html := make_html(text, options, false)

        MaybeInjectViewerInitFailure(hooks, "prepare_document")
        if (viewer["documentInitialized"]) {
            ; Reuse the loaded document and keep its existing stylesheet. A
            ; repeated Navigate is asynchronous and can erase newly written text.
            bodyStart := InStr(html, "<body>")
            bodyEnd := InStr(html, "</body>", false, bodyStart + StrLen("<body>"))
            if (!bodyStart || !bodyEnd)
                throw Error("Response HTML is missing its body")
            bodyHtml := SubStr(html, bodyStart + StrLen("<body>"), bodyEnd - bodyStart - StrLen("<body>"))
            browser.document.body.innerHTML := bodyHtml
        } else {
            browser.Navigate("about:blank")
            navigationDeadline := A_TickCount + 5000
            while (browser.Busy || browser.ReadyState != 4) {
                if (A_TickCount >= navigationDeadline)
                    throw Error("Response viewer document did not finish loading")
                Sleep 10
            }
            browser.document.write(html)
            try browser.document.close()
            viewer["documentInitialized"] := true
        }
        MaybeInjectViewerInitFailure(hooks, "write")

        closeButton := viewer["closeButton"]
        if !IsObject(closeButton) {
            closeButton := MyGui.Add("Button", "Default w" RESPONSE_BUTTON_WIDTH, "Close")
            viewer["closeButton"] := closeButton
        }
        closeHandler := PoolResponseViewerRecord.Bind(viewer)
        RegisterViewerEvent(viewer, closeButton, "Click", closeHandler)
        RegisterViewerEvent(viewer, MyGui, "Close", closeHandler)
        RegisterViewerEvent(viewer, MyGui, "Escape", closeHandler)
        RegisterViewerEvent(viewer, MyGui, "Size", ResponseGui_Size)

        MaybeInjectViewerInitFailure(hooks, "before_hotkeys")
        RegisterResponseHotkey("^a", HandleResponseSelectAllHotkey)
        viewer["hotkeys"].Push("^a")
        MaybeInjectViewerInitFailure(hooks, "hotkey_a")

        RegisterResponseHotkey("^c", HandleResponseCopyHotkey)
        viewer["hotkeys"].Push("^c")
        MaybeInjectViewerInitFailure(hooks, "hotkey_c")

        _responseViewers[viewer["hwnd"]] := viewer

        UIThemeApply(MyGui)
        MyGui.Show("AutoSize Center")
        MaybeInjectViewerInitFailure(hooks, "show")
        browserControl.Focus()
        MyGui.GetPos(&x, &y, &w, &h)
        closeButton.Move(w / 2 - RESPONSE_BUTTON_OFFSET,,,)
        return MyGui
    } catch as e {
        PoolResponseViewerRecord(viewer)
        throw e
    }
}

ShowResponseWindow(text, targetHwnd := unset, explicitPopup := false, hooks := "") {
    global _activeWin, _outputRoutingHooks
    if !IsSet(targetHwnd)
        targetHwnd := _activeWin
    activeHooks := IsObject(hooks) ? hooks : _outputRoutingHooks
    errorOptions := IsSet(MSGBOX_ERROR) ? MSGBOX_ERROR : 16

    try {
        if (IsObject(activeHooks) && activeHooks.Has("createViewer"))
            return activeHooks["createViewer"].Call(text)
        return CreateResponseViewer(text, activeHooks)
    } catch as e {
        LogDebug "Warning: Unable to display response window: " e.Message
        if explicitPopup {
            if CopyResponseToClipboard(text, activeHooks) {
                NotifyOutputRouting("Error: Unable to display response window. The full response has been copied to the clipboard.", , errorOptions, activeHooks)
            } else {
                LogDebug "Error: Failed to copy response to clipboard after explicit popup failure."
                NotifyOutputRouting("Error: Unable to display response window, and copying the response to the clipboard failed.", , errorOptions, activeHooks)
            }
            return false
        }

        NotifyOutputRouting("Error: Unable to display response window. Falling back to paste.", , errorOptions, activeHooks)
        return PasteResponseToTarget(text, targetHwnd, activeHooks)
    }
}

SelectResponseText(browser) {
    try browser.document.body.createTextRange().select()
}

CopyResponseSelection(browser) {
    try {
        selectedText := browser.document.selection.createRange().text
        if (selectedText != "")
            A_Clipboard := selectedText
    }
}

ReleaseResponseHotkeys(hwnd) {
    global _responseViewers
    if (hwnd && _responseViewers.Has(hwnd)) {
        viewer := _responseViewers[hwnd]
        for _, key in viewer["hotkeys"] {
            try UnregisterResponseHotkey(key)
        }
        viewer["hotkeys"] := []
    }
}

CloseResponseWindow(gui) {
    global _responseViewers, _responseViewerPool
    if !IsObject(gui)
        return
    hwnd := 0
    try hwnd := gui.Hwnd
    if (hwnd && _responseViewers.Has(hwnd)) {
        PoolResponseViewerRecord(_responseViewers[hwnd])
        return
    }
    for _, viewer in _responseViewerPool {
        if (viewer.Get("hwnd", 0) == hwnd)
            return
    }
    try gui.Destroy()
}

CloseAllResponseWindows() {
    global _responseViewers, _responseViewerPool
    pending := []
    for _, viewer in _responseViewers
        pending.Push(viewer)
    for _, viewer in _responseViewerPool
        pending.Push(viewer)
    _responseViewers := Map()
    _responseViewerPool := []
    for _, viewer in pending
        DestroyResponseViewerRecord(viewer)
}

GetActiveResponseViewerCount() {
    global _responseViewers
    return _responseViewers.Count
}

GetPooledResponseViewerCount() {
    global _responseViewerPool
    return _responseViewerPool.Length
}

GetResponseHotkeyRefCount(key) {
    global _responseHotkeyRefCounts
    return _responseHotkeyRefCounts.Get(key, 0)
}

InvalidateResponseCSSCache() {
    global _responseCssCache
    _responseCssCache := unset
}

GetResponseCSS() {
    global _responseCssCache
    if !IsSet(_responseCssCache) {
        try {
            _responseCssCache := FileRead(A_ScriptDir "\res\style.css")
        } catch {
            _responseCssCache := ""
        }
    }
    return _responseCssCache
}
