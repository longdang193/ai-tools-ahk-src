; Selection.ahk - Text selection and clipboard management
; Part of ai-tools-ahk - https://github.com/ecornell/ai-tools-ahk

;# Globals (shared with main script)
global _activeWin := 0
global _pendingSelection := ""
global _pendingSelectionReady := false
global _lastInputAcquisitionMs := 0
global _lastInputAcquisitionStart := 0
global _activeTargetContext := ""

;# Intelligent text selection with process/class/title mapping
SelectText() {
    global _activeWin, _lastInputAcquisitionMs, _lastInputAcquisitionStart, _activeTargetContext
    selectionStart := A_TickCount
    _lastInputAcquisitionStart := selectionStart
    _activeWin := WinGetID("A")
    processSelection := Map()
    classSelection := Map()

    ; Read from INI sections: selection_process, selection_class, selection_title
    iniProc := LoadSelectionMapping("selection_process")
    for k, v in iniProc {
        processSelection[StrLower(k)] := v
    }
    iniClass := LoadSelectionMapping("selection_class")
    for k, v in iniClass {
        classSelection[k] := v
    }
    iniTitle := LoadSelectionMapping("selection_title")
    titleSelection := Map()
    for k, v in iniTitle {
        ; store search key lowercased for case-insensitive substring match
        titleSelection[StrLower(k)] := v
    }

    activeProcess := WinGetProcessName("A")
    activeProcessLower := (activeProcess ? StrLower(activeProcess) : "")
    strategy := GetSelectionStrategy(activeProcess)
    activeClass := WinGetClass("A")
    activeTitle := WinGetTitle("A")

    selected := strategy["preserveSelection"]
    matchedBy := selected ? "process" : "none"    ; one of: process, class, title, fallback, none
    matchedKey := selected ? activeProcessLower : ""
    matchedCmd := selected ? "preserve-selection" : ""

    ; Try process-specific selection first (case-insensitive)
    if (activeProcessLower != "" && processSelection.Has(activeProcessLower)) {
        matchedBy := "process"
        matchedKey := activeProcessLower
        matchedCmd := processSelection[activeProcessLower]
        Send matchedCmd
        selected := true
    }

    ; Then try window-class based selection
    if (!selected) {
        for className, command in classSelection {
            if (WinActive("ahk_class " . className)) {
                matchedBy := "class"
                matchedKey := className
                matchedCmd := command
                Send command
                selected := true
                break
            }
        }
    }

    ; Next try title-based selection (case-insensitive substring match)
    if (!selected && !MapIsEmpty(titleSelection)) {
        activeTitleLower := (activeTitle ? StrLower(activeTitle) : "")
        if (activeTitleLower != "") {
            for searchKey, command in titleSelection {
                if (InStr(activeTitleLower, StrLower(searchKey))) {
                    matchedBy := "title"
                    matchedKey := searchKey
                    matchedCmd := command
                    Send command
                    selected := true
                    break
                }
            }
        }
    }

    ; Minimal fallback: attempt a quick line selection, otherwise we'll fall back to Ctrl+A later
    if (!selected) {
        ; Try selecting to end then back to start of line (may work in many editors)
        matchedBy := "fallback"
        matchedKey := "quick-line"
        matchedCmd := "{End}+{Home}"
        Send "{End}"
        Sleep 30
        Send "+{Home}"
        Sleep 30
    }

    Sleep SLEEP_AFTER_SELECTION
    text := CaptureSelectedText(CLIPBOARD_WAIT_SHORT, strategy["copyCommand"], strategy["allowBrokeredOwner"])

    if (StrLen(text) < MIN_TEXT_LENGTH && strategy["allowSelectAllFallback"]) {
        Send "^a"
        text := CaptureSelectedText(CLIPBOARD_WAIT_SHORT, strategy["copyCommand"], strategy["allowBrokeredOwner"])
    }

    ; Log the selection decision (which mapping was used and contextual info)
    try {
        LogDebug(Format("Selection decision -> process: {}, class: {}, title: {}, matchedBy: {}, matchedKey: {}, matchedCmd: {}, textLen: {}", activeProcess, activeClass, activeTitle, matchedBy, matchedKey, matchedCmd, StrLen(text)))
    } catch {
        ; ignore logging errors
    }

    _lastInputAcquisitionMs := A_TickCount - selectionStart
    _activeTargetContext := CaptureTargetContext(_activeWin)
    return text
}

;# Get selected text from clipboard with validation
GetTextFromClip() {
    text := CaptureExistingSelection()
    return ValidateSelectedText(text)
}

