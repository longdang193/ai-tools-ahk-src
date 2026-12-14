; UI.ahk - User interface (menus, GUI, tray)
; Part of ai-tools-ahk - https://github.com/ecornell/ai-tools-ahk

;# Globals (shared with main script)
global _iMenu := ""
global _displayResponse := false

;# Parse popup_menu into validated prompt, group, and separator records.
ReadPopupMenuConfiguration() {
    global SETTINGS_FILE
    entries := []
    diagnostics := []

    try {
        menuItems := IniRead(SETTINGS_FILE, "popup_menu")
    } catch {
        return Map("entries", entries, "diagnostics", diagnostics)
    }

    loop parse menuItems, "`n" {
        reference := Trim(A_LoopField, " `t`r")
        if (reference == "" || SubStr(reference, 1, 1) == "#")
            continue
        if (reference == "-") {
            entries.Push(Map("type", "separator"))
            continue
        }

        if (SubStr(reference, 1, 6) == "group_") {
            groupEntry := ReadPromptGroup(reference, diagnostics)
            if IsObject(groupEntry)
                entries.Push(groupEntry)
            continue
        }

        promptEntry := ReadPromptMenuEntry(reference, diagnostics)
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

    for _, diagnostic in diagnostics
        LogDebug("Warning: " diagnostic)

    return Map("entries", entries, "diagnostics", diagnostics)
}

ReadPromptGroup(groupName, diagnostics) {
    global SETTINGS_FILE
    if !(groupName ~= "^group_[A-Za-z0-9_]+$") {
        diagnostics.Push("Malformed group reference: " groupName)
        return ""
    }

    missing := Chr(1) "missing" Chr(1)
    label := IniRead(SETTINGS_FILE, groupName, "menu_text", missing)
    promptList := IniRead(SETTINGS_FILE, groupName, "items", missing)
    if (label == missing || Trim(label) == "" || promptList == missing || Trim(promptList) == "") {
        diagnostics.Push("Malformed prompt group " groupName ": menu_text and items are required")
        return ""
    }

    children := []
    seenPrompts := Map()
    for _, rawPromptName in StrSplit(promptList, ",") {
        promptName := Trim(rawPromptName, " `t`r")
        if (promptName == "" || seenPrompts.Has(promptName)) {
            diagnostics.Push("Malformed prompt reference in " groupName ": " promptName)
            return ""
        }
        seenPrompts[promptName] := true
        child := ReadPromptMenuEntry(promptName, diagnostics, groupName)
        if !IsObject(child)
            return ""
        children.Push(child)
    }

    if (children.Length == 0) {
        diagnostics.Push("Malformed prompt group " groupName ": no prompt references")
        return ""
    }
    return Map("type", "group", "name", groupName, "label", label, "items", children)
}

ReadPromptMenuEntry(promptName, diagnostics, parentName := "popup_menu") {
    global SETTINGS_FILE
    if !(promptName ~= "^prompt_[A-Za-z0-9_]+$") {
        diagnostics.Push("Malformed prompt reference in " parentName ": " promptName)
        return ""
    }
    missing := Chr(1) "missing" Chr(1)
    prompt := IniRead(SETTINGS_FILE, promptName, "prompt", missing)
    if (prompt == missing || Trim(prompt) == "") {
        diagnostics.Push("Missing or malformed prompt reference in " parentName ": " promptName)
        return ""
    }
    label := IniRead(SETTINGS_FILE, promptName, "menu_text", promptName)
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

ValidatePopupMenuLevel(entries, diagnostics, levelName := "popup_menu") {
    declared := Map()
    conflicts := Map()
    for _, entry in entries {
        if (entry["type"] == "separator")
            continue
        accelerator := GetDeclaredMenuAccelerator(entry["label"])
        entry["declaredAccelerator"] := accelerator["key"]
        if (accelerator["count"] > 1 || (accelerator["count"] == 1 && accelerator["key"] == "")) {
            conflicts[entry["name"]] := true
            diagnostics.Push("Malformed accelerator in " entry["name"] " at " levelName)
        } else if (accelerator["count"] == 1) {
            key := accelerator["key"]
            if !declared.Has(key)
                declared[key] := []
            declared[key].Push(entry["name"])
        }
    }

    for key, names in declared {
        if (names.Length < 2)
            continue
        for _, name in names
            conflicts[name] := true
        diagnostics.Push("Conflicting accelerator &" key " at " levelName ": " JoinArray(names, ", "))
    }

    used := Map()
    for key, names in declared {
        if (names.Length == 1)
            used[key] := true
    }
    filtered := []
    autoIndex := 1
    for _, entry in entries {
        if (entry["type"] == "separator") {
            filtered.Push(entry)
            continue
        }
        if conflicts.Has(entry["name"])
            continue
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
    for _, item in BuildReviewPromptItems(ReadPopupMenuConfiguration()["entries"])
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
    global _pendingSelection, _pendingSelectionReady
    if (_pendingSelectionReady) {
        input := _pendingSelection
        _pendingSelection := ""
        _pendingSelectionReady := false
        PromptHandler(promptName, false, input)
    } else {
        PromptHandler(promptName)
    }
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
    items := BuildReviewPromptItems(ReadPopupMenuConfiguration()["entries"])
    labels := []
    for _, item in items
        labels.Push(item["label"])

    ; Fallback: ensure at least initial prompt exists
    if (items.Length == 0) {
        items.Push(Map("promptName", initialPromptName, "label", initialPromptName))
        labels.Push(initialPromptName)
    }

    ; Pick initial index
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

    reviewGui.Show("AutoSize Center")
    ; Block until user closes window (Send/Cancel destroys GUI)
    try {
        WinWaitClose("ahk_id " reviewGui.Hwnd)
    } catch {
        ; ignore
    }
    return result
}

;# Show popup menu at cursor
ShowPopupMenu() {
    global _iMenu
    _iMenu.Show()
}

;# Initialize popup menu from settings
InitPopupMenu() {
    global _iMenu, _displayResponse, SETTINGS_FILE
    _iMenu := Menu()

    _iMenu.add "&`` - Display response in new window", MenuNewWindowCheckHandler
    _iMenu.Add  ; Add a separator line.

    configuration := ReadPopupMenuConfiguration()
    AddPromptMenuEntries(_iMenu, configuration["entries"])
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

;# Reload settings from file
ReloadSettings(*) {
    TrayTip("Reload Settings", "Reloading settings...", TRAY_TIP_DURATION)
    ReloadSettingsCache()
    InitPopupMenu()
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

CreateResponseViewer(text) {
    MyGui := ""
    hotkeysBound := false
    try {
        MyGui := Gui(, "Response")
        MyGui.SetFont("s13")
        MyGui.Opt("+AlwaysOnTop +Owner +Resize")

        browserControl := MyGui.Add("ActiveX", "xm w" RESPONSE_WINDOW_WIDTH " h" RESPONSE_WINDOW_HEIGHT " vIE", "Shell.Explorer")
        browser := browserControl.Value
        if !IsObject(browser)
            throw Error("Response browser control could not be initialized")
        browser.Navigate("about:blank")
        options := {css:GetResponseCSS(), font_name:"Segoe UI", font_size:16, font_weight:400, line_height:"1.6"}
        html := make_html(text, options, false)
        browser.document.write(html)

        closeButton := MyGui.Add("Button", "Default w" RESPONSE_BUTTON_WIDTH, "Close")
        closeButton.OnEvent("Click", (*) => CloseResponseWindow(MyGui))
        MyGui.OnEvent("Close", (*) => CloseResponseWindow(MyGui))
        MyGui.OnEvent("Escape", (*) => CloseResponseWindow(MyGui))
        HotIfWinActive("ahk_id " MyGui.Hwnd)
        HotKey("^a", (*) => SelectResponseText(browser))
        HotKey("^c", (*) => CopyResponseSelection(browser))
        HotIfWinActive()
        hotkeysBound := true
        MyGui.Show("AutoSize Center")
        browserControl.Focus()
        MyGui.GetPos(&x, &y, &w, &h)
        closeButton.Move(w / 2 - RESPONSE_BUTTON_OFFSET,,,)
        MyGui.OnEvent("Size", ResponseGui_Size)
        return MyGui
    } catch as e {
        HotIfWinActive()
        if (hotkeysBound && IsObject(MyGui))
            try ReleaseResponseHotkeys(MyGui.Hwnd)
        if IsObject(MyGui)
            try MyGui.Destroy()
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
        return CreateResponseViewer(text)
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
    HotIfWinActive("ahk_id " hwnd)
    HotKey("^a", "Off")
    HotKey("^c", "Off")
    HotIfWinActive()
}

CloseResponseWindow(gui) {
    ReleaseResponseHotkeys(gui.Hwnd)
    gui.Destroy()
}

GetResponseCSS() {
    static css := unset
    if !IsSet(css) {
        try {
            css := FileRead(A_ScriptDir "\res\style.css")
        } catch {
            css := ""
        }
    }
    return css
}
