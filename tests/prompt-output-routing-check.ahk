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

SETTINGS_FILE := A_Temp "\ai-tools-output-routing-" A_TickCount ".ini"
DEBUG_LOG_FILE := A_Temp "\ai-tools-output-routing-" A_TickCount ".log"
SERVER_SCRIPT := A_Temp "\ai-tools-output-routing-server-" A_TickCount ".js"
SERVER_PORT_FILE := A_Temp "\ai-tools-output-routing-port-" A_TickCount ".txt"
SERVER_COUNT_FILE := SERVER_PORT_FILE ".count"
RESULT_FILE := A_ScriptDir "\prompt-output-routing-check.result"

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
SLEEP_BEFORE_RESTORE := 50
TOOLTIP_CLEAR_DELAY := 1000
WAIT_TOOLTIP_UPDATE_INTERVAL := 500
MSGBOX_ERROR := 16

_activeWin := 12345
_displayResponse := false
_debug := true
serverPid := 0
clipboardSnapshot := ClipboardAll()

CleanupFiles() {
    global SETTINGS_FILE, DEBUG_LOG_FILE, SERVER_SCRIPT, SERVER_PORT_FILE, SERVER_COUNT_FILE, serverPid
    if (serverPid) {
        try ProcessClose(serverPid)
        serverPid := 0
    }
    for _, path in [SETTINGS_FILE, DEBUG_LOG_FILE, SERVER_SCRIPT, SERVER_PORT_FILE, SERVER_COUNT_FILE] {
        if FileExist(path) {
            try FileDelete(path)
        }
    }
}

CleanupFiles()
if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)

