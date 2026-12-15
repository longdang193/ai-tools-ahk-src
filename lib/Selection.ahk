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
    capture := CaptureSelectedText(_activeWin, CLIPBOARD_WAIT_SHORT, strategy["copyCommand"], strategy["allowUnverifiedClipboardOwner"])
    text := capture["text"]

    if ShouldUseSelectAllFallback(strategy, capture) {
        Send "^a"
        capture := CaptureSelectedText(_activeWin, CLIPBOARD_WAIT_SHORT, strategy["copyCommand"], strategy["allowUnverifiedClipboardOwner"])
        text := capture["text"]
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
    capture := CaptureExistingSelection()
    return ValidateSelectedText(capture["text"])
}

; Capture selection from a known foreground target before UI changes active window.
CaptureExistingSelection(targetHwnd := 0, waitSeconds := CLIPBOARD_WAIT_SHORT) {
    global _activeWin, _lastInputAcquisitionMs, _lastInputAcquisitionStart, _activeTargetContext
    if !targetHwnd {
        try targetHwnd := WinGetID("A")
        catch
            targetHwnd := 0
    }
    captureStart := A_TickCount
    _lastInputAcquisitionStart := captureStart
    targetContext := CaptureTargetContext(targetHwnd)
    _activeTargetContext := targetContext
    if !targetHwnd {
        _lastInputAcquisitionMs := A_TickCount - captureStart
        return BuildSelectionCaptureResult(false, "", "missing_target", targetContext, captureStart)
    }

    _activeWin := targetHwnd
    if !IsCaptureTargetActive(targetHwnd) {
        _lastInputAcquisitionMs := A_TickCount - captureStart
        return BuildSelectionCaptureResult(false, "", "target_changed", targetContext, captureStart)
    }

    try processName := WinGetProcessName("ahk_id " targetHwnd)
    catch {
        _lastInputAcquisitionMs := A_TickCount - captureStart
        return BuildSelectionCaptureResult(false, "", "missing_target", targetContext, captureStart)
    }
    strategy := GetSelectionStrategy(processName)
    capture := CaptureSelectedText(targetHwnd, waitSeconds, strategy["copyCommand"], strategy["allowUnverifiedClipboardOwner"])
    _lastInputAcquisitionMs := A_TickCount - captureStart
    capture["targetContext"] := targetContext
    capture["startedAt"] := captureStart
    capture["elapsedMs"] := _lastInputAcquisitionMs
    _activeTargetContext := targetContext

    return capture
}

; Return the copy and selection behavior for the active application.
GetSelectionStrategy(processName) {
    allowSelectAll := GetSetting("settings", "allow_select_all_fallback", false)
    allowSelectAll := (allowSelectAll == true || StrLower(String(allowSelectAll)) == "true" || allowSelectAll == 1)
    if (StrLower(String(processName)) == "windowsterminal.exe")
        return Map("preserveSelection", true, "captureBeforeMenu", true, "copyCommand", "^+c", "allowSelectAllFallback", false, "allowUnverifiedClipboardOwner", true)
    return Map("preserveSelection", false, "captureBeforeMenu", false, "copyCommand", "^c", "allowSelectAllFallback", allowSelectAll, "allowUnverifiedClipboardOwner", false)
}

ShouldUseSelectAllFallback(strategy, capture) {
    global MIN_TEXT_LENGTH
    if !strategy["allowSelectAllFallback"]
        return false
    if !capture["ok"]
        return capture["reason"] == "no_clipboard_update"
    return StrLen(capture["text"]) < MIN_TEXT_LENGTH
}

