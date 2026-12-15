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

testId := A_TickCount "-" DllCall("GetCurrentProcessId", "UInt")
SETTINGS_FILE := A_ScriptDir "\menu-request-timing-" testId ".ini"
DEBUG_LOG_FILE := A_ScriptDir "\menu-request-timing-" testId ".log"
SERVER_SCRIPT := A_ScriptDir "\menu-request-timing-server-" testId ".js"
SERVER_PORT_FILE := A_ScriptDir "\menu-request-timing-port-" testId ".txt"
RESULT_FILE := A_ScriptDir "\menu-request-timing-check.result"

RESPONSE_WINDOW_WIDTH := 800
RESPONSE_WINDOW_HEIGHT := 480
RESPONSE_BUTTON_WIDTH := 80
RESPONSE_BUTTON_OFFSET := 40
RESPONSE_GUI_MARGIN_RIGHT := 30
RESPONSE_GUI_MARGIN_BOTTOM := 55
DEFAULT_MAX_TOKENS := 100
DEFAULT_TEMPERATURE := 0.7
DEFAULT_TOP_P := 1.0
DEFAULT_API_TIMEOUT := 5
DEFAULT_CONNECT_TIMEOUT := 1
DEFAULT_SEND_TIMEOUT := 1
HTTP_RESOLVE_TIMEOUT := 1000
WINDOW_ACTIVATION_TIMEOUT := 1
CLIPBOARD_WAIT_SHORT := 0.2
CLIPBOARD_WAIT_LONG := 0.5
SLEEP_AFTER_SELECTION := 10
SLEEP_AFTER_CLIPBOARD := 10
SLEEP_BEFORE_RESTORE := 50
TOOLTIP_CLEAR_DELAY := 1000
WAIT_TOOLTIP_UPDATE_INTERVAL := 500
SETTINGS_CHECK_INTERVAL := 30000
TRAY_TIP_DURATION := 1000
MIN_TEXT_LENGTH := 1
MAX_TEXT_LENGTH := 16000
MSGBOX_ERROR := 16

_activeWin := 0
_displayResponse := false
_debug := true
serverPid := 0
clipboardSnapshot := ClipboardAll()

CleanupTestFiles() {
    global SETTINGS_FILE, DEBUG_LOG_FILE, SERVER_SCRIPT, SERVER_PORT_FILE, serverPid
    if (serverPid) {
        try ProcessClose(serverPid)
        serverPid := 0
    }
    for _, path in [SETTINGS_FILE, DEBUG_LOG_FILE, SERVER_SCRIPT, SERVER_PORT_FILE] {
        if FileExist(path) {
            try FileDelete(path)
        }
    }
}

CleanupTestFiles()
if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)