try {
    port := A_Args.Length >= 1 ? Integer(A_Args[1]) : StartMockHttpServer()

    ; 1. Explicit popup routing with global display disabled
    WriteBaseIni(port)
    _displayResponse := false
    _activeWin := 22222
    probe := ResetRoutingProbe()
    A_Clipboard := "__routing_sentinel_1__"
    StartTestRequest("local_test_mode", "prompt_explicit", "ExplicitPrompt: ", "SourceText", "", probe)
    CheckEqual("explicit context captures explicitPopup", _activeRequestContext["explicitPopup"], true)
    CheckEqual("explicit context captures showPopup", _activeRequestContext["showPopup"], true)
    WaitForTestRequest()
    CheckEqual("explicit popup renders viewer", probe["viewerCalls"].Length, 1)
    CheckEqual("explicit popup passes explicitPopup=true to viewer", probe["viewerCalls"][1], "explicit reply")
    CheckEqual("explicit popup does not paste", probe["pasteCalls"].Length, 0)
    CheckEqual("explicit popup leaves clipboard untouched", A_Clipboard, "__routing_sentinel_1__")

    ; 2a. Plain prompt with global display disabled routes to paste
    WriteBaseIni(port)
    _displayResponse := false
    _activeWin := 22223
    probe := ResetRoutingProbe()
    StartTestRequest("local_test_mode", "prompt_plain", "PlainPrompt: ", "SourceText", "", probe)
    CheckEqual("plain disabled context explicitPopup=false", _activeRequestContext["explicitPopup"], false)
    CheckEqual("plain disabled context showPopup=false", _activeRequestContext["showPopup"], false)
    WaitForTestRequest()
    CheckEqual("plain disabled routes to paste", probe["pasteCalls"].Length, 1)
    CheckEqual("plain disabled pastes to captured hwnd", probe["pasteCalls"][1]["hwnd"], 22223)
    CheckEqual("plain disabled does not open viewer", probe["viewerCalls"].Length, 0)

    ; 2b. Plain prompt with global display enabled routes to viewer
    WriteBaseIni(port)
    _displayResponse := true
    _activeWin := 22224
    probe := ResetRoutingProbe()
    StartTestRequest("local_test_mode", "prompt_plain", "PlainPrompt: ", "SourceText", "", probe)
    CheckEqual("global popup context explicitPopup=false", _activeRequestContext["explicitPopup"], false)
    CheckEqual("global popup context showPopup=true", _activeRequestContext["showPopup"], true)
    WaitForTestRequest()
    CheckEqual("global popup renders viewer", probe["viewerCalls"].Length, 1)
    CheckEqual("global popup does not paste", probe["pasteCalls"].Length, 0)

    ; 3. Each German submenu prompt explicitly routes to a response-only popup for both global preferences
    WriteDefaultTemplateTestIni(port)
    germanPromptNames := ["prompt_german_natural", "prompt_german_b1_b2", "prompt_german_b2_c1", "prompt_german_writing_b1_b2", "prompt_german_writing_b2_c1"]
    for _, promptName in germanPromptNames {
        CheckEqual(promptName " is configured for explicit popup", IniRead(SETTINGS_FILE, promptName, "response_type", ""), "popup")
        CheckEqual(promptName " is configured for response-only output", IniRead(SETTINGS_FILE, promptName, "replace_selected", ""), "true")
        CheckEqual(promptName " has prompt text", StrLen(Trim(IniRead(SETTINGS_FILE, promptName, "prompt", ""))) > 0, true)
    }
    for _, globalPopup in [false, true] {
        _displayResponse := globalPopup
        for index, promptName in germanPromptNames {
            sourceText := "__german_source_" index "__"
            _activeWin := 33300 + index
            probe := ResetRoutingProbe()
            A_Clipboard := "__german_clipboard_" index "__"
            StartTestRequest("mode_chat_completion", promptName, GetSetting(promptName, "prompt"), sourceText, GetSetting(promptName, "prompt_end", ""), probe)
            CheckEqual(promptName " captures explicit popup", _activeRequestContext["explicitPopup"], true)
            CheckEqual(promptName " captures effective popup preference", _activeRequestContext["showPopup"], true)
            WaitForTestRequest()
            CheckEqual(promptName " renders response in viewer", probe["viewerCalls"].Length, 1)
            CheckEqual(promptName " viewer response has no duplicated source prefix", probe["viewerCalls"][1], "plain reply")
            CheckEqual(promptName " never pastes into source window", probe["pasteCalls"].Length, 0)
            CheckEqual(promptName " leaves source clipboard untouched", A_Clipboard, "__german_clipboard_" index "__")
        }
    }

    ; German submenu explicit-popup viewer failure uses clipboard recovery without source paste
    _displayResponse := false
    _activeWin := 33399
    probe := ResetRoutingProbe(true, "German learning viewer failed")
    A_Clipboard := "__german_failure_sentinel__"
    StartTestRequest("mode_chat_completion", "prompt_german_writing_b1_b2", GetSetting("prompt_german_writing_b1_b2", "prompt"), "__german_failure_source__", GetSetting("prompt_german_writing_b1_b2", "prompt_end", ""), probe)
    CheckEqual("German popup failure captures explicit route", _activeRequestContext["explicitPopup"], true)
    WaitForTestRequest()
    CheckEqual("German popup failure does not paste", probe["pasteCalls"].Length, 0)
    CheckEqual("German popup failure recovers response to clipboard", A_Clipboard, "plain reply")
    CheckEqual("German popup failure notifies clipboard recovery", HasMessage(probe["notifications"], "copied to the clipboard"), true)

    ; 4a. In-flight settings change: explicit popup stays explicit popup even if INI flips to paste and viewer fails
    WriteBaseIni(port)
    _displayResponse := false
    _activeWin := 44441
    probe := ResetRoutingProbe(true, "init failure during in-flight explicit test")
    A_Clipboard := "__routing_sentinel_4a__"
    StartTestRequest("local_test_mode", "prompt_explicit", "SlowExplicitPrompt: ", "SourceText", "", probe)
    CheckEqual("4a started with explicitPopup", _activeRequestContext["explicitPopup"], true)
    RewriteIniExplicitToPaste(port)
    ReloadSettingsCache()
    _displayResponse := true
    _displayResponse := false
    _activeWin := 99999
    WaitForTestRequest()
    CheckEqual("4a viewer failure still avoided paste", probe["pasteCalls"].Length, 0)
    CheckEqual("4a viewer failure recovered full response to clipboard", A_Clipboard, "slow explicit reply")
    CheckEqual("4a notified clipboard recovery", HasMessage(probe["notifications"], "copied to the clipboard"), true)

    ; 4b. In-flight settings change: global-only popup keeps global-only fallback even if global disabled and INI gains response_type=popup
    WriteBaseIni(port)
    _displayResponse := true
    _activeWin := 44442
    probe := ResetRoutingProbe(true, "render failure during in-flight global test")
    StartTestRequest("local_test_mode", "prompt_plain", "SlowPrompt: ", "SourceText", "", probe)
    CheckEqual("4b started with explicitPopup=false", _activeRequestContext["explicitPopup"], false)
    CheckEqual("4b started with showPopup=true", _activeRequestContext["showPopup"], true)
    _displayResponse := false
    RewriteIniPlainToPopup(port)
    ReloadSettingsCache()
    _activeWin := 99999
    WaitForTestRequest()
    CheckEqual("4b preserved global fallback paste", probe["pasteCalls"].Length, 1)
    CheckEqual("4b fallback used original target hwnd", probe["pasteCalls"][1]["hwnd"], 44442)
    CheckEqual("4b notified fallback to paste", HasMessage(probe["notifications"], "Falling back to paste"), true)

    ; 4c. In-flight settings change: paste request keeps paste route even if global enabled and INI gains response_type=popup
    WriteBaseIni(port)
    _displayResponse := false
    _activeWin := 44443
    probe := ResetRoutingProbe()
    StartTestRequest("local_test_mode", "prompt_plain", "SlowPrompt: ", "SourceText", "", probe)
    CheckEqual("4c started with showPopup=false", _activeRequestContext["showPopup"], false)
    _displayResponse := true
    RewriteIniPlainToPopup(port)
    ReloadSettingsCache()
    WaitForTestRequest()
    CheckEqual("4c preserved paste route", probe["pasteCalls"].Length, 1)
    CheckEqual("4c did not open viewer", probe["viewerCalls"].Length, 0)

    ; 5a. Explicit popup initialization failure recovers full response to REAL clipboard and does not restore old clipboard
    probe := ResetRoutingProbe(true, "Shell.Explorer ActiveX failed")
    A_Clipboard := "__routing_sentinel_5a__"
    shown := ShowResponseWindow("Complete explicit response`nLine 2", 55551, true, _outputRoutingHooks)
    CheckEqual("5a explicit failure returns false", shown, false)
    CheckEqual("5a never pastes", probe["pasteCalls"].Length, 0)
    CheckEqual("5a copies full response to real clipboard", A_Clipboard, "Complete explicit response`nLine 2")
    CheckEqual("5a notifies clipboard recovery", HasMessage(probe["notifications"], "copied to the clipboard"), true)
    Sleep SLEEP_BEFORE_RESTORE + 100
    CheckEqual("5a no delayed restore overwrote clipboard", A_Clipboard, "Complete explicit response`nLine 2")

    ; 5b. Explicit popup async failure with replace_selected=False copies full combined response and logs outcome
    WriteBaseIni(port)
    _displayResponse := false
    _activeWin := 55552
    probe := ResetRoutingProbe(true, "browser.document.write failed")
    requestsBeforeRenderFailure := GetMockRequestCount()
    A_Clipboard := "__routing_sentinel_5b__"
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    StartTestRequest("local_test_mode", "prompt_explicit_append", "Prompt: ", "OriginalInput", "", probe)
    WaitForTestRequest()
    CheckEqual("5b render failure does not retry transport", GetMockRequestCount() - requestsBeforeRenderFailure, 1)
    CheckEqual("5b never pastes on failure", probe["pasteCalls"].Length, 0)
    CheckEqual("5b copies complete combined response to clipboard", A_Clipboard, "OriginalInput::explicit append reply")
    CheckEqual("5b notifies clipboard recovery", HasMessage(probe["notifications"], "copied to the clipboard"), true)
    CheckEqual("5b logs popup_render_error outcome", InStr(FileRead(DEBUG_LOG_FILE), "outcome=popup_render_error") > 0, true)

    ; 6a. Explicit popup failure + clipboard copy returning false reports recovery failure and never pastes
    probe := ResetRoutingProbe(true, "viewer init failed", "false")
    A_Clipboard := "__routing_sentinel_6a__"
    shown := ShowResponseWindow("Lost response body", 66661, true, _outputRoutingHooks)
    CheckEqual("6a returns false", shown, false)
    CheckEqual("6a never pastes when clipboard fails", probe["pasteCalls"].Length, 0)
    CheckEqual("6a leaves prior clipboard intact", A_Clipboard, "__routing_sentinel_6a__")
    CheckEqual("6a reports clipboard failure", HasMessage(probe["notifications"], "copying the response to the clipboard failed"), true)

    ; 6b. Explicit popup async failure + clipboard copy throwing reports recovery failure and never pastes
    WriteBaseIni(port)
    _displayResponse := false
    _activeWin := 66662
    probe := ResetRoutingProbe(true, "viewer render failed", "throw")
    requestsBeforeRenderFailure := GetMockRequestCount()
    A_Clipboard := "__routing_sentinel_6b__"
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    StartTestRequest("local_test_mode", "prompt_explicit", "ExplicitPrompt: ", "SourceText", "", probe)
    WaitForTestRequest()
    CheckEqual("6b render failure does not retry transport", GetMockRequestCount() - requestsBeforeRenderFailure, 1)
    CheckEqual("6b never pastes when clipboard throws", probe["pasteCalls"].Length, 0)
    CheckEqual("6b reports clipboard failure", HasMessage(probe["notifications"], "copying the response to the clipboard failed"), true)
    CheckEqual("6b logs popup_render_error outcome", InStr(FileRead(DEBUG_LOG_FILE), "outcome=popup_render_error") > 0, true)

    ; 7a. Global-only popup failure preserves fallback paste
    probe := ResetRoutingProbe(true, "viewer write failed")
    shown := ShowResponseWindow("Global fallback text", 77771, false, _outputRoutingHooks)
    CheckEqual("7a returns true when fallback paste succeeds", shown, true)
    CheckEqual("7a calls fallback paste", probe["pasteCalls"].Length, 1)
    CheckEqual("7a pastes to target hwnd", probe["pasteCalls"][1]["hwnd"], 77771)
    CheckEqual("7a pastes full text", probe["pasteCalls"][1]["text"], "Global fallback text")
    CheckEqual("7a shows fallback notification", HasMessage(probe["notifications"], "Falling back to paste"), true)

    ; 7b. Global-only popup failure with real PasteResponseToTarget when target hwnd cannot activate
    probe := ResetRoutingProbe(true, "viewer write failed", "", false)
    A_Clipboard := "__routing_sentinel_7b__"
    shown := ShowResponseWindow("Manual fallback paste text", 0, false, _outputRoutingHooks)
    CheckEqual("7b returns false when target activation fails", shown, false)
    CheckEqual("7b copies to clipboard via PasteResponseToTarget fallback", A_Clipboard, "Manual fallback paste text")
    CheckEqual("7b notifies viewer fallback and target activation failure", probe["notifications"].Length, 2)
    CheckEqual("7b second notice is manual paste fallback", HasMessage(probe["notifications"], "Unable to activate the target window"), true)
} catch as e {
    FileAppend("FAIL: " e.Message "`n", RESULT_FILE)
    _outputRoutingHooks := ""
    A_Clipboard := clipboardSnapshot
    CleanupFiles()
    ExitApp(1)
} finally {
    _outputRoutingHooks := ""
    A_Clipboard := clipboardSnapshot
    CleanupFiles()
}