; Capture one copy from a verified foreground target and read only a stable,
; fresh clipboard value. Hooks keep sequence and target races deterministic in tests.
CaptureSelectedText(targetHwnd, waitSeconds := CLIPBOARD_WAIT_SHORT, copyCommand := "^c", allowUnverifiedClipboardOwner := false, hooks := "") {
    global SLEEP_AFTER_CLIPBOARD
    captureStart := A_TickCount
    if !IsCaptureTargetActive(targetHwnd, hooks)
        return BuildSelectionCaptureResult(false, "", "target_changed", CaptureTargetContext(targetHwnd), captureStart)

    initialSequence := GetCaptureClipboardSequence(hooks)
    try SendCaptureCopy(copyCommand, hooks)
    catch
        return BuildSelectionCaptureResult(false, "", "copy_failed", CaptureTargetContext(targetHwnd), captureStart)

    loop {
        if !IsCaptureTargetActive(targetHwnd, hooks)
            return BuildSelectionCaptureResult(false, "", "target_changed", CaptureTargetContext(targetHwnd), captureStart)

        currentSequence := GetCaptureClipboardSequence(hooks)
        if (currentSequence != initialSequence) {
            if !IsCaptureTargetActive(targetHwnd, hooks)
                return BuildSelectionCaptureResult(false, "", "target_changed", CaptureTargetContext(targetHwnd), captureStart)
            if !IsCaptureClipboardOwnerAllowed(targetHwnd, allowUnverifiedClipboardOwner, hooks)
                return BuildSelectionCaptureResult(false, "", "clipboard_owner_mismatch", CaptureTargetContext(targetHwnd), captureStart)

            fresh := ReadStableClipboardText(initialSequence, hooks)
            if !fresh["ok"]
                return BuildSelectionCaptureResult(false, "", fresh["reason"], CaptureTargetContext(targetHwnd), captureStart)
            if !IsCaptureTargetActive(targetHwnd, hooks)
                return BuildSelectionCaptureResult(false, "", "target_changed", CaptureTargetContext(targetHwnd), captureStart)
            return BuildSelectionCaptureResult(true, fresh["text"], "", CaptureTargetContext(targetHwnd), captureStart)
        }

        if (A_TickCount - captureStart >= waitSeconds * 1000)
            return BuildSelectionCaptureResult(false, "", "no_clipboard_update", CaptureTargetContext(targetHwnd), captureStart)
        Sleep SLEEP_AFTER_CLIPBOARD
    }
}

ReadStableClipboardText(initialSequence, hooks := "") {
    loop 3 {
        beforeRead := GetCaptureClipboardSequence(hooks)
        if (beforeRead == initialSequence)
            continue
        try text := ReadCaptureClipboard(hooks)
        catch
            return Map("ok", false, "text", "", "reason", "clipboard_read_failed")
        afterRead := GetCaptureClipboardSequence(hooks)
        if (beforeRead == afterRead && afterRead != initialSequence)
            return Map("ok", true, "text", text, "reason", "")
    }
    return Map("ok", false, "text", "", "reason", "clipboard_unstable")
}

; A sequence change alone cannot identify its writer. Require the captured target
; to remain foreground; accept an unverified owner only for Windows Terminal.
ClipboardUpdateFromTarget(targetHwnd, allowUnverifiedClipboardOwner := false) {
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
        return IsClipboardOwnerAllowed(0, targetPid, allowUnverifiedClipboardOwner)
    ownerPid := 0
    DllCall("GetWindowThreadProcessId", "Ptr", ownerHwnd, "UInt*", &ownerPid, "UInt")
    return IsClipboardOwnerAllowed(ownerPid, targetPid, allowUnverifiedClipboardOwner)
}

IsClipboardOwnerAllowed(ownerPid, targetPid, allowUnverifiedClipboardOwner := false) {
    return targetPid && (allowUnverifiedClipboardOwner || (ownerPid && ownerPid == targetPid))
}

IsCaptureTargetActive(targetHwnd, hooks := "") {
    if IsObject(hooks) && hooks.Has("isTargetActive")
        return !!hooks["isTargetActive"].Call(targetHwnd)
    if !targetHwnd
        return false
    try return WinExist("ahk_id " targetHwnd) && WinGetID("A") == targetHwnd
    catch
        return false
}

GetCaptureClipboardSequence(hooks := "") {
    if IsObject(hooks) && hooks.Has("getSequence")
        return hooks["getSequence"].Call()
    return DllCall("GetClipboardSequenceNumber", "UInt")
}

SendCaptureCopy(copyCommand, hooks := "") {
    if IsObject(hooks) && hooks.Has("sendCopy")
        return hooks["sendCopy"].Call(copyCommand)
    Send copyCommand
}

ReadCaptureClipboard(hooks := "") {
    if IsObject(hooks) && hooks.Has("readClipboard")
        return hooks["readClipboard"].Call()
    return A_Clipboard
}

IsCaptureClipboardOwnerAllowed(targetHwnd, allowUnverifiedClipboardOwner, hooks := "") {
    if IsObject(hooks) && hooks.Has("ownerAllowed")
        return !!hooks["ownerAllowed"].Call(targetHwnd, allowUnverifiedClipboardOwner)
    return ClipboardUpdateFromTarget(targetHwnd, allowUnverifiedClipboardOwner)
}

BuildSelectionCaptureResult(ok, text, reason, targetContext, startedAt) {
    return Map(
        "ok", !!ok,
        "text", text,
        "targetContext", targetContext,
        "startedAt", startedAt,
        "elapsedMs", A_TickCount - startedAt,
        "reason", reason
    )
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