try {
    port := StartMockHttpServer()
    WriteIniFile(port, "v1")
    _reloadHooks := Map("trayTip", (t, m) => "", "notify", (m, t := "", o := "", e := false) => "")
    InitConfig()
    InitPopupMenu()

    ; 1. Ordinary app skips pre-menu capture, records small menu_open_ms, and preserves existing menu dispatch
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    ordinaryState := Map("captureCalls", 0, "menuOpened", false)
    ordinaryHooks := Map(
        "getTargetWindow", (*) => 11111,
        "getProcessName", (hwnd) => "notepad.exe",
        "captureSelection", (hwnd, waitSec) => (ordinaryState["captureCalls"] += 1, Map("ok", true, "text", "unexpected")),
        "showMenu", (*) => VerifyOrdinaryOpenMenu(ordinaryState)
    )
    CheckEqual("ordinary menu hotkey succeeds", ExecutePopupMenuHotkey(ordinaryHooks), true)
    CheckEqual("ordinary menu opened", ordinaryState["menuOpened"], true)
    CheckEqual("ordinary app skips pre-menu capture", ordinaryState["captureCalls"], 0)
    CheckEqual("ordinary menu clears popup open flag", _popupMenuOpen, false)
    CheckEqual("ordinary menu leaves pending selection unset", _pendingSelectionReady, false)
    CheckEqual("ordinary menu recorded separate menu-open metrics", IsObject(_lastMenuOpenMetrics), true)
    CheckEqual("ordinary menu metrics mark captureBeforeMenu false", _lastMenuOpenMetrics["captureBeforeMenu"], false)
    CheckEqual("ordinary menu metrics record zero captureMs", _lastMenuOpenMetrics["captureMs"], 0)
    CheckEqual("ordinary menu open latency stays below clipboard wait", _lastMenuOpenMetrics["menuOpenMs"] < 50, true)
    ordinaryLog := FileRead(DEBUG_LOG_FILE)
    CheckEqual("ordinary menu logs metadata-only menu_open_metrics", InStr(ordinaryLog, "menu_open_metrics outcome=shown capture_before_menu=0") > 0, true)
    CheckEqual("ordinary menu log records capture_ms=0", ExtractLineMetric(ordinaryLog, "menu_open_metrics", "capture_ms"), 0)

    ; Verify ordinary dispatch behavior when prompt is chosen without pre-capture
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    deferredState := Map("captureCalls", 0, "targetHwnd", 0)
    ordinaryMenuDispatchHooks := Map(
        "getTargetWindow", (*) => 11112,
        "getProcessName", (hwnd) => "notepad.exe",
        "captureSelection", (hwnd, waitSec) => RecordDeferredCapture(deferredState, hwnd),
        "showMenu", (*) => DispatchPromptMenuSelection("prompt_plain")
    )
    routingNotifications := []
    _outputRoutingHooks := Map("notify", (msg, t := "", o := "") => routingNotifications.Push(msg))
    ExecutePopupMenuHotkey(ordinaryMenuDispatchHooks)
    CheckEqual("deferred capture occurs only after prompt choice", deferredState["captureCalls"], 1)
    CheckEqual("deferred capture uses invocation target", deferredState["targetHwnd"], 11112)
    CheckEqual("ordinary dispatch reached PromptHandler input path", routingNotifications.Length, 1)
    CheckEqual("deferred target change blocks request dispatch", InStr(FileRead(DEBUG_LOG_FILE), "request_metrics outcome=input_error") > 0, true)
    CheckEqual("deferred capture clears target context after menu", _pendingTargetHwnd, 0)
    ordinaryDispatchLog := FileRead(DEBUG_LOG_FILE)
    CheckEqual("ordinary dispatch records menu_open_metrics separately from request_metrics", InStr(ordinaryDispatchLog, "menu_open_metrics") > 0 && InStr(ordinaryDispatchLog, "request_metrics") > 0, true)
    CheckEqual("ordinary dispatch menu_open_ms remains separate from request input_ms", ExtractLineMetric(ordinaryDispatchLog, "menu_open_metrics", "menu_open_ms") < 50, true)
    _outputRoutingHooks := ""

    ; A zero invocation HWND is pending state, not permission to reacquire the foreground.
    missingTargetState := Map("captureSelectionCalls", 0, "captureExistingCalls", 0, "apiCalls", 0)
    _captureExistingSelectionHook := Map("captureExistingSelection", (targetHwnd, waitSec, targetContext) => RecordUnexpectedExistingCapture(missingTargetState, targetHwnd))
    _apiDispatchHook := Map("callApi", (*) => (missingTargetState["apiCalls"] += 1))
    routingNotifications := []
    _outputRoutingHooks := Map("notify", (msg, t := "", o := "") => routingNotifications.Push(msg))
    missingTargetHooks := Map(
        "getTargetWindow", (*) => 0,
        "getProcessName", (hwnd) => "",
        "captureSelection", (hwnd, waitSec) => (missingTargetState["captureSelectionCalls"] += 1, Map("ok", true, "text", "wrong target")),
        "showMenu", (*) => DispatchPromptMenuSelection("prompt_plain")
    )
    ExecutePopupMenuHotkey(missingTargetHooks)
    CheckEqual("zero invocation target never calls deferred capture hook", missingTargetState["captureSelectionCalls"], 0)
    CheckEqual("zero invocation target never falls through to CaptureExistingSelection", missingTargetState["captureExistingCalls"], 0)
    CheckEqual("zero invocation target never dispatches API request", missingTargetState["apiCalls"], 0)
    CheckEqual("zero invocation target reports missing target", InStr(routingNotifications[routingNotifications.Length], "No active target window found") > 0, true)
    CheckEqual("zero invocation sentinel is cleared after menu", _pendingInvocationActive, false)
    _captureExistingSelectionHook := ""
    _apiDispatchHook := ""
    _outputRoutingHooks := ""

    ; 2. Windows Terminal captures before menu with _captureActive guard, defers reload, and preserves timing & targetContext
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    genBeforeCapture := GetConfigGeneration()
    WriteIniFile(port, "v2")

    capturedTarget := Map("hwnd", 424242, "pid", 999, "class", "CASCADIA_HOSTING_WINDOW_CLASS", "controlHwnd", 424243)
    wtState := Map(
        "captureSawGuard", false,
        "captureReloadDeferred", false,
        "menuSawCaptureCleared", false,
        "menuSawReloadDeferred", false,
        "reentrantBlocked", false,
        "reentrantBusyMessages", [],
        "menuCaptureCalls", 0
    )

    wtHooks := Map(
        "getTargetWindow", (*) => 424242,
        "getProcessName", (hwnd) => "WindowsTerminal.exe",
        "captureSelection", (hwnd, waitSec) => RunSimulatedTerminalCapture(hwnd, waitSec, capturedTarget, wtState),
        "showMenu", (*) => RunSimulatedTerminalMenuDispatch(wtState, wtHooks),
        "busyNotify", (msg) => wtState["reentrantBusyMessages"].Push(msg)
    )

    _outputRoutingHooks := Map(
        "createViewer", (text) => Map("mockGui", true),
        "notify", (msg, t := "", o := "") => ""
    )
    CheckEqual("Windows Terminal menu hotkey succeeds", ExecutePopupMenuHotkey(wtHooks), true)
    CheckEqual("capture set _captureActive during capture", wtState["captureSawGuard"], true)
    CheckEqual("reload deferred during capture", wtState["captureReloadDeferred"], true)
    CheckEqual("capture cleared _captureActive before menu", wtState["menuSawCaptureCleared"], true)
    CheckEqual("reload remained deferred while menu was open", wtState["menuSawReloadDeferred"], true)
    CheckEqual("reentrant menu hotkey was blocked", wtState["reentrantBlocked"], true)
    CheckEqual("reentrant call did not duplicate capture", wtState["menuCaptureCalls"], 1)
    CheckEqual("reentrant call emitted busy notification", wtState["reentrantBusyMessages"].Length, 1)
    CheckEqual("captured target context passed to request", IsObject(_activeRequestContext) && _activeRequestContext["targetContext"]["hwnd"] == 424242 && _activeRequestContext["targetContext"]["controlHwnd"] == 424243, true)
    CheckEqual("wait tooltip timer started at API dispatch", (A_TickCount - _startTime) < 250, true)
    CheckEqual("reload remains deferred while async request is active", GetConfigGeneration(), genBeforeCapture)

    WaitForTestRequest()
    Sleep 80
    CheckEqual("deferred reload applied after async request settled", GetConfigGeneration() > genBeforeCapture, true)
    CheckEqual("new config generation loaded", GetSetting("prompt_plain", "response_start", ""), "v2:")

    logText := FileRead(DEBUG_LOG_FILE)
    inputMs := ExtractLineMetric(logText, "request_metrics", "input_ms")
    totalMs := ExtractLineMetric(logText, "request_metrics", "total_ms")
    apiMs := ExtractLineMetric(logText, "request_metrics", "api_ms")
    menuOpenMs := ExtractLineMetric(logText, "menu_open_metrics", "menu_open_ms")
    menuCaptureMs := ExtractLineMetric(logText, "menu_open_metrics", "capture_ms")
    CheckEqual("Windows Terminal logs menu_open_metrics with capture_before_menu=1", InStr(logText, "menu_open_metrics outcome=shown capture_before_menu=1") > 0, true)
    CheckEqual("Windows Terminal menu_open_ms includes pre-menu preparation", menuOpenMs >= 50, true)
    CheckEqual("Windows Terminal menu_open_ms excludes post-open menu dwell time", menuOpenMs < 150, true)
    CheckEqual("Windows Terminal menu_open_metrics records capture_ms separately", menuCaptureMs, 47)
    CheckEqual("reentrant call did not overwrite menu-open metrics", _lastMenuOpenMetrics["menuOpenMs"], menuOpenMs)
    CheckEqual("menu-open metrics contain no selected text or prompt or credentials", !InStr(logText, "terminal selected text") && !InStr(logText, "PlainPrompt") && !InStr(logText, "local-test-key"), true)
    CheckEqual("early capture input_ms preserved (not overwritten to 0)", inputMs, 47)
    CheckEqual("total_ms starts at early capture startedAt (includes capture + menu wait)", totalMs >= 200, true)
    CheckEqual("api_ms excludes early capture and menu wait", apiMs < totalMs - 100, true)
    _outputRoutingHooks := ""

    ; 3. Failed early capture preserves reason and input_ms in PromptHandler metrics
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    routingNotifications := []
    _outputRoutingHooks := Map("notify", (msg, t := "", o := "") => routingNotifications.Push(msg))
    failedCapture := Map(
        "ok", false,
        "text", "",
        "targetContext", Map("hwnd", 515151, "pid", 888, "class", "CASCADIA_HOSTING_WINDOW_CLASS", "controlHwnd", 0),
        "startedAt", A_TickCount - 140,
        "elapsedMs", 37,
        "reason", "target_changed"
    )
    PromptHandler("prompt_plain", false, failedCapture, failedCapture["targetContext"])
    CheckEqual("failed capture reports reason to user", InStr(routingNotifications[1], "changed") > 0, true)
    CheckEqual("failed capture clears _running", _running, false)
    failLog := FileRead(DEBUG_LOG_FILE)
    CheckEqual("failed capture logs input_error outcome", InStr(failLog, "outcome=input_error") > 0, true)
    CheckEqual("failed capture preserves input_ms", ExtractMetric(failLog, "input_ms"), 37)
    CheckEqual("failed capture preserves totalStart", ExtractMetric(failLog, "total_ms") >= 140, true)
    _outputRoutingHooks := ""

    ; 4. Menu cancel/close clears pending capture context and fires deferred reload
    genBeforeCancel := GetConfigGeneration()
    WriteIniFile(port, "v3")
    _lastInputAcquisitionMs := 999
    _lastInputAcquisitionStart := 123456
    _activeTargetContext := Map("hwnd", 1)
    cancelHooks := Map(
        "getTargetWindow", (*) => 626262,
        "getProcessName", (hwnd) => "WindowsTerminal.exe",
        "captureSelection", (hwnd, waitSec) => Map(
            "ok", true,
            "text", "cancelled terminal text",
            "targetContext", Map("hwnd", 626262, "pid", 111, "class", "CASCADIA_HOSTING_WINDOW_CLASS", "controlHwnd", 626263),
            "startedAt", A_TickCount - 30,
            "elapsedMs", 30,
            "reason", ""
        ),
        "showMenu", (*) => (
            RequestSettingsReload("manual"),
            CheckEqual("reload deferred during cancelable menu", GetConfigGeneration(), genBeforeCancel)
        )
    )
    ExecutePopupMenuHotkey(cancelHooks)
    Sleep 80
    CheckEqual("cancel clears _pendingSelection", _pendingSelection, "")
    CheckEqual("cancel clears _pendingSelectionReady", _pendingSelectionReady, false)
    CheckEqual("cancel clears _lastInputAcquisitionMs", _lastInputAcquisitionMs, 0)
    CheckEqual("cancel clears _lastInputAcquisitionStart", _lastInputAcquisitionStart, 0)
    CheckEqual("cancel clears _activeTargetContext", _activeTargetContext, "")
    CheckEqual("cancel clears _popupMenuOpen", _popupMenuOpen, false)
    CheckEqual("cancel applies deferred reload", GetConfigGeneration() > genBeforeCancel, true)

    ; 5. Exception during capture releases _captureActive and triggers deferred reload
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    genBeforeErr := GetConfigGeneration()
    WriteIniFile(port, "v4")
    errHooks := Map(
        "getTargetWindow", (*) => 727272,
        "getProcessName", (hwnd) => "WindowsTerminal.exe",
        "captureSelection", (hwnd, waitSec) => ThrowSimulatedCaptureError()
    )
    threw := false
    try {
        ExecutePopupMenuHotkey(errHooks)
    } catch {
        threw := true
    }
    Sleep 80
    CheckEqual("capture error propagated after cleanup", threw, true)
    CheckEqual("capture error releases _captureActive", _captureActive, false)
    CheckEqual("capture error leaves _popupMenuOpen false", _popupMenuOpen, false)
    CheckEqual("capture error leaves _pendingSelectionReady false", _pendingSelectionReady, false)
    CheckEqual("capture error triggers deferred reload", GetConfigGeneration() > genBeforeErr, true)
    CheckEqual("capture error logs menu_open_metrics outcome=capture_error", InStr(FileRead(DEBUG_LOG_FILE), "menu_open_metrics outcome=capture_error capture_before_menu=1") > 0, true)

    ; 6. Busy guards prevent reentrant capture during _running or _captureActive
    busyState := Map("count", 0, "captureCalls", 0)
    busyTestHooks := Map(
        "getTargetWindow", (*) => 818181,
        "getProcessName", (hwnd) => "WindowsTerminal.exe",
        "captureSelection", (hwnd, waitSec) => (busyState["captureCalls"] += 1, Map("ok", true, "text", "nope")),
        "busyNotify", (msg) => (busyState["count"] += 1)
    )
    _pendingSelection := "keep-me"
    _pendingSelectionReady := true
    _running := true
    CheckEqual("hotkey blocked while _running", ExecutePopupMenuHotkey(busyTestHooks), false)
    _running := false
    _captureActive := true
    CheckEqual("hotkey blocked while _captureActive", ExecutePopupMenuHotkey(busyTestHooks), false)
    _captureActive := false
    CheckEqual("busy invocations never captured", busyState["captureCalls"], 0)
    CheckEqual("busy invocations notified twice", busyState["count"], 2)
    CheckEqual("busy invocations kept pending selection intact", _pendingSelection, "keep-me")
    CheckEqual("busy invocations kept pending ready flag intact", _pendingSelectionReady, true)
    _pendingSelection := ""
    _pendingSelectionReady := false

    ; 7. String capturedInput (e.g. SelectText path) preserves _lastInputAcquisitionMs
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    _lastInputAcquisitionStart := A_TickCount - 160
    _lastInputAcquisitionMs := 55
    _activeTargetContext := Map("hwnd", 919191, "pid", 1, "class", "Edit", "controlHwnd", 0)
    _outputRoutingHooks := Map("createViewer", (text) => Map("mockGui", true), "notify", (m, t := "", o := "") => "")
    PromptHandler("prompt_plain", false, "select text result")
    WaitForTestRequest()
    strLog := FileRead(DEBUG_LOG_FILE)
    CheckEqual("string capturedInput preserves input_ms", ExtractMetric(strLog, "input_ms"), 55)
    CheckEqual("string capturedInput preserves totalStart", ExtractMetric(strLog, "total_ms") >= 160, true)
    _outputRoutingHooks := ""
} catch as e {
    FileAppend("FAIL: " e.Message " (line " e.Line ")`n", RESULT_FILE)
    A_Clipboard := clipboardSnapshot
    CleanupTestFiles()
    ExitApp(1)
} finally {
    _outputRoutingHooks := ""
    _reloadHooks := ""
    A_Clipboard := clipboardSnapshot
    CleanupTestFiles()
}