ExitApp(0)

StartMockHttpServer() {
    global SERVER_SCRIPT, SERVER_PORT_FILE, SERVER_COUNT_FILE, serverPid
    js := ""
    js .= "const fs = require('fs');`n"
    js .= "const http = require('http');`n"
    js .= "const portFile = process.argv[2];`n"
    js .= "const countFile = portFile + '.count';`n"
    js .= "let requestCount = 0;`n"
    js .= "const server = http.createServer((req, res) => {`n"
    js .= "  requestCount++;`n"
    js .= "  fs.writeFileSync(countFile, String(requestCount));`n"
    js .= "  let body = '';`n"
    js .= "  req.on('data', chunk => body += chunk);`n"
    js .= "  req.on('end', () => {`n"
    js .= "    let text = 'plain reply';`n"
    js .= "    let delay = 0;`n"
    js .= "    if (body.includes('SlowExplicitPrompt')) { text = 'slow explicit reply'; delay = 250; }`n"
    js .= "    else if (body.includes('SlowPrompt')) { text = 'slow reply'; delay = 250; }`n"
    js .= "    else if (body.includes('ExplicitPrompt')) { text = 'explicit reply'; }`n"
    js .= "    else if (body.includes('OriginalInput')) { text = 'explicit append reply'; }`n"
    js .= "    else if (body.includes('Guten Tag')) { text = 'Mock German explanation'; }`n"
    js .= "    const send = () => {`n"
    js .= "      res.writeHead(200, { 'Content-Type': 'application/json' });`n"
    js .= "      res.end(JSON.stringify({ choices: [{ message: { content: text } }] }));`n"
    js .= "    };`n"
    js .= "    if (delay > 0) setTimeout(send, delay); else send();`n"
    js .= "  });`n"
    js .= "});`n"
    js .= "server.listen(0, '127.0.0.1', () => {`n"
    js .= "  fs.writeFileSync(portFile, String(server.address().port));`n"
    js .= "  fs.writeFileSync(countFile, '0');`n"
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

GetMockRequestCount() {
    global SERVER_COUNT_FILE
    return Integer(Trim(FileRead(SERVER_COUNT_FILE), " `t`r`n"))
}

WriteBaseIni(port) {
    global SETTINGS_FILE
    if FileExist(SETTINGS_FILE)
        FileDelete(SETTINGS_FILE)
    ReloadSettingsCache()
    ini := "[settings]`ndebug=true`ndefault_api_key=local-test-key`nmax_retries=0`nretry_initial_delay=50`nretry_max_delay=50`nrequest_deadline=8000`ntimeout=5`nconnect_timeout=1`nsend_timeout=1`n"
    ini .= "[local_test_mode]`nendpoint=http://127.0.0.1:" port "/generate`nmodel=local-test`nmax_tokens=50`ntemperature=0.1`ntop_p=1`napi_key=local-test-key`n"
    ini .= "[prompt_explicit]`nreplace_selected=true`nresponse_type=popup`n"
    ini .= "[prompt_explicit_append]`nreplace_selected=false`nresponse_start=::`nresponse_type=popup`n"
    ini .= "[prompt_plain]`nreplace_selected=true`n"
    FileAppend(ini, SETTINGS_FILE, "UTF-8-RAW")
}

WriteDefaultTemplateTestIni(port) {
    global SETTINGS_FILE
    if FileExist(SETTINGS_FILE)
        FileDelete(SETTINGS_FILE)
    ReloadSettingsCache()
    FileCopy(A_ScriptDir "\..\settings.ini.default", SETTINGS_FILE, true)
    IniWrite("local-test-key", SETTINGS_FILE, "settings", "default_api_key")
    IniWrite("http://127.0.0.1:" port "/generate", SETTINGS_FILE, "mode_chat_completion", "endpoint")
    IniWrite("local-test", SETTINGS_FILE, "mode_chat_completion", "model")
    ReloadSettingsCache()
}

RewriteIniExplicitToPaste(port) {
    global SETTINGS_FILE
    if FileExist(SETTINGS_FILE)
        FileDelete(SETTINGS_FILE)
    ini := "[settings]`ndefault_api_key=local-test-key`nmax_retries=0`nrequest_deadline=8000`ntimeout=5`nconnect_timeout=1`nsend_timeout=1`n"
    ini .= "[local_test_mode]`nendpoint=http://127.0.0.1:" port "/generate`nmodel=local-test`nmax_tokens=50`ntemperature=0.1`ntop_p=1`napi_key=local-test-key`n"
    ini .= "[prompt_explicit]`nreplace_selected=true`nresponse_type=paste`n"
    FileAppend(ini, SETTINGS_FILE, "UTF-8-RAW")
}

RewriteIniPlainToPopup(port) {
    global SETTINGS_FILE
    if FileExist(SETTINGS_FILE)
        FileDelete(SETTINGS_FILE)
    ini := "[settings]`ndefault_api_key=local-test-key`nmax_retries=0`nrequest_deadline=8000`ntimeout=5`nconnect_timeout=1`nsend_timeout=1`n"
    ini .= "[local_test_mode]`nendpoint=http://127.0.0.1:" port "/generate`nmodel=local-test`nmax_tokens=50`ntemperature=0.1`ntop_p=1`napi_key=local-test-key`n"
    ini .= "[prompt_plain]`nreplace_selected=true`nresponse_type=popup`n"
    FileAppend(ini, SETTINGS_FILE, "UTF-8-RAW")
}

ResetRoutingProbe(failViewer := false, viewerError := "viewer failure", clipboardMode := "", hookPaste := true) {
    global _outputRoutingHooks
    probe := Map(
        "viewerCalls", [],
        "pasteCalls", [],
        "notifications", []
    )
    hooks := Map(
        "createViewer", (text) => HandleViewerProbe(probe, failViewer, viewerError, text),
        "notify", (msg, title := "", options := "") => probe["notifications"].Push(msg)
    )
    if (hookPaste)
        hooks["paste"] := (text, hwnd) => HandlePasteProbe(probe, text, hwnd)
    if (clipboardMode == "false")
        hooks["copyToClipboard"] := (text) => false
    else if (clipboardMode == "throw")
        hooks["copyToClipboard"] := (text) => ThrowClipboardError()
    _outputRoutingHooks := hooks
    return probe
}

HandleViewerProbe(probe, shouldFail, errMsg, text) {
    probe["viewerCalls"].Push(text)
    if (shouldFail)
        throw Error(errMsg)
    return Map("mockGui", true)
}

HandlePasteProbe(probe, text, hwnd) {
    probe["pasteCalls"].Push(Map("text", text, "hwnd", hwnd))
    return true
}

ThrowClipboardError() {
    throw Error("Can't open clipboard for writing")
}

StartTestRequest(mode, promptName, prompt, input, promptEnd, probe) {
    global _requestMetrics, _running
    _requestMetrics := Map("totalStart", A_TickCount, "input_ms", 0, "review_ms", 0, "prepare_ms", 0, "api_ms", 0, "parse_ms", 0, "render_ms", 0, "cleanup_ms", 0, "retries", 0, "outcome", "completed", "finished", false)
    _running := true
    CallAPI(mode, promptName, prompt, input, promptEnd)
}

WaitForTestRequest() {
    global _running
    deadline := A_TickCount + 8000
    while (_running && A_TickCount < deadline)
        Sleep 20
    if _running {
        CancelActiveRequest()
        throw Error("async routing test request did not reach a terminal state")
    }
}

HasMessage(messages, fragment) {
    for _, msg in messages {
        if InStr(msg, fragment)
            return true
    }
    return false
}

CheckEqual(name, actual, expected) {
    if (actual != expected)
        throw Error(name " expected [" expected "] got [" actual "]")
}
