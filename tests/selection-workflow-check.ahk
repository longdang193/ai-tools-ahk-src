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
    CheckEqual("only Windows Terminal permits unverified clipboard owners", terminalStrategy["allowUnverifiedClipboardOwner"] && !editorStrategy["allowUnverifiedClipboardOwner"], true)
    CheckEqual("foreign owner is accepted for Windows Terminal", IsClipboardOwnerAllowed(200, 100, true), true)
    CheckEqual("ownerless clipboard is accepted for Windows Terminal", IsClipboardOwnerAllowed(0, 100, true), true)
    CheckEqual("foreign owner is rejected for other apps", IsClipboardOwnerAllowed(200, 100, false), false)
    CheckEqual("matching owner is accepted for other apps", IsClipboardOwnerAllowed(100, 100, false), true)

    testTargetHwnd := A_ScriptHwnd
    copyCount := 0
    hooks := Map(
        "isTargetActive", (*) => false,
        "getSequence", (*) => 1,
        "sendCopy", (command) => RecordCopy(command),
        "readClipboard", (*) => "unexpected",
        "ownerAllowed", (*) => true
    )
    capture := CaptureSelectedText(testTargetHwnd, 0.1, "^+c", true, hooks)
    CheckEqual("target change before copy is rejected", capture["reason"], "target_changed")
    CheckEqual("target change before copy sends no copy", copyCount, 0)

    targetActive := true
    hooks["isTargetActive"] := IsTargetActiveForTest
    capture := CaptureSelectedText(testTargetHwnd, 0, "^+c", true, hooks)
    CheckEqual("unchanged clipboard reports no update", capture["reason"], "no_clipboard_update")
    CheckEqual("no-update capture sends exactly one copy", copyCount, 1)

    sequenceValues := [2, 3, 3, 3]
    sequenceIndex := 0
    readValues := ["unstable old text", "fresh stable text"]
    readIndex := 0
    readHooks := Map(
        "getSequence", (*) => NextSequence(),
        "readClipboard", (*) => NextClipboardText()
    )
    fresh := ReadStableClipboardText(1, readHooks)
    CheckEqual("clipboard read retries when sequence changes during read", fresh["ok"], true)
    CheckEqual("clipboard read returns text from stable sequence", fresh["text"], "fresh stable text")
    CheckEqual("clipboard reads remain bounded", readIndex, 2)

    sequenceValues := [1, 2]
    sequenceIndex := 0
    hooks["isTargetActive"] := (*) => NextTargetState()
    hooks["getSequence"] := (*) => NextSequence()
    hooks["readClipboard"] := (*) => "fresh text"
    hooks["ownerAllowed"] := (*) => true
    targetStates := [true, true, true, false]
    targetStateIndex := 0
    capture := CaptureSelectedText(testTargetHwnd, 0.1, "^+c", true, hooks)
    CheckEqual("target change after clipboard update is rejected", capture["reason"], "target_changed")
    CheckEqual("post-update target check sent one copy", copyCount, 2)

    CheckEqual("select-all fallback is off by default", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "no_clipboard_update")), false)
    _settingsCache["settings.allow_select_all_fallback"] := "true"
    CheckEqual("explicit fallback setting is readable", GetSetting("settings", "allow_select_all_fallback", false), "true")
    editorStrategy := GetSelectionStrategy("notepad.exe")
    terminalStrategy := GetSelectionStrategy("WindowsTerminal.exe")
    CheckEqual("explicit fallback setting reaches strategy", editorStrategy["allowSelectAllFallback"], true)
    CheckEqual("select-all fallback allows an explicit no-update result", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "no_clipboard_update")), true)
    CheckEqual("no-update reason on a successful capture is not eligible", ShouldUseSelectAllFallback(editorStrategy, Map("ok", true, "text", "captured", "reason", "no_clipboard_update")), false)
    CheckEqual("select-all fallback allows a successful empty capture", ShouldUseSelectAllFallback(editorStrategy, Map("ok", true, "text", "", "reason", "")), true)
    CheckEqual("select-all fallback rejects successful non-empty capture", ShouldUseSelectAllFallback(editorStrategy, Map("ok", true, "text", "captured", "reason", "")), false)
    CheckEqual("target-changed capture does not select all", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "target_changed")), false)
    CheckEqual("owner-rejected capture does not select all", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "clipboard_owner_mismatch")), false)
    CheckEqual("unstable capture does not select all", ShouldUseSelectAllFallback(editorStrategy, Map("ok", false, "text", "", "reason", "clipboard_unstable")), false)
    CheckEqual("Windows Terminal never uses select-all fallback", ShouldUseSelectAllFallback(terminalStrategy, Map("ok", false, "text", "", "reason", "no_clipboard_update")), false)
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