ExitApp(0)

VerifyOrdinaryOpenMenu(state) {
    global _captureActive, _popupMenuOpen, _pendingSelectionReady
    state["menuOpened"] := true
    CheckEqual("ordinary menu did not set _captureActive", _captureActive, false)
    CheckEqual("ordinary menu sets _popupMenuOpen", _popupMenuOpen, true)
    CheckEqual("ordinary menu has no pre-captured selection", _pendingSelectionReady, false)
    CheckEqual("ordinary menu has 0 capture calls", state["captureCalls"], 0)
}

RecordDeferredCapture(state, hwnd) {
    state["captureCalls"] += 1
    state["targetHwnd"] := hwnd
    return Map("ok", false, "text", "", "targetContext", Map("hwnd", hwnd), "reason", "target_changed")
}

RecordUnexpectedExistingCapture(state, hwnd) {
    state["captureExistingCalls"] += 1
    return Map("ok", false, "text", "", "targetContext", Map("hwnd", hwnd), "reason", "missing_target")
}

RunSimulatedTerminalCapture(hwnd, waitSec, targetCtx, state) {
    global _captureActive
    state["menuCaptureCalls"] += 1
    state["captureSawGuard"] := _captureActive
    gen := GetConfigGeneration()
    RequestSettingsReload("manual")
    state["captureReloadDeferred"] := (GetConfigGeneration() == gen)
    Sleep 60
    return Map(
        "ok", true,
        "text", "terminal selected text",
        "ownerVerified", true,
        "targetContext", targetCtx,
        "startedAt", A_TickCount - 120,
        "elapsedMs", 47,
        "reason", ""
    )
}

