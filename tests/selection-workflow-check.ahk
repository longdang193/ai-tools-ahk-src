#Requires AutoHotkey v2.0
#Warn All, Off
#Include ..\lib\Config.ahk
#Include ..\lib\Selection.ahk

CLIPBOARD_WAIT_SHORT := 0.1
SLEEP_AFTER_CLIPBOARD := 1
MIN_TEXT_LENGTH := 1
_settingsCache := Map()
_configPinned := true
_configSnapshot := Map("values", Map())
RESULT_FILE := A_ScriptDir "\selection-workflow-check.result"
if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)

try {
    terminalStrategy := GetSelectionStrategy("WindowsTerminal.exe")
    editorStrategy := GetSelectionStrategy("notepad.exe")
    CheckEqual("Windows Terminal captures before a menu", terminalStrategy["captureBeforeMenu"], true)
    CheckEqual("other apps do not capture before a menu", editorStrategy["captureBeforeMenu"], false)
    CheckEqual("Windows Terminal preserves the current selection", terminalStrategy["preserveSelection"], true)
    CheckEqual("uncertain owner is reviewed by default", ShouldReviewUnverifiedClipboardOwner(Map("ownerVerified", false), false), true)
    CheckEqual("explicit setting permits uncertain owner", ShouldReviewUnverifiedClipboardOwner(Map("ownerVerified", false), true), false)
    CheckEqual("verified owner does not require review", ShouldReviewUnverifiedClipboardOwner(Map("ownerVerified", true), false), false)
    CheckEqual("setting default is conservative", GetSetting("settings", "allow_unverified_clipboard_owner", false), false)

    testTargetHwnd := A_ScriptHwnd
    copyCount := 0
    fakeTick := 0
    hooks := Map(
        "isTargetActive", (*) => false,
        "getSequence", (*) => 1,
        "sendCopy", (command) => RecordCopy(command),
        "readClipboard", (*) => "unexpected",
        "ownerEvidence", (*) => false,
        "getTickCount", (*) => GetFakeTick(),
        "sleep", (ms) => AdvanceFakeTick(ms)
    )
    capture := CaptureSelectedText(testTargetHwnd, 0.1, "^+c", hooks)
    CheckEqual("target change before copy is rejected", capture["reason"], "target_changed")
    CheckEqual("target change before copy sends no copy", copyCount, 0)

    targetActive := true
    hooks["isTargetActive"] := IsTargetActiveForTest
    capture := CaptureSelectedText(testTargetHwnd, 0, "^+c", hooks)
    CheckEqual("unchanged clipboard reports no update", capture["reason"], "no_clipboard_update")
    CheckEqual("no-update capture sends exactly one copy", copyCount, 1)
    CheckEqual("stale capture is eligible only when fallback is explicitly enabled", ShouldUseSelectAllFallback(Map("allowSelectAllFallback", true), capture), true)

    sequenceValues := [1, 2, 2, 2]
    sequenceIndex := 0
    readValues := ["fresh stable text"]
    readIndex := 0
    readHooks := Map(
        "isTargetActive", (*) => true,
        "sendCopy", (command) => RecordCopy(command),
        "getSequence", (*) => NextSequence(),
        "readClipboard", (*) => NextClipboardText(),
        "ownerEvidence", (*) => false,
        "getTickCount", (*) => GetFakeTick(),
        "sleep", (ms) => AdvanceFakeTick(ms)
    )
    fresh := CaptureSelectedText(testTargetHwnd, 0.1, "^c", readHooks)
    CheckEqual("fresh candidate failure reason", fresh["reason"], "")
    CheckEqual("fresh candidate is accepted despite uncertain owner", fresh["ok"], true)
    CheckEqual("clipboard read returns fresh text", fresh["text"], "fresh stable text")
    CheckEqual("owner uncertainty is retained as metadata", fresh["ownerVerified"], false)
    CheckEqual("candidate sequence is retained as diagnostic metadata", fresh["clipboardSequence"], 2)
    CheckEqual("capture sends a single copy", copyCount, 2)

    sequenceValues := [1, 2, 3, 3, 3]
    sequenceIndex := 0
    readValues := ["discarded candidate", "new candidate"]
    readIndex := 0
    fresh := CaptureSelectedText(testTargetHwnd, 0.1, "^c", readHooks)
    CheckEqual("sequence change discards and reassesses the candidate", fresh["text"], "new candidate")
    CheckEqual("changed candidate is read again within one copy", copyCount, 3)

    sequenceValues := [1, 2, 2, 2, 2, 2]
    sequenceIndex := 0
    readValues := ["", "delayed text"]
    readIndex := 0
    fakeTick := 0
    fresh := CaptureSelectedText(testTargetHwnd, 0.1, "^c", readHooks)
    CheckEqual("empty candidate is retried until text is readable", fresh["text"], "delayed text")
    CheckEqual("empty retry does not recopy", copyCount, 4)

    sequenceValues := [1, 2, 2, 2, 2, 2]
    sequenceIndex := 0
    readValues := ["transient", "recovered text"]
    readIndex := 0
    readHooks["readClipboard"] := (*) => ReadWithTransientFailure()
    fakeTick := 0
    fresh := CaptureSelectedText(testTargetHwnd, 0.1, "^c", readHooks)
    CheckEqual("transient clipboard errors retry in the existing window", fresh["text"], "recovered text")
    CheckEqual("transient error does not recopy", copyCount, 5)

    sequenceValues := [1, 2, 2, 2, 2, 2]
    sequenceIndex := 0
    readHooks["readClipboard"] := (*) => ThrowClipboardRead()
    fakeTick := 0
    fresh := CaptureSelectedText(testTargetHwnd, 0.05, "^c", readHooks)
    CheckEqual("repeated transient read errors exhaust the same deadline", fresh["reason"], "capture_timeout")
    CheckEqual("transient read failure cannot trigger fallback", ShouldUseSelectAllFallback(Map("allowSelectAllFallback", true), fresh), false)
    CheckEqual("transient failure does not recopy", copyCount, 6)

    sequenceValues := [1, 2, 2, 2, 2, 2]
    sequenceIndex := 0
    emptyReadCount := 0
    readHooks["readClipboard"] := (*) => ReadAlwaysEmpty()
    fakeTick := 0
    fresh := CaptureSelectedText(testTargetHwnd, 0.05, "^c", readHooks)
    CheckEqual("deadline exhaustion rejects an empty fresh candidate", fresh["ok"], false)
    CheckEqual("deadline exhaustion is recoverable", fresh["reason"], "capture_timeout")
    CheckEqual("empty reads continue multiple times until deadline", emptyReadCount > 1, true)
    CheckEqual("deadline exhaustion does not recopy", copyCount, 7)

    sequenceValues := [1, 1, 1, 2]
    sequenceIndex := 0
    readValues := []
    readIndex := 0
    lateUpdateSampleTick := -1
    readHooks["getSequence"] := (*) => NextSequenceAtTick()
    readHooks["readClipboard"] := (*) => (readIndex += 1, "unexpected clipboard read")
    fakeTick := 0
    copyCountBeforeLateUpdate := copyCount
    lateCapture := CaptureSelectedText(testTargetHwnd, 0.002, "^c", readHooks)
    CheckEqual("late clipboard update at deadline is not classified as stale", lateCapture["reason"], "capture_timeout")
    CheckEqual("late sequence candidate is sampled at the deadline", lateUpdateSampleTick, 2)
    CheckEqual("late candidate text is never read", readIndex, 0)
    CheckEqual("late deadline update remains ineligible for fallback", ShouldUseSelectAllFallback(Map("allowSelectAllFallback", true), lateCapture), false)
    CheckEqual("late update capture sends exactly one copy", copyCount - copyCountBeforeLateUpdate, 1)

    sequenceValues := [1, 2]
    sequenceIndex := 0
    readHooks["getSequence"] := (*) => NextSequence()
    hooks["isTargetActive"] := (*) => NextTargetState()
    hooks["getSequence"] := (*) => NextSequence()
    hooks["readClipboard"] := (*) => "fresh text"
    hooks["ownerEvidence"] := (*) => true
    targetStates := [true, true, false]
    targetStateIndex := 0
    capture := CaptureSelectedText(testTargetHwnd, 0.1, "^+c", hooks)
    CheckEqual("target change after clipboard update is rejected", capture["reason"], "target_changed")
    CheckEqual("post-update target check sends one copy", copyCount, 9)

    CheckEqual("select-all fallback is off by default", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "no_clipboard_update")), false)
    _settingsCache["settings.allow_select_all_fallback"] := "true"
    CheckEqual("explicit fallback setting is readable", GetSetting("settings", "allow_select_all_fallback", false), "true")
    editorStrategy := GetSelectionStrategy("notepad.exe")
    terminalStrategy := GetSelectionStrategy("WindowsTerminal.exe")
    CheckEqual("explicit fallback setting reaches strategy", editorStrategy["allowSelectAllFallback"], true)
    CheckEqual("select-all fallback allows only explicit no-update result", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "no_clipboard_update")), true)
    CheckEqual("select-all fallback rejects timed-out capture", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "capture_timeout")), false)
    CheckEqual("select-all fallback rejects failed copy", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "copy_failed")), false)
    CheckEqual("select-all fallback rejects fresh empty data", ShouldUseSelectAllFallback(editorStrategy, Map("ok", true, "text", "", "reason", "")), false)
    CheckEqual("select-all fallback rejects uncertain owner", ShouldUseSelectAllFallback(editorStrategy, Map("ok", true, "text", "captured", "ownerVerified", false, "reason", "")), false)
    CheckEqual("select-all fallback rejects unreadable fresh data", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "clipboard_read_failed")), false)
    CheckEqual("no-update reason on a successful capture is not eligible", ShouldUseSelectAllFallback(editorStrategy, Map("ok", true, "text", "captured", "reason", "no_clipboard_update")), false)
    CheckEqual("select-all fallback rejects successful non-empty capture", ShouldUseSelectAllFallback(editorStrategy, Map("ok", true, "text", "captured", "reason", "")), false)
    CheckEqual("target-changed capture does not select all", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "target_changed")), false)
    CheckEqual("owner-rejected capture does not select all", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "clipboard_owner_mismatch")), false)
    CheckEqual("unstable capture does not select all", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "clipboard_unstable")), false)
    CheckEqual("Windows Terminal never uses select-all fallback", ShouldUseSelectAllFallback(terminalStrategy, Map("ok", false, "text", "", "reason", "no_clipboard_update")), false)

    fallbackState := Map("selectAllCount", 0, "copyCount", 0)
    fallbackHooks := Map(
        "isTargetActive", (*) => true,
        "sendSelectAll", (*) => (fallbackState["selectAllCount"] += 1),
        "sendCopy", (command) => (fallbackState["copyCount"] += 1),
        "getSequence", (*) => NextSequence(),
        "readClipboard", (*) => "selected document text",
        "ownerEvidence", (*) => true,
        "getTickCount", (*) => GetFakeTick(),
        "sleep", (ms) => AdvanceFakeTick(ms)
    )
    sequenceValues := [1, 1, 2, 2]
    sequenceIndex := 0
    fakeTick := 0
    fallbackCapture := CaptureWithSelectAllFallback(testTargetHwnd, 0.1, "^c", editorStrategy, Map("ok", false, "text", "", "reason", "no_clipboard_update", "initialClipboardSequence", 1), fallbackHooks)
    CheckEqual("explicit fallback selects all after no update", fallbackState["selectAllCount"], 1)
    CheckEqual("explicit fallback captures from the original target", fallbackCapture["text"], "selected document text")
    CheckEqual("fallback sends exactly one copy after Ctrl+A", fallbackState["copyCount"], 1)

    fallbackState["selectAllCount"] := 0
    changedSequenceHooks := Map(
        "isTargetActive", (*) => true,
        "sendSelectAll", (*) => (fallbackState["selectAllCount"] += 1),
        "getSequence", (*) => 2
    )
    staleResult := Map("ok", false, "text", "", "reason", "no_clipboard_update", "initialClipboardSequence", 1)
    rejectedFallback := CaptureWithSelectAllFallback(testTargetHwnd, 0.1, "^c", editorStrategy, staleResult, changedSequenceHooks)
    CheckEqual("sequence change just before fallback blocks Ctrl+A", rejectedFallback["reason"], "capture_timeout")
    CheckEqual("late update before fallback sends no Ctrl+A", fallbackState["selectAllCount"], 0)

    fallbackState["selectAllCount"] := 0
    fallbackState["copyCount"] := 0
    changedTargetHooks := Map("isTargetActive", (*) => false, "sendSelectAll", (*) => (fallbackState["selectAllCount"] += 1))
    rejectedFallback := CaptureWithSelectAllFallback(testTargetHwnd, 0.1, "^c", editorStrategy, Map("ok", false, "text", "", "reason", "no_clipboard_update"), changedTargetHooks)
    CheckEqual("fallback revalidates target before Ctrl+A", rejectedFallback["reason"], "target_changed")
    CheckEqual("changed target receives no Ctrl+A", fallbackState["selectAllCount"], 0)
} catch as e {
    FileAppend("FAIL: " e.Message " (line " e.Line ")`n" e.Stack "`n", RESULT_FILE)
    ExitApp(1)
}

