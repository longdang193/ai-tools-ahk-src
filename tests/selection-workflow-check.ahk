#Requires AutoHotkey v2.0
#Warn All, Off
#Include ..\lib\_jxon.ahk
#Include ..\lib\_Cursor.ahk
#Include ..\lib\_MD2HTML.ahk
#Include ..\lib\Utils.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\API.ahk
#Include ..\lib\Selection.ahk
#Include ..\lib\UI.ahk

CLIPBOARD_WAIT_SHORT := 0.1
SLEEP_AFTER_CLIPBOARD := 1
SLEEP_AFTER_SELECTION := 1
MIN_TEXT_LENGTH := 1
_settingsCache := Map()
_configPinned := true
_configSnapshot := Map("values", Map())
testId := A_TickCount "-" DllCall("GetCurrentProcessId", "UInt")
SETTINGS_FILE := A_ScriptDir "\selection-workflow-check-" testId ".ini"
DEBUG_LOG_FILE := A_ScriptDir "\selection-workflow-check-" testId ".log"
RESULT_FILE := A_ScriptDir "\selection-workflow-check.result"
if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)
if FileExist(SETTINGS_FILE)
    FileDelete(SETTINGS_FILE)
if FileExist(DEBUG_LOG_FILE)
    FileDelete(DEBUG_LOG_FILE)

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

    ; SelectText mapping reuse, priority, case behavior, and lazy metadata queries
    ini := "[settings]`ndefault_mode=mode_test`ndebug=false`nallow_select_all_fallback=false`n"
    ini .= "[mode_test]`nmodel=test-model`n"
    ini .= "[selection_process]`nNoTePaD.eXe=^!p`n"
    ini .= "[selection_class]`nCaseSensitiveClass=^!c`n"
    ini .= "[selection_title]`nMiXeDTitle=^!t`n"
    FileAppend(ini, SETTINGS_FILE, "UTF-8")
    snapshot := BuildConfigSnapshot(SETTINGS_FILE, false)
    ActivateConfigSnapshot(snapshot)

    procMap1 := LoadSelectionMapping("selection_process")
    procMap2 := LoadSelectionMapping("selection_process")
    classMap := LoadSelectionMapping("selection_class")
    titleMap := LoadSelectionMapping("selection_title")
    CheckEqual("LoadSelectionMapping reuses cached process map object", procMap1 == procMap2, true)
    CheckEqual("process mapping keys are normalized to lowercase", procMap1.Has("notepad.exe") && !procMap1.Has("NoTePaD.eXe"), true)
    CheckEqual("class mapping keys preserve original case", classMap.Has("CaseSensitiveClass") && !classMap.Has("casesensitiveclass"), true)
    CheckEqual("title mapping keys are normalized to lowercase", titleMap.Has("mixedtitle") && !titleMap.Has("MiXeDTitle"), true)

    ; Process match wins over class/title and skips class/title/window-class metadata queries when debug=false
    state := ResetSelectTextProbe("Notepad.exe", "CaseSensitiveClass", "MiXeDTitle window", "captured via process")
    capture := SelectText(CreateSelectTextHooks(state))
    CheckEqual("process selection succeeds", capture["ok"], true)
    CheckEqual("process selection captures expected text", capture["text"], "captured via process")
    CheckEqual("process match is case-insensitive and beats class/title", JoinTestValues(state["sentKeys"], "|"), "^!p")
    CheckEqual("process match skips class active checks", state["classChecks"].Length, 0)
    CheckEqual("process match skips title query when debug=false", state["titleCalls"], 0)
    CheckEqual("process match preserves targetContext class", capture["targetContext"]["class"], "CaseSensitiveClass")
    CheckEqual("SelectText updates _activeWin", _activeWin, 1001)
    CheckEqual("SelectText updates _activeTargetContext", _activeTargetContext == capture["targetContext"], true)
    CheckEqual("SelectText records elapsedMs", capture["elapsedMs"] >= 0, true)

    ; Class match preserves case sensitivity, beats title, and skips title query when debug=false
    state := ResetSelectTextProbe("other.exe", "CaseSensitiveClass", "MiXeDTitle window", "captured via class", "CaseSensitiveClass")
    capture := SelectText(CreateSelectTextHooks(state))
    CheckEqual("class match beats title", JoinTestValues(state["sentKeys"], "|"), "^!c")
    CheckEqual("class check preserves exact configured key case", JoinTestValues(state["classChecks"], "|"), "CaseSensitiveClass")
    CheckEqual("class match skips title query when debug=false", state["titleCalls"], 0)

    ; Wrong-case class does not match; falls through to case-insensitive title substring match
    state := ResetSelectTextProbe("other.exe", "casesensitiveclass", "Editing MIXEDTITLE doc", "captured via title", "")
    capture := SelectText(CreateSelectTextHooks(state))
    CheckEqual("wrong-case class does not match", JoinTestValues(state["classChecks"], "|"), "CaseSensitiveClass")
    CheckEqual("title match queries title once", state["titleCalls"], 1)
    CheckEqual("title match is case-insensitive substring", JoinTestValues(state["sentKeys"], "|"), "^!t")

    ; Empty process and empty title fall through cleanly to fallback
    state := ResetSelectTextProbe("", "OtherClass", "", "captured via empty metadata fallback", "")
    capture := SelectText(CreateSelectTextHooks(state))
    CheckEqual("empty process/title falls back to quick-line", JoinTestValues(state["sentKeys"], "|"), "{End}|+{Home}")
    CheckEqual("empty title still queried once when title mapping is non-empty", state["titleCalls"], 1)

    ; Empty title mapping skips WinGetTitle and falls back to {End}+{Home}
    FileDelete(SETTINGS_FILE)
    iniEmptyTitle := "[settings]`ndefault_mode=mode_test`ndebug=false`nallow_select_all_fallback=false`n"
    iniEmptyTitle .= "[mode_test]`nmodel=test-model`n[selection_process]`n[selection_class]`n[selection_title]`n"
    FileAppend(iniEmptyTitle, SETTINGS_FILE, "UTF-8")
    ActivateConfigSnapshot(BuildConfigSnapshot(SETTINGS_FILE, false))
    state := ResetSelectTextProbe("other.exe", "PlainClass", "Ignored Window Title", "captured via fallback", "")
    capture := SelectText(CreateSelectTextHooks(state))
    CheckEqual("empty title mapping skips title query when debug=false", state["titleCalls"], 0)
    CheckEqual("unmatched app uses quick-line fallback", JoinTestValues(state["sentKeys"], "|"), "{End}|+{Home}")

    ; Windows Terminal preserves existing selection and uses Ctrl+Shift+C when not overridden
    state := ResetSelectTextProbe("WindowsTerminal.exe", "CASCADIA_HOSTING_WINDOW_CLASS", "PowerShell", "terminal selection", "")
    capture := SelectText(CreateSelectTextHooks(state))
    CheckEqual("Windows Terminal sends no selection keystrokes by default", state["sentKeys"].Length, 0)
    CheckEqual("Windows Terminal copies with Ctrl+Shift+C", JoinTestValues(state["copyCommands"], "|"), "^+c")
    CheckEqual("Windows Terminal skips title query when debug=false", state["titleCalls"], 0)

    ; Explicit Windows Terminal process mapping still sends configured command while preserving copyCommand
    FileDelete(SETTINGS_FILE)
    iniWt := "[settings]`ndefault_mode=mode_test`ndebug=true`nallow_select_all_fallback=false`n"
    iniWt .= "[mode_test]`nmodel=test-model`n[selection_process]`nWindowsTerminal.exe=^!w`n"
    FileAppend(iniWt, SETTINGS_FILE, "UTF-8")
    ActivateConfigSnapshot(BuildConfigSnapshot(SETTINGS_FILE, false))
    state := ResetSelectTextProbe("WindowsTerminal.exe", "CASCADIA_HOSTING_WINDOW_CLASS", "Debug Terminal Title", "explicit terminal text", "")
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    capture := SelectText(CreateSelectTextHooks(state))
    CheckEqual("explicit Windows Terminal process mapping sends configured command", JoinTestValues(state["sentKeys"], "|"), "^!w")
    CheckEqual("explicit Windows Terminal mapping keeps Ctrl+Shift+C copy", JoinTestValues(state["copyCommands"], "|"), "^+c")
    CheckEqual("debug logging does not fetch a title when title matching is unused", state["titleCalls"], 0)
    debugLog := FileRead(DEBUG_LOG_FILE)
    CheckEqual("debug log excludes sensitive window title", InStr(debugLog, "Debug Terminal Title") = 0, true)
    CheckEqual("debug log excludes selected text", InStr(debugLog, "explicit terminal text") = 0, true)
    CheckEqual("debug log retains selection decision metadata", InStr(debugLog, "Selection decision -> process: WindowsTerminal.exe, class: CASCADIA_HOSTING_WINDOW_CLASS, matchedBy: process, matchedKey: windowsterminal.exe, matchedCmd: ^!w, capture: , textLen: 22") > 0, true)
} catch as e {
    CleanupSelectionTestFiles()
    FileAppend("FAIL: " e.Message " (line " e.Line ")`n" e.Stack "`n", RESULT_FILE)
    ExitApp(1)
} finally {
    CleanupSelectionTestFiles()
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

ResetSelectTextProbe(processName, className, titleText, clipboardText, activeClassForMatch := "") {
    return Map(
        "hwnd", 1001,
        "process", processName,
        "class", className,
        "activeClass", activeClassForMatch,
        "title", titleText,
        "clipboardText", clipboardText,
        "processCalls", 0,
        "classChecks", [],
        "titleCalls", 0,
        "sentKeys", [],
        "copyCommands", [],
        "seqCalls", 0,
        "tick", 0
    )
}

CreateSelectTextHooks(state) {
    return Map(
        "getActiveWindow", (*) => state["hwnd"],
        "captureTargetContext", (hwnd) => Map("hwnd", hwnd, "pid", 4242, "class", state["class"], "controlHwnd", 4243),
        "getProcessName", (hwnd) => (state["processCalls"] += 1, state["process"]),
        "isClassActive", (className) => (state["classChecks"].Push(className), state["activeClass"] == className),
        "getTitle", (hwnd) => (state["titleCalls"] += 1, state["title"]),
        "sendKeys", (keys) => state["sentKeys"].Push(keys),
        "isTargetActive", (hwnd) => true,
        "getSequence", (*) => ((state["seqCalls"] += 1) <= 1 ? 1 : 2),
        "sendCopy", (cmd) => state["copyCommands"].Push(cmd),
        "readClipboard", (*) => state["clipboardText"],
        "ownerEvidence", (*) => true,
        "getTickCount", (*) => state["tick"],
        "sleep", (ms) => (state["tick"] += ms)
    )
}

JoinTestValues(items, sep := ",") {
    out := ""
    for i, item in items
        out .= (i == 1 ? "" : sep) item
    return out
}

CleanupSelectionTestFiles() {
    global SETTINGS_FILE, DEBUG_LOG_FILE
    if FileExist(SETTINGS_FILE)
        try FileDelete(SETTINGS_FILE)
    if FileExist(DEBUG_LOG_FILE)
        try FileDelete(DEBUG_LOG_FILE)
}