RunSimulatedTerminalMenuDispatch(state, hooks) {
    global _captureActive, _popupMenuOpen, _pendingSelectionReady, _lastMenuOpenMetrics
    state["menuSawCaptureCleared"] := !_captureActive && _popupMenuOpen && _pendingSelectionReady
    CheckEqual("menu_open_metrics recorded before ShowMenu runs", IsObject(_lastMenuOpenMetrics) && _lastMenuOpenMetrics["captureBeforeMenu"], true)
    beforeReentrant := _lastMenuOpenMetrics["menuOpenMs"]
    gen := GetConfigGeneration()
    RequestSettingsReload("manual")
    state["menuSawReloadDeferred"] := (GetConfigGeneration() == gen)
    state["reentrantBlocked"] := !ExecutePopupMenuHotkey(hooks)
    CheckEqual("reentrant call preserved existing menu-open metric", _lastMenuOpenMetrics["menuOpenMs"], beforeReentrant)
    Sleep 90
    DispatchPromptMenuSelection("prompt_plain")
}

ThrowSimulatedCaptureError() {
    RequestSettingsReload("manual")
    throw Error("simulated capture failure")
}

ExtractLineMetric(logText, prefix, key) {
    loop parse logText, "`n", "`r" {
        if InStr(A_LoopField, prefix) && RegExMatch(A_LoopField, "\b" key "=(\d+)", &m)
            return Integer(m[1])
    }
    throw Error("Missing " prefix " metric " key " in log: " logText)
}

