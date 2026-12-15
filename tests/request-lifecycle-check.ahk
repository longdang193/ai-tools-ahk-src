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

if (A_Args.Length < 2)
    ExitApp(2)
port := Integer(A_Args[1])
scenario := A_Args[2]
testId := A_TickCount "-" DllCall("GetCurrentProcessId", "UInt")
SETTINGS_FILE := A_ScriptDir "\request-lifecycle-check-" testId ".ini"
DEBUG_LOG_FILE := A_ScriptDir "\request-lifecycle-check-" testId ".log"
RESULT_FILE := A_ScriptDir "\request-lifecycle-check-" testId ".result"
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
SLEEP_BEFORE_RESTORE := 100
TOOLTIP_CLEAR_DELAY := 1000
WAIT_TOOLTIP_UPDATE_INTERVAL := 500
MSGBOX_ERROR := 16
_activeWin := 12345
_displayResponse := false
_debug := true
if FileExist(SETTINGS_FILE)
    FileDelete(SETTINGS_FILE)
if FileExist(DEBUG_LOG_FILE)
    FileDelete(DEBUG_LOG_FILE)
if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)
clipboardSnapshot := ClipboardAll()
testExitCode := 0

try {
    ini := "[settings]`ndefault_api_key=local-test-key`ndebug=true`nmax_retries=1`nretry_initial_delay=100`nretry_max_delay=100`nrequest_deadline=8000`ntimeout=5`nconnect_timeout=1`nsend_timeout=1`n"
    ini .= "[local_test_mode]`nendpoint=http://127.0.0.1:" port "/generate`nmodel=local-test`nmax_tokens=50`ntemperature=0.1`ntop_p=1`napi_key=local-test-key`n"
    ini .= "[local_test_prompt]`nreplace_selected=true`nresponse_type=popup`nresponse_start=::`nresponse_end=!!`n"
    FileAppend(ini, SETTINGS_FILE)
    A_Clipboard := "__request_lifecycle_clipboard_sentinel__"
    _requestMetrics := Map("totalStart", A_TickCount, "input_ms", 0, "review_ms", 0, "prepare_ms", 0, "api_ms", 0, "parse_ms", 0, "render_ms", 0, "cleanup_ms", 0, "retries", 0, "outcome", "completed", "finished", false)
    _running := true
    _startTime := A_TickCount - 3000000
    CallAPI("local_test_mode", "local_test_prompt", "safe test prompt: ", "safe test input plus API context", "", "original source", "reviewed source", Map("hwnd", 12345, "pid", 0, "class", "", "controlHwnd", 0))
    if (A_TickCount - _startTime > 1000)
        throw Error("response wait tooltip reused an old selection timestamp")
    if (_activeRequestContext["targetHwnd"] != 12345 || !_activeRequestContext["showPopup"] || _activeRequestContext["replaceSelected"] != "true")
        throw Error("request did not capture its target and output settings")
    if (_activeRequestContext["originalSource"] != "original source" || _activeRequestContext["outputSource"] != "reviewed source" || _activeRequestContext["apiInput"] != "safe test input plus API context")
        throw Error("request did not keep source, review output, and API context separate")
    if (_activeRequestContext["responseStart"] != "::" || _activeRequestContext["responseEnd"] != "!!")
        throw Error("request did not capture append formatting settings")
    _activeWin := 0
    _displayResponse := false
    _settingsCache["local_test_prompt.response_type"] := "paste"
    _settingsCache["local_test_prompt.replace_selected"] := "false"
    _settingsCache["local_test_prompt.response_start"] := "changed"
    _settingsCache["local_test_prompt.response_end"] := "changed"
    if (scenario == "cancel")
        SetTimer(CancelActiveRequest, -500)

    deadline := A_TickCount + 10000
    while (_running && A_TickCount < deadline)
        Sleep 25
    if _running {
        CancelActiveRequest()
        throw Error("request did not reach a terminal state")
    }

    logContents := FileRead(DEBUG_LOG_FILE)
    for _, sensitiveMarker in ["local-test-key", "safe test prompt", "safe test input", "reviewed source"] {
        if InStr(logContents, sensitiveMarker)
            throw Error("request telemetry contains sensitive content")
    }
    if (scenario == "retry") {
        if !InStr(logContents, "outcome=completed") || !InStr(logContents, "retries=1")
            throw Error("429 retry did not complete exactly once")
        if !InStr(logContents, "cleanup_ms=") || !InStr(logContents, "total_ms=")
            throw Error("terminal request metrics did not include cleanup and total duration")
        if (A_Clipboard != "__request_lifecycle_clipboard_sentinel__")
            throw Error("popup response changed the clipboard")
        if WinExist("Response")
            WinClose("Response")
    } else if (scenario == "cancel") {
        if !InStr(logContents, "outcome=cancelled")
            throw Error("cancellation did not finalize once")
    } else {
        throw Error("unknown scenario")
    }
} catch as e {
    failureDetails := FileExist(DEBUG_LOG_FILE) ? FileRead(DEBUG_LOG_FILE) : "<request metrics log missing>"
    FileAppend("FAIL: " e.Message " (line " e.Line ")`n" failureDetails, RESULT_FILE)
    testExitCode := 1
    A_Clipboard := clipboardSnapshot
} finally {
    A_Clipboard := clipboardSnapshot
    if FileExist(SETTINGS_FILE)
        FileDelete(SETTINGS_FILE)
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
}

ExitApp(testExitCode)
