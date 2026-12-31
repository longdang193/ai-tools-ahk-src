#Requires AutoHotkey v2.0
#Warn All, Off
#Include ..\lib\_jxon.ahk
#Include ..\lib\_Cursor.ahk
#Include ..\lib\_MD2HTML.ahk
#Include ..\lib\Utils.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\Selection.ahk
#Include ..\lib\UI.ahk
#Include ..\lib\API.ahk
#Include ..\lib\VocabularySelection.ahk
#Include ..\lib\VocabularyCore.ahk
#Include ..\lib\Vocabulary.ahk
#Include ..\lib\VocabularyChromeBridge.ahk

; Native controls, real VocabShow/WM_COPYDATA handlers and real asynchronous
; CallAPI path. Dedicated loopback endpoint and local state, no production
; registry, settings, browser, Anki, credentials or provider requests.
root := A_Temp "\vocab-auto-" A_TickCount "-" DllCall("GetCurrentProcessId", "uint")
DirCreate(root)
SETTINGS_FILE := root "\settings.ini"
DEBUG_LOG_FILE := root "\debug.log"
portFile := root "\port.txt"
DEFAULT_MAX_TOKENS := 1000
DEFAULT_TEMPERATURE := 0.7
DEFAULT_TOP_P := 1
DEFAULT_API_TIMEOUT := 5
DEFAULT_CONNECT_TIMEOUT := 1
DEFAULT_SEND_TIMEOUT := 1
HTTP_RESOLVE_TIMEOUT := 1000
WAIT_TOOLTIP_UPDATE_INTERVAL := 500
TOOLTIP_CLEAR_DELAY := 1000
MSGBOX_ERROR := 16
MIN_TEXT_LENGTH := 1
MAX_TEXT_LENGTH := 16000
checks := 0, pid := 0, exitCode := 0
try {
    Run('node "' A_ScriptDir '\vocabulary-capture-mock.js" "' portFile '"', , "Hide", &pid)
    start := A_TickCount
    while !FileExist(portFile) {
        if A_TickCount - start > 5000
            throw Error("Mock server failed to start.")
        Sleep(25)
    }
    endpoint := "http://127.0.0.1:" Trim(FileRead(portFile))
    FileAppend("[settings]`ndefault_mode=mode_mock`ndefault_api_key=test-only-key`nconfirm_before_send=false`nmax_retries=0`n[mode_mock]`nmodel=fixture`nendpoint=" endpoint "/v1/chat/completions`n", SETTINGS_FILE, "UTF-8-RAW")
    sentence := "Obwohl ich anfangs Zweifel hatte, stellte sich die Entscheidung im Nachhinein als richtig heraus."
    source := Map("sentence", sentence, "selected", "Zweifel", "verified", true)

    ; Existing state files and malformed preferences must never implicitly opt in.
    _vocabState := VocabNewState()
    Check("new state defaults to manual", VocabAutoGenerateEnabled(_vocabState), false)
    _vocabState.Delete("autoGenerate")
    _vocabState["deck"] := "Scratch", _vocabState["model"] := "Scratch Type"
    _vocabState["fields"] := ["Word", "Meaning", "Example", "Translation"]
    VocabSaveState(_vocabState)
    _vocabState := VocabLoadState()
    Check("old state defaults to manual", VocabAutoGenerateEnabled(_vocabState), false)
    Check("old destination retained", _vocabState["deck"], "Scratch")
    _vocabState["autoGenerate"] := "1"
    VocabSaveState(_vocabState)
    _vocabState := VocabLoadState()
    Check("malformed string never opts in", VocabAutoGenerateEnabled(_vocabState), false)

    VocabShow(source, false, true, false)
    w := _vocabWindow
    Sleep(100)
    Check("global review disabled alone does not generate", Stats()["ai"], 0)
    Check("manual mode result list starts empty", w["rows"].Length, 0)
    _vocabChromeBridge := Gui("+ToolWindow", "Disposable Vocabulary Auto Test Receiver")
    Check("manual bridge capture accepted", CaptureChrome("Zweifel"), 1)
    Critical("Off")
    Sleep(100)
    Check("manual bridge mode no AI", Stats()["ai"], 0)
    Check("manual bridge anchor prefilled", w["request"].Value, "Zweifel")

    ; The actual checkbox and settings-save path persist the preference without
    ; triggering a request for the already visible capture. No Anki discovery.
    SavePreference(true)
    Check("saved preference reloads as true", VocabAutoGenerateEnabled(VocabLoadState()), true)
    Check("settings save preserves destination", VocabLoadState()["deck"], "Scratch")
    Sleep(100)
    Check("saving settings does not generate existing capture", Stats()["ai"], 0)
    IniWrite("true", SETTINGS_FILE, "settings", "confirm_before_send")
    ActivateConfigSnapshot(BuildConfigSnapshot(SETTINGS_FILE, false))
    Check("global review enabled", ParseBooleanValue(GetSetting("settings", "confirm_before_send", false), false), true)

    VocabShow(source, false, true, false)
    WaitAuto()
    Check("opt-in verified capture generates once", Stats()["ai"], 1)
    Check("auto generation populates native results", w["list"].GetCount(), 2)
    Check("exact source unchanged", w["source"].Value, sentence)
    Check("selected expression is context anchor", Stats()["lastMine"]["selected"], "Zweifel")
    Check("auto generation mines whole source, not Add expression", Stats()["lastMine"]["requested"], "")
    VocabShowWindow(w, false)
    Sleep(100)
    Check("merely showing same window does not request", Stats()["ai"], 1)
    VocabShow(source, false, true, false)
    WaitAuto()
    Check("same captured source reuses cache", Stats()["ai"], 1)
    Check("same capture restores cached rows", w["rows"].Length, 2)

    Check("bridge capture accepted", CaptureChrome("Entscheidung"), 1)
    ; Direct invocation retains Critical until we release it, just as the real
    ; message handler returns before scheduled work can run.
    Check("bridge acknowledges before provider startup", _running, false)
    Check("bridge queues one deferred action", IsObject(w.Get("autoCapture", "")), true)
    Critical("Off")
    WaitAuto()
    Check("bridge opt-in generates exactly once", Stats()["ai"], 2)
    Check("bridge auto request uses captured expression", Stats()["lastMine"]["selected"], "Entscheidung")
    Check("bridge retains Add expression prefill", w["request"].Value, "Entscheidung")
    Check("bridge sends original exact sentence", Stats()["lastMine"]["source"], sentence)
    Check("invalid bridge range rejected", CaptureChrome("Entscheidung", true), 0)
    Critical("Off")
    Sleep(100)
    Check("invalid bridge no request", Stats()["ai"], 2)
    _vocabCaptureDispatch := true
    Check("bridge refuses a capture during auto dispatch admission", CaptureChrome("Zweifel"), 2)
    Critical("Off")
    _vocabCaptureDispatch := false

    ; Replace a queued capture before timers can run; only the newest is sent.
    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    VocabShow(Map("sentence", sentence, "selected", "Nachhinein", "verified", true), false, true, false)
    Critical("Off")
    WaitAuto()
    Check("only newest queued capture generated", Stats()["ai"], 3)
    Check("newest capture is the provider context", Stats()["lastMine"]["selected"], "Nachhinein")

    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    VocabHideWindow(w)
    Critical("Off")
    Sleep(100)
    Check("hide cancels queued generation", Stats()["ai"], 3)
    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    w["source"].Value := "An unrelated draft."
    VocabInvalidateSource()
    Critical("Off")
    Sleep(100)
    Check("editing cancels auto-generation", Stats()["ai"], 3)
    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    ; Even a programmatic edit without a Change event is caught at dispatch.
    w["source"].Value := "Another draft."
    Critical("Off")
    WaitAuto()
    Check("changed input at dispatch never auto-sent", Stats()["ai"], 3)

    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    VocabGenerate(false)
    Critical("Off")
    WaitAuto()
    Sleep(100)
    Check("manual Generate consumes pending auto-generation", Stats()["ai"], 4)

    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "stellte", "verified", true), false, true, false)
    _captureActive := true
    Critical("Off")
    WaitAuto()
    _captureActive := false
    Sleep(100)
    Check("busy capture skips auto-generation without retry", Stats()["ai"], 4)

    for _, blocked in [Map("sentence", sentence, "selected", "Zweifel", "verified", false),
        Map("sentence", sentence, "selected", "Zweifel", "verified", true, "blocked", true),
        Map("sentence", "   ", "selected", " ", "verified", true),
        Map("sentence", sentence, "selected", "not in source", "verified", true),
        Map("sentence", sentence, "selected", "Zweifel", "prefill", true),
        Map("sentence", sentence Format("{:04001}", 0), "selected", "Zweifel", "verified", true),
        Map()] {
        VocabShow(blocked, false, true, false)
        Sleep(50)
        Check("unverified, invalid, empty or blocked capture stays manual", Stats()["ai"], 4)
    }
    VocabShow(Map("sentence", sentence, "selected", "Zweifel", "verified", true), true, true, false)
    Sleep(100)
    Check("Ask and Mine stays manual", Stats()["ai"], 4)
    VocabShow(Map(), false, false, false)
    Sleep(100)
    Check("mode switch/draft restoration stays manual", Stats()["ai"], 4)
    VocabShow(Map("sentence", sentence, "selected", "stellte", "verified", true), false, false, false)
    Sleep(100)
    Check("restoring a source is not a new capture", Stats()["ai"], 4)

    SavePreference(false)
    Check("disabled preference persists", VocabAutoGenerateEnabled(VocabLoadState()), false)
    Check("bridge accepted after disabling", CaptureChrome("stellte"), 1)
    Critical("Off")
    Sleep(100)
    Check("disabled mode returns to manual generation", Stats()["ai"], 4)
    Check("disabled bridge preserves selected expression", w["request"].Value, "stellte")
    VocabGenerate(false)
    WaitAuto()
    Check("manual Generate still works after disabling", Stats()["ai"], 5)
    FileAppend("PASS " checks " native auto-generation checks (mock provider).", "*")
} catch as e {
    FileAppend("FAIL: " e.Message " (" e.Line ") " e.Stack, "**")
    exitCode := 1
} finally {
    if IsObject(_vocabWindow) {
        try VocabCancelPendingAuto(_vocabWindow)
        try _vocabWindow["gui"].Destroy()
    }
    if IsObject(_vocabChromeBridge)
        try _vocabChromeBridge.Destroy()
    if pid
        try ProcessClose(pid)
    for _, path in [SETTINGS_FILE, DEBUG_LOG_FILE, portFile, VocabStatePath()] {
        if FileExist(path)
            try FileDelete(path)
    }
    try DirDelete(root)
}
ExitApp(exitCode)