ExtractMetric(logText, key) {
    if !RegExMatch(logText, "\b" key "=(\d+)", &m)
        throw Error("Missing metric " key " in log: " logText)
    return Integer(m[1])
}

WaitForTestRequest() {
    global _running
    deadline := A_TickCount + 8000
    while (_running && A_TickCount < deadline)
        Sleep 20
    if _running {
        CancelActiveRequest()
        throw Error("async test request did not reach a terminal state")
    }
}

StartMockHttpServer() {
    global SERVER_SCRIPT, SERVER_PORT_FILE, serverPid
    js := ""
    js .= "const fs = require('fs');`n"
    js .= "const http = require('http');`n"
    js .= "const portFile = process.argv[2];`n"
    js .= "const server = http.createServer((req, res) => {`n"
    js .= "  let body = '';`n"
    js .= "  req.on('data', chunk => body += chunk);`n"
    js .= "  req.on('end', () => {`n"
    js .= "    setTimeout(() => {`n"
    js .= "      res.writeHead(200, { 'Content-Type': 'application/json' });`n"
    js .= "      res.end(JSON.stringify({ choices: [{ message: { content: 'mock ok' } }] }));`n"
    js .= "    }, 40);`n"
    js .= "  });`n"
    js .= "});`n"
    js .= "server.listen(0, '127.0.0.1', () => {`n"
    js .= "  fs.writeFileSync(portFile, String(server.address().port));`n"
    js .= "});`n"
    FileAppend(js, SERVER_SCRIPT, "UTF-8-RAW")
    Run('node "' SERVER_SCRIPT '" "' SERVER_PORT_FILE '"', , "Hide", &pid)
    serverPid := pid
    deadline := A_TickCount + 5000
    while (!FileExist(SERVER_PORT_FILE) && A_TickCount < deadline)
        Sleep 25
    if !FileExist(SERVER_PORT_FILE)
        throw Error("Mock HTTP server did not report a listening port")
    return Integer(Trim(FileRead(SERVER_PORT_FILE), " `t`r`n"))
}

WriteIniFile(port, tag) {
    global SETTINGS_FILE
    if FileExist(SETTINGS_FILE)
        FileDelete(SETTINGS_FILE)
    ini := "[settings]`ndefault_mode=local_test_mode`ndefault_api_key=local-test-key`ndebug=true`nreload_on_change=false`nconfirm_before_send=false`nmax_retries=0`nrequest_deadline=8000`ntimeout=5`nconnect_timeout=1`nsend_timeout=1`n"
    ini .= "[local_test_mode]`nendpoint=http://127.0.0.1:" port "/generate`nmodel=local-test`nmax_tokens=50`ntemperature=0.1`ntop_p=1`napi_key=local-test-key`n"
    ini .= "[popup_menu]`nprompt_plain`n"
    ini .= "[prompt_plain]`nprompt=PlainPrompt: `nmenu_text=Plain`nresponse_type=popup`nreplace_selected=true`nresponse_start=" tag ":`n"
    FileAppend(ini, SETTINGS_FILE, "UTF-8-RAW")
}

CheckEqual(name, actual, expected) {
    if (actual != expected)
        throw Error(name " expected [" expected "] got [" actual "]")
}