; Capture selection from a known foreground target before UI changes active window.
CaptureExistingSelection(targetHwnd := 0) {
    global _activeWin, _lastInputAcquisitionMs, _lastInputAcquisitionStart, _activeTargetContext
    global CLIPBOARD_WAIT_LONG
    if !targetHwnd {
        try targetHwnd := WinGetID("A")
        catch
            return ""
    }
    _activeWin := targetHwnd
    captureStart := A_TickCount
    _lastInputAcquisitionStart := captureStart
    try processName := WinGetProcessName("ahk_id " targetHwnd)
    catch
        return ""
    strategy := GetSelectionStrategy(processName)
    text := CaptureSelectedText(CLIPBOARD_WAIT_LONG, strategy["copyCommand"], strategy["allowBrokeredOwner"])
    _lastInputAcquisitionMs := A_TickCount - captureStart
    _activeTargetContext := CaptureTargetContext(targetHwnd)

    return text
}

; Return the copy and selection behavior for the active application.
GetSelectionStrategy(processName) {
    if (StrLower(String(processName)) == "windowsterminal.exe")
        return Map("preserveSelection", true, "copyCommand", "^+c", "allowSelectAllFallback", false, "allowBrokeredOwner", true)
    return Map("preserveSelection", false, "copyCommand", "^c", "allowSelectAllFallback", true, "allowBrokeredOwner", false)
}

;# Capture selected text without taking ownership of or restoring the clipboard
CaptureSelectedText(waitSeconds := CLIPBOARD_WAIT_SHORT, copyCommand := "^c", allowBrokeredOwner := false) {
    global _activeWin
    global SLEEP_AFTER_CLIPBOARD
    initialSequence := DllCall("GetClipboardSequenceNumber", "UInt")
    captureStart := A_TickCount
    Send copyCommand
    loop {
        if (DllCall("GetClipboardSequenceNumber", "UInt") != initialSequence)
            return ClipboardUpdateFromTarget(_activeWin, allowBrokeredOwner) ? A_Clipboard : ""
        if (A_TickCount - captureStart >= waitSeconds * 1000)
            return ""
        Sleep SLEEP_AFTER_CLIPBOARD
    }
}

; A sequence change alone cannot identify its writer. Require the captured target
; to remain foreground; accept a brokered owner only for Windows Terminal's copy action.
ClipboardUpdateFromTarget(targetHwnd, allowBrokeredOwner := false) {
    if !targetHwnd
        return false
    try {
        if (WinGetID("A") != targetHwnd)
            return false
    } catch {
        return false
    }
    ownerHwnd := DllCall("GetClipboardOwner", "Ptr")
    targetPid := 0
    try targetPid := WinGetPID("ahk_id " targetHwnd)
    catch
        return false
    if !ownerHwnd
        return IsClipboardOwnerAllowed(0, targetPid, allowBrokeredOwner)
    ownerPid := 0
    DllCall("GetWindowThreadProcessId", "Ptr", ownerHwnd, "UInt*", &ownerPid, "UInt")
    return IsClipboardOwnerAllowed(ownerPid, targetPid, allowBrokeredOwner)
}

IsClipboardOwnerAllowed(ownerPid, targetPid, allowBrokeredOwner := false) {
    return targetPid && (allowBrokeredOwner || (ownerPid && ownerPid == targetPid))
}

RestoreClipboardIfOwned(snapshot, ownedSequence) {
    if (DllCall("GetClipboardSequenceNumber", "UInt") != ownedSequence)
        return false
    try {
        A_Clipboard := snapshot
        return true
    } catch {
        return false
    }
}

; Capture identities that can be compared before delayed output. Selection identity
; itself is not exposed reliably across arbitrary Windows controls.
CaptureTargetContext(hwnd := 0) {
    if !hwnd {
        try hwnd := WinGetID("A")
        catch
            hwnd := 0
    }
    if !hwnd
        return ""

    target := Map("hwnd", hwnd, "pid", 0, "class", "", "controlHwnd", 0)
    try target["pid"] := WinGetPID("ahk_id " hwnd)
    try target["class"] := WinGetClass("ahk_id " hwnd)
    try {
        control := ControlGetFocus("ahk_id " hwnd)
        if (control != "")
            target["controlHwnd"] := ControlGetHwnd(control, "ahk_id " hwnd)
    }
    return target
}

ValidateSelectedText(text) {
    if StrLen(text) < MIN_TEXT_LENGTH {
        throw Error("No text selected")
    } else if StrLen(text) > MAX_TEXT_LENGTH {
        throw Error("Text is too long (max " MAX_TEXT_LENGTH " characters)")
    }

    return text
}