Check(name, actual, expected) {
    global checks
    if actual != expected
        throw Error(name ": expected " expected ", got " actual)
    checks++
}

Stats() {
    global endpoint
    return VocabAnkiRequest(endpoint, "testStats")
}

WaitAuto() {
    global _running, _vocabWindow
    start := A_TickCount
    while IsObject(_vocabWindow.Get("autoCapture", "")) || _running {
        if A_TickCount - start > 8000
            throw Error("Mock provider request timed out.")
        Sleep(20)
    }
    if _vocabWindow.Get("pending", false)
        throw Error("Structured provider failed: " _vocabWindow["status"].Text)
}

CaptureChrome(expression, invalid := false) {
    global sentence, _vocabChromeBridge
    start := InStr(sentence, expression, true) - 1
    data := VocabJson(Map("type", "mine", "sentence", sentence, "expression", expression,
        "start", start, "end", start + StrLen(expression) + (invalid ? 1 : 0)))
    payload := Buffer(StrPut(data, "UTF-16") * 2, 0)
    StrPut(data, payload, "UTF-16")
    copy := Buffer(3 * A_PtrSize, 0)
    NumPut("UPtr", 0x56434D31, copy, 0)
    NumPut("UInt", payload.Size, copy, A_PtrSize)
    NumPut("Ptr", payload.Ptr, copy, 2*A_PtrSize)
    return VocabChromeCopyData(0, copy.Ptr, 0x4A, _vocabChromeBridge.Hwnd)
}

SavePreference(enabled) {
    global _vocabState, _vocabWindow, _vocabModal
    state := _vocabState
    g := Gui("+Owner" _vocabWindow["gui"].Hwnd, "Disposable settings test")
    target := g.AddEdit("xm w480", state["target"])
    translation := g.AddEdit("xm w480", state["translation"])
    option := VocabAddAutoGenerateOption(g, state)
    Check("checkbox reflects saved value", option.Value, VocabAutoGenerateEnabled(state))
    option.Value := enabled
    data := Map("gui", g, "target", target, "translation", translation,
        "autoGenerate", option, "autoCorrectSource", VocabAddAutoCorrectOption(g, state), "notice", g.AddText("xm w480", ""), "loaded", false)
    _vocabModal := g
    _vocabWindow["gui"].Opt("+Disabled")
    VocabSaveSettings(data, state)
    Check("settings saved and closed", IsObject(_vocabModal), false)
}
