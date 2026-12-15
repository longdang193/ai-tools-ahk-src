; Selection.ahk - Text selection and clipboard management
; Part of ai-tools-ahk - https://github.com/ecornell/ai-tools-ahk

;# Globals (shared with main script)
global _activeWin := 0
global _pendingSelection := ""
global _pendingSelectionReady := false
global _pendingTargetHwnd := 0
global _pendingTargetContext := ""
global _pendingCaptureHooks := ""
global _pendingInvocationActive := false
global _captureExistingSelectionHook := ""
global _lastInputAcquisitionMs := 0
global _lastInputAcquisitionStart := 0
global _activeTargetContext := ""

;# Intelligent text selection with process/class/title mapping
SelectText(hooks := "") {
    global _activeWin, _lastInputAcquisitionMs, _lastInputAcquisitionStart, _activeTargetContext, _debug
    selectionStart := GetCaptureTickCount(hooks)
    _lastInputAcquisitionStart := selectionStart
    _activeWin := (IsObject(hooks) && hooks.Has("getActiveWindow")) ? hooks["getActiveWindow"].Call() : WinGetID("A")
    targetContext := (IsObject(hooks) && hooks.Has("captureTargetContext")) ? hooks["captureTargetContext"].Call(_activeWin) : CaptureTargetContext(_activeWin)
    _activeTargetContext := targetContext

    ; Reuse normalized active selection mappings (process and title keys are pre-lowercased in Config)
    processSelection := LoadSelectionMapping("selection_process")
    activeProcess := GetSelectionProcessName(_activeWin, hooks)
    activeProcessLower := (activeProcess ? StrLower(activeProcess) : "")
    strategy := GetSelectionStrategy(activeProcess)

    selected := strategy["preserveSelection"]
    matchedBy := selected ? "process" : "none"    ; one of: process, class, title, fallback, none
    matchedKey := selected ? activeProcessLower : ""
    matchedCmd := selected ? "preserve-selection" : ""

    ; Try process-specific selection first (case-insensitive)
    if (activeProcessLower != "" && processSelection.Has(activeProcessLower)) {
        matchedBy := "process"
        matchedKey := activeProcessLower
        matchedCmd := processSelection[activeProcessLower]
        SendSelectionKeys(matchedCmd, hooks)
        selected := true
    }

    ; Then try window-class based selection
    if (!selected) {
        classSelection := LoadSelectionMapping("selection_class")
        for className, command in classSelection {
            if (IsSelectionClassActive(className, hooks)) {
                matchedBy := "class"
                matchedKey := className
                matchedCmd := command
                SendSelectionKeys(command, hooks)
                selected := true
                break
            }
        }
    }

    ; Next try title-based selection (case-insensitive substring match)
    activeTitle := ""
    hasActiveTitle := false
    if (!selected) {
        titleSelection := LoadSelectionMapping("selection_title")
        if (!MapIsEmpty(titleSelection)) {
            activeTitle := GetSelectionWindowTitle(_activeWin, hooks)
            hasActiveTitle := true
            activeTitleLower := (activeTitle ? StrLower(activeTitle) : "")
            if (activeTitleLower != "") {
                for searchKey, command in titleSelection {
                    if (InStr(activeTitleLower, searchKey)) {
                        matchedBy := "title"
                        matchedKey := searchKey
                        matchedCmd := command
                        SendSelectionKeys(command, hooks)
                        selected := true
                        break
                    }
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
        SendSelectionKeys("{End}", hooks)
        SleepCapturePoll(30, hooks)
        SendSelectionKeys("+{Home}", hooks)
        SleepCapturePoll(30, hooks)
    }

    debugEnabled := ParseBooleanValue(_debug, false)

    SleepCapturePoll(SLEEP_AFTER_SELECTION, hooks)
    capture := CaptureSelectedText(_activeWin, CLIPBOARD_WAIT_SHORT, strategy["copyCommand"], hooks, targetContext)
    capture := CaptureWithSelectAllFallback(_activeWin, CLIPBOARD_WAIT_SHORT, strategy["copyCommand"], strategy, capture, hooks, targetContext)
    text := capture.Get("text", "")

    ; Log the selection decision (which mapping was used and contextual info)
    if (debugEnabled) {
        try {
            activeClass := IsObject(targetContext) ? targetContext.Get("class", "") : ""
            LogDebug(Format("Selection decision -> process: {}, class: {}, matchedBy: {}, matchedKey: {}, matchedCmd: {}, capture: {}, textLen: {}", activeProcess, activeClass, matchedBy, matchedKey, matchedCmd, capture.Get("reason", "ok"), StrLen(text)))
        } catch {
            ; ignore logging errors
        }
    }

    _lastInputAcquisitionMs := GetCaptureTickCount(hooks) - selectionStart
    capture["targetContext"] := targetContext
    capture["startedAt"] := selectionStart
    capture["elapsedMs"] := _lastInputAcquisitionMs
    return capture
}

GetSelectionProcessName(targetHwnd, hooks := "") {
    if (IsObject(hooks) && hooks.Has("getProcessName"))
        return hooks["getProcessName"].Call(targetHwnd)
    return targetHwnd ? WinGetProcessName("ahk_id " targetHwnd) : WinGetProcessName("A")
}

GetSelectionWindowTitle(targetHwnd, hooks := "") {
    if (IsObject(hooks) && hooks.Has("getTitle"))
        return hooks["getTitle"].Call(targetHwnd)
    return targetHwnd ? WinGetTitle("ahk_id " targetHwnd) : WinGetTitle("A")
}

IsSelectionClassActive(className, hooks := "") {
    if (IsObject(hooks) && hooks.Has("isClassActive"))
        return !!hooks["isClassActive"].Call(className)
    return !!WinActive("ahk_class " . className)
}

SendSelectionKeys(keys, hooks := "") {
    if (IsObject(hooks) && hooks.Has("sendKeys"))
        return hooks["sendKeys"].Call(keys)
    Send keys
}

;# Get selected text from clipboard with validation
GetTextFromClip() {
    capture := CaptureExistingSelection()
    if !capture.Get("ok", false)
        throw Error(capture.Get("reason", "Unable to capture text"))
    return ValidateSelectedText(capture["text"])
}

; Capture selection from a known foreground target before UI changes active window.
CaptureExistingSelection(targetHwnd := 0, waitSeconds := CLIPBOARD_WAIT_SHORT, targetContext := "") {
    global _activeWin, _lastInputAcquisitionMs, _lastInputAcquisitionStart, _activeTargetContext
    global _captureExistingSelectionHook
    if (IsObject(_captureExistingSelectionHook) && _captureExistingSelectionHook.Has("captureExistingSelection"))
        return _captureExistingSelectionHook["captureExistingSelection"].Call(targetHwnd, waitSeconds, targetContext)
    if !targetHwnd {
        try targetHwnd := WinGetID("A")
        catch
            targetHwnd := 0
    }
    captureStart := A_TickCount
    _lastInputAcquisitionStart := captureStart
    if !IsObject(targetContext)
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
    capture := CaptureSelectedText(targetHwnd, waitSeconds, strategy["copyCommand"], "", targetContext)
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
        return Map("preserveSelection", true, "captureBeforeMenu", true, "copyCommand", "^+c", "allowSelectAllFallback", false)
    return Map("preserveSelection", false, "captureBeforeMenu", false, "copyCommand", "^c", "allowSelectAllFallback", allowSelectAll)
}

ShouldUseSelectAllFallback(strategy, capture) {
    if !strategy["allowSelectAllFallback"]
        return false
    return !capture.Get("ok", false) && capture.Get("reason", "") == "no_clipboard_update"
}

CaptureWithSelectAllFallback(targetHwnd, waitSeconds, copyCommand, strategy, capture, hooks := "", targetContext := "") {
    if !ShouldUseSelectAllFallback(strategy, capture)
        return capture
    if !IsCaptureTargetActive(targetHwnd, hooks, targetContext)
        return BuildSelectionCaptureResult(false, "", "target_changed", targetContext, A_TickCount)
    if (!capture.Has("initialClipboardSequence") || GetCaptureClipboardSequence(hooks) != capture["initialClipboardSequence"])
        return BuildSelectionCaptureResult(false, "", "capture_timeout", targetContext, A_TickCount)
    try {
        if (IsObject(hooks) && hooks.Has("sendSelectAll"))
            hooks["sendSelectAll"].Call(targetHwnd)
        else
            Send "^a"
    } catch {
        return BuildSelectionCaptureResult(false, "", "select_all_failed", targetContext, A_TickCount)
    }
    return CaptureSelectedText(targetHwnd, waitSeconds, copyCommand, hooks, targetContext)
}

; Capture one copy from a verified foreground target and read only a stable,
; fresh clipboard value. Hooks keep sequence and target races deterministic in tests.
CaptureSelectedText(targetHwnd, waitSeconds := CLIPBOARD_WAIT_SHORT, copyCommand := "^c", hooks := "", targetContext := "") {
    global SLEEP_AFTER_CLIPBOARD
    captureStart := GetCaptureTickCount(hooks)
    if !IsObject(targetContext)
        targetContext := CaptureTargetContext(targetHwnd)
    if !IsCaptureTargetActive(targetHwnd, hooks, targetContext)
        return BuildSelectionCaptureResult(false, "", "target_changed", targetContext, captureStart)

    initialSequence := GetCaptureClipboardSequence(hooks)
    try SendCaptureCopy(copyCommand, hooks)
    catch
        return BuildSelectionCaptureResult(false, "", "copy_failed", targetContext, captureStart)

    sawFreshCandidate := false
    loop {
        if !IsCaptureTargetActive(targetHwnd, hooks, targetContext)
            return BuildSelectionCaptureResult(false, "", "target_changed", targetContext, captureStart)

        elapsed := GetCaptureTickCount(hooks) - captureStart
        if (elapsed >= waitSeconds * 1000) {
            finalSequence := GetCaptureClipboardSequence(hooks)
            reason := (sawFreshCandidate || finalSequence != initialSequence) ? "capture_timeout" : "no_clipboard_update"
            return BuildSelectionCaptureResult(false, "", reason, targetContext, captureStart, "", 0, initialSequence)
        }
        beforeRead := GetCaptureClipboardSequence(hooks)
        if (beforeRead != initialSequence) {
            sawFreshCandidate := true
            ownerEvidence := GetCaptureClipboardOwnerEvidence(targetHwnd, hooks)
            try text := ReadCaptureClipboard(hooks)
            catch {
                text := ""
            }
            afterRead := GetCaptureClipboardSequence(hooks)

            ; Freshness and owner metadata apply only when the exact candidate
            ; stayed current throughout both evidence collection and the read.
            if (beforeRead == afterRead && afterRead != initialSequence) {
                if (text != "") {
                    if !IsCaptureTargetActive(targetHwnd, hooks, targetContext)
                        return BuildSelectionCaptureResult(false, "", "target_changed", targetContext, captureStart)
                    if (GetCaptureTickCount(hooks) - captureStart >= waitSeconds * 1000)
                        return BuildSelectionCaptureResult(false, "", "capture_timeout", targetContext, captureStart)
                    return BuildSelectionCaptureResult(true, text, "", targetContext, captureStart, ownerEvidence, afterRead)
                }
            }
        }

        elapsed := GetCaptureTickCount(hooks) - captureStart
        if (elapsed >= waitSeconds * 1000) {
            finalSequence := GetCaptureClipboardSequence(hooks)
            reason := (sawFreshCandidate || finalSequence != initialSequence) ? "capture_timeout" : "no_clipboard_update"
            return BuildSelectionCaptureResult(false, "", reason, targetContext, captureStart, "", 0, initialSequence)
        }
        SleepCapturePoll(Min(SLEEP_AFTER_CLIPBOARD, waitSeconds * 1000 - elapsed), hooks)
    }
}

; Owner metadata is diagnostic evidence. It does not decide whether a fresh
; candidate may be captured; the conservative setting routes uncertainty to review.
GetCaptureClipboardOwnerEvidence(targetHwnd, hooks := "") {
    if (IsObject(hooks) && hooks.Has("ownerEvidence")) {
        try return hooks["ownerEvidence"].Call(targetHwnd)
        catch
            return Map("verified", false, "ownerPid", 0, "targetPid", 0)
    }
    ownerHwnd := DllCall("GetClipboardOwner", "Ptr")
    targetPid := 0
    try targetPid := WinGetPID("ahk_id " targetHwnd)
    catch
        return Map("verified", false, "ownerPid", 0, "targetPid", 0)
    if !ownerHwnd
        return Map("verified", false, "ownerPid", 0, "targetPid", targetPid)
    ownerPid := 0
    DllCall("GetWindowThreadProcessId", "Ptr", ownerHwnd, "UInt*", &ownerPid, "UInt")
    return Map("verified", !!(ownerPid && targetPid && ownerPid == targetPid), "ownerPid", ownerPid, "targetPid", targetPid)
}

ShouldReviewUnverifiedClipboardOwner(capture, allowUnverified := false) {
    return IsObject(capture) && !capture.Get("ownerVerified", false) && !allowUnverified
}

IsCaptureTargetActive(targetHwnd, hooks := "", targetContext := "") {
    if IsObject(hooks) && hooks.Has("isTargetActive")
        return !!hooks["isTargetActive"].Call(targetHwnd)
    if !targetHwnd
        return false
    try {
        target := "ahk_id " targetHwnd
        if (!WinExist(target) || WinGetID("A") != targetHwnd)
            return false
        if (IsObject(targetContext) && targetContext.Get("pid", 0) && WinGetPID(target) != targetContext["pid"])
            return false
        if (IsObject(targetContext) && targetContext.Get("class", "") != "" && WinGetClass(target) != targetContext["class"])
            return false
        return true
    } catch {
        return false
    }
}

GetCaptureClipboardSequence(hooks := "") {
    if IsObject(hooks) && hooks.Has("getSequence")
        return hooks["getSequence"].Call()
    return DllCall("GetClipboardSequenceNumber", "UInt")
}

GetCaptureTickCount(hooks := "") {
    if IsObject(hooks) && hooks.Has("getTickCount")
        return hooks["getTickCount"].Call()
    return A_TickCount
}

SleepCapturePoll(milliseconds, hooks := "") {
    if (milliseconds <= 0)
        return
    if IsObject(hooks) && hooks.Has("sleep")
        hooks["sleep"].Call(milliseconds)
    else
        Sleep milliseconds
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

BuildSelectionCaptureResult(ok, text, reason, targetContext, startedAt, ownerEvidence := "", clipboardSequence := 0, initialClipboardSequence := 0) {
    ownerVerified := false
    ownerPid := 0
    targetPid := 0
    if IsObject(ownerEvidence) {
        ownerVerified := ownerEvidence.Get("verified", false)
        ownerPid := ownerEvidence.Get("ownerPid", 0)
        targetPid := ownerEvidence.Get("targetPid", 0)
    } else if (Type(ownerEvidence) == "Integer" || Type(ownerEvidence) == "Float") {
        ownerVerified := !!ownerEvidence
    }
    return Map(
        "ok", !!ok,
        "text", text,
        "ownerVerified", ownerVerified,
        "ownerPid", ownerPid,
        "targetPid", targetPid,
        "clipboardSequence", clipboardSequence,
        "initialClipboardSequence", initialClipboardSequence,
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