if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)
ExitApp(0)

CheckEqual(name, actual, expected) {
    if (actual != expected)
        throw Error(name " expected [" expected "] got [" actual "]")
}

RecordCopy(command) {
    global copyCount
    copyCount += 1
}

IsTargetActiveForTest(hwnd) {
    global targetActive
    return targetActive
}

NextSequence() {
    global sequenceValues, sequenceIndex
    sequenceIndex += 1
    return sequenceValues[Min(sequenceIndex, sequenceValues.Length)]
}

NextSequenceAtTick() {
    global sequenceValues, sequenceIndex, fakeTick, lateUpdateSampleTick
    sequenceIndex += 1
    value := sequenceValues[Min(sequenceIndex, sequenceValues.Length)]
    if (value == 2)
        lateUpdateSampleTick := fakeTick
    return value
}

NextClipboardText() {
    global readValues, readIndex
    readIndex += 1
    return readValues[readIndex]
}

NextTargetState() {
    global targetStates, targetStateIndex
    targetStateIndex += 1
    return targetStates[Min(targetStateIndex, targetStates.Length)]
}

GetFakeTick() {
    global fakeTick
    return fakeTick
}

AdvanceFakeTick(ms) {
    global fakeTick
    fakeTick += ms
}

ReadWithTransientFailure() {
    global readIndex, readValues
    readIndex += 1
    if (readIndex == 1)
        throw Error("clipboard temporarily unavailable")
    return readValues[readIndex]
}

ThrowClipboardRead() {
    throw Error("clipboard temporarily unavailable")
}

ReadAlwaysEmpty() {
    global emptyReadCount
    emptyReadCount += 1
    return ""
}
