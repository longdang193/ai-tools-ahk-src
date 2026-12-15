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

SETTINGS_FILE := A_ScriptDir "\request-context-check.ini"
RESULT_FILE := A_ScriptDir "\request-context-check.result"
DEFAULT_MAX_TOKENS := 1000
DEFAULT_TEMPERATURE := 0.7
DEFAULT_TOP_P := 1.0
WINDOW_ACTIVATION_TIMEOUT := 2
CLIPBOARD_WAIT_LONG := 2
CLIPBOARD_WAIT_SHORT := 1
SLEEP_AFTER_CLIPBOARD := 50
SLEEP_BEFORE_RESTORE := 50
MIN_TEXT_LENGTH := 1
MAX_TEXT_LENGTH := 16000
routingNotifications := []
routingCopies := []
apiDispatchCalls := 0
if FileExist(SETTINGS_FILE)
    FileDelete(SETTINGS_FILE)
if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)

try {
    ini := "[settings]`ndefault_mode=mode_openai`n"
    ini .= "[mode_openai]`nmodel=configured-openai`nmax_tokens=73`ntemperature=0.25`ntop_p=0.85`nfrequency_penalty=0.2`npresence_penalty=-0.3`nstop=END`n"
    ini .= "[mode_9router]`nendpoint=http://127.0.0.1:20128/v1/chat/completions`nmodel=configured-9router`nmax_tokens=63`ntemperature=0.2`ntop_p=1`napi_key=local-proxy-key`n"
    ini .= "[mode_gemini]`nmodel=configured-gemini`nmax_tokens=91`ntemperature=0.4`ntop_p=0.9`nstop=STOP`nthinking_budget=8192`n"
    ini .= "[mode_unsupported]`nmodel=configured-openai`nbest_of=2`n"
    ini .= "[prompt_context]`nprompt=context prompt`nmode=mode_openai`nprompt_system=context system`nreplace_selected=false`nresponse_start=::`nresponse_end=!!`nresponse_type=popup`n"
    FileAppend(ini, SETTINGS_FILE)
    _settingsCache := Map()

    terminalStrategy := GetSelectionStrategy("WindowsTerminal.exe")
    CheckEqual("Windows Terminal preserves the existing selection", terminalStrategy["preserveSelection"], true)
    CheckEqual("Windows Terminal uses its copy shortcut", terminalStrategy["copyCommand"], "^+c")
    CheckEqual("Windows Terminal avoids select-all fallback", terminalStrategy["allowSelectAllFallback"], false)
    CheckEqual("Windows Terminal strategy has no owner acceptance override", terminalStrategy.Has("allowUnverifiedClipboardOwner"), false)
    editorStrategy := GetSelectionStrategy("notepad.exe")
    CheckEqual("other apps keep regular selection behavior", editorStrategy["preserveSelection"], false)
    CheckEqual("other apps keep Ctrl+C", editorStrategy["copyCommand"], "^c")
    CheckEqual("other app strategy has no owner acceptance override", editorStrategy.Has("allowUnverifiedClipboardOwner"), false)

    routingNotifications := []
    _outputRoutingHooks := Map("notify", RecordRoutingNotification)
    _debug := false
    PromptHandler("prompt_context", false, "")
    CheckEqual("input acquisition failure is visible", routingNotifications.Length, 1)
    CheckEqual("input acquisition error explains the failure", routingNotifications[1], "Unable to capture input: No text selected")
    CheckEqual("input acquisition failure releases the request guard", _running, false)
    _outputRoutingHooks := ""

    uncertainCapture := Map("ok", true, "text", "review this input", "ownerVerified", false, "targetContext", Map("hwnd", 0), "startedAt", A_TickCount, "elapsedMs", 0, "reason", "")
    reviewState := Map("calls", 0, "text", "")
    _apiDispatchHook := Map("callApi", RecordApiDispatch)
    _reviewHooks := Map("showReview", (promptName, text) => RecordReviewAndCancel(reviewState, text))
    PromptHandler("prompt_context", false, uncertainCapture)
    CheckEqual("uncertain owner forces review when ordinary confirmation is off", reviewState["calls"], 1)
    CheckEqual("review receives captured text", reviewState["text"], "review this input")
    CheckEqual("declined owner review prevents API dispatch", apiDispatchCalls, 0)
    CheckEqual("declined review releases request guard", _running, false)
    _reviewHooks := Map("showReview", (*) => ThrowReviewUnavailable())
    routingNotifications := []
    _outputRoutingHooks := Map("notify", RecordRoutingNotification)
    PromptHandler("prompt_context", false, uncertainCapture)
    CheckEqual("unavailable owner review prevents API dispatch", apiDispatchCalls, 0)
    CheckEqual("unavailable owner review reports recoverable outcome", routingNotifications.Length, 1)

    _settingsCache["settings.allow_unverified_clipboard_owner"] := "true"
    _reviewHooks := Map("showReview", (promptName, text) => (reviewState["calls"] += 1, Map("cancelled", true)))
    PromptHandler("prompt_context", false, uncertainCapture)
    CheckEqual("explicit owner setting skips the forced review", reviewState["calls"], 1)
    CheckEqual("explicit owner setting proceeds to API dispatch", apiDispatchCalls, 1)

    _settingsCache["settings.allow_unverified_clipboard_owner"] := "false"
    _reviewHooks := Map("showReview", (promptName, text) => Map(
        "cancelled", false,
        "promptName", promptName,
        "templateText", "reviewed template",
        "selectedText", text,
        "extraContext", ""
    ))
    PromptHandler("prompt_context", false, uncertainCapture)
    CheckEqual("confirmed owner review proceeds to API dispatch", apiDispatchCalls, 2)
    _apiDispatchHook := ""
    _reviewHooks := ""
    _outputRoutingHooks := ""

    focusCalls := 0
    focusHooks := Map("windowExists", (*) => true, "activateWindow", (hwnd) => (focusCalls += 1))
    CheckEqual("focus restore ignores a missing HWND", RestoreTargetFocusIfAvailable(0, focusHooks), false)
    CheckEqual("missing HWND is not activated", focusCalls, 0)
    deadWindowHooks := Map("windowExists", (*) => false, "activateWindow", (hwnd) => (focusCalls += 1))
    CheckEqual("focus restore ignores a dead HWND", RestoreTargetFocusIfAvailable(1234, deadWindowHooks), false)
    CheckEqual("dead HWND is not activated", focusCalls, 0)

    openai := GetBody("mode_openai", "prompt_context", "prompt:", "reviewed input", " tail")
    CheckEqual("OpenAI configured model", openai["model"], "configured-openai")
    CheckEqual("OpenAI configured token count", openai["max_tokens"], 73)
    CheckEqual("OpenAI configured temperature", openai["temperature"], 0.25)
    CheckEqual("OpenAI configured top_p", openai["top_p"], 0.85)
    CheckEqual("OpenAI frequency penalty", openai["frequency_penalty"], 0.2)
    CheckEqual("OpenAI presence penalty", openai["presence_penalty"], -0.3)
    CheckEqual("OpenAI stop sequence", openai["stop"], "END")
    CheckEqual("OpenAI system message", openai["messages"][1]["content"], "context system")
    CheckEqual("OpenAI prompt input", openai["messages"][2]["content"], "prompt:reviewed input tail")
    routerEndpoint := GetSetting("mode_9router", "endpoint")
    router := GetBody("mode_9router", "prompt_context", "prompt:", "proxy input", " tail")
    CheckEqual("configured 9Router chat-completions route is OpenAI-compatible", DetectProvider(routerEndpoint), "openai")
    CheckEqual("9Router configured model is preserved", router["model"], "configured-9router")
    CheckEqual("9Router request uses chat-completions messages", router.Has("messages") && !router.Has("contents"), true)
    CheckEqual("Azure endpoint selects its provider adapter", DetectProvider("https://example.openai.azure.com/openai/deployments/test/chat/completions"), "azure")

    longInput := ""
    Loop 12000
        longInput .= "x"
    longRequest := GetBody("mode_openai", "prompt_context", "", longInput, "")
    CheckEqual("long input is preserved in the serialized request model", StrLen(longRequest["messages"][2]["content"]), 12000)
    CheckEqual("append output uses reviewed source only", FormatResponseOutput("answer", "false", "reviewed source", "::", "!!"), "reviewed source::answer!!")
    responseWithQuotes := "`n" Chr(34) "answer" Chr(34) "`n"
    CheckEqual("replace output preserves response cleanup", FormatResponseOutput(responseWithQuotes, "true", "unused"), "answer")
    CheckThrows("unsupported OpenAI best_of", (*) => GetBody("mode_unsupported", "prompt_context", "", "x", ""), "best_of")

    gemini := GetBodyGemini("mode_gemini", "prompt_context", "prompt:", "input", " tail")
    CheckEqual("Gemini configured token count", gemini["generationConfig"]["maxOutputTokens"], 91)
    CheckEqual("Gemini configured temperature", gemini["generationConfig"]["temperature"], 0.4)
    CheckEqual("Gemini configured topP", gemini["generationConfig"]["topP"], 0.9)
    CheckEqual("Gemini stop sequence", gemini["generationConfig"]["stopSequences"][1], "STOP")
    CheckEqual("Gemini reasoning budget", gemini["thinkingConfig"]["thinkingBudget"], 8192)
    endpoint := "https://example.test/models/{model}:generateContent"
    geminiParams := GetBodyParams("mode_gemini", "prompt_context")
    CheckEqual("Gemini endpoint uses resolved request model", ResolveProviderEndpoint(endpoint, "gemini", geminiParams["model"]), "https://example.test/models/configured-gemini:generateContent")
    CheckThrows("Gemini endpoint requires a model placeholder", (*) => ResolveProviderEndpoint("https://example.test/fixed", "gemini", geminiParams["model"]), "{model}")

    candidate := Map("content", Map("parts", [Map("text", "private reasoning", "thought", true), Map("text", "final"), Map("text", " answer")]))
    CheckEqual("Gemini final parts are joined without thought", ExtractGeminiFinalText(candidate), "final answer")

    openaiHeaders := GetProviderAuthHeaders("openai", "secret")
    azureHeaders := GetProviderAuthHeaders("azure", "secret")
    geminiHeaders := GetProviderAuthHeaders("gemini", "secret")
    CheckEqual("OpenAI sends bearer only", openaiHeaders.Has("Authorization") && !openaiHeaders.Has("api-key"), true)
    CheckEqual("Azure sends both supported auth headers", azureHeaders.Has("Authorization") && azureHeaders.Has("api-key"), true)
    CheckEqual("Gemini sends only its API key header", geminiHeaders.Has("x-goog-api-key") && !geminiHeaders.Has("Authorization"), true)

    unverified := Map("targetState", (*) => "unverified")
    changed := Map("targetState", (*) => "changed")
    CheckEqual("unverified target defaults to popup", GetTargetDeliveryDecision("", "popup", unverified), "popup")
    CheckEqual("unverified target can recover to clipboard", GetTargetDeliveryDecision("", "clipboard", unverified), "clipboard")
    CheckEqual("unverified paste requires explicit policy", GetTargetDeliveryDecision("", "paste", unverified), "paste")
    CheckEqual("changed target never pastes", GetTargetDeliveryDecision("", "paste", changed), "popup")

    targetGui := Gui(, "Request Context Target Test")
    otherGui := Gui(, "Request Context Other Test")
    try {
        targetEdit := targetGui.Add("Edit", "w240 h80")
        targetGui.Show("w240 h80")
        WinActivate("ahk_id " targetGui.Hwnd)
        if !WinWaitActive("ahk_id " targetGui.Hwnd, , 2)
            throw Error("Could not activate the target test window")
        targetEdit.Focus()
        targetEdit.Value := "selected terminal text"
        Send "^a"
        capturedSelection := CaptureExistingSelection(targetGui.Hwnd)
        CheckEqual("capture uses the window that opened the menu", capturedSelection["text"], "selected terminal text")
        CheckEqual("capture reports successful status", capturedSelection["ok"], true)
        CheckEqual("capture includes start time", capturedSelection.Has("startedAt"), true)
        CheckEqual("capture includes elapsed time", capturedSelection.Has("elapsedMs"), true)
        CheckEqual("successful capture has no failure reason", capturedSelection["reason"], "")
        CheckEqual("capture includes target context", capturedSelection["targetContext"]["hwnd"], targetGui.Hwnd)
        targetContext := CaptureTargetContext(targetGui.Hwnd)
        otherGui.Show("w240 h80")
        WinActivate("ahk_id " otherGui.Hwnd)
        if !WinWaitActive("ahk_id " otherGui.Hwnd, , 2)
            throw Error("Could not activate the non-target test window")
        CheckEqual("test has a distinct active target", WinGetID("A") != targetGui.Hwnd, true)
        CheckEqual("saved target process remains same", WinGetPID("ahk_id " targetGui.Hwnd), targetContext["pid"])
        CheckEqual("saved target class remains same", WinGetClass("ahk_id " targetGui.Hwnd), targetContext["class"])
        routingNotifications := []
        routingCopies := []
        _outputRoutingHooks := Map("notify", RecordRoutingNotification, "copyToClipboard", RecordRoutingCopy)
        requestContext := Map(
            "replaceSelected", "true",
            "outputSource", "original source",
            "responseStart", "",
            "responseEnd", "",
            "explicitPopup", false,
            "showPopup", false,
            "targetHwnd", targetGui.Hwnd,
            "targetContext", targetContext,
            "unverifiedTargetPolicy", "paste"
        )
        CheckEqual("unverified target with default policy routes to popup", GetTargetDeliveryDecision(targetContext, "popup"), "popup")
        CheckEqual("unverified target with explicit policy routes to paste", GetTargetDeliveryDecision(targetContext, "paste"), "paste")
        longOutput := ""
        loop 11985
            longOutput .= "R"
        longOutput .= "LONG_OUTPUT_END"
        responseData := Jxon_dump(Map("choices", [Map("message", Map("content", longOutput), "finish_reason", "stop")]))
        HandleResponse(responseData, "test_mode", "test_prompt", "original source", "openai", requestContext)
        Sleep 150
        CheckEqual("paste policy does not notify clipboard recovery", routingNotifications.Length, 0)
        CheckEqual("paste policy does not divert output to clipboard", routingCopies.Length, 0)
        CheckEqual("paste policy reaches delayed target check", ControlGetText("Edit1", "ahk_id " targetGui.Hwnd), longOutput)
        CheckEqual("long provider output is not truncated", StrLen(ControlGetText("Edit1", "ahk_id " targetGui.Hwnd)), 12000)
    } finally {
        _outputRoutingHooks := ""
        targetGui.Destroy()
        otherGui.Destroy()
    }
} catch as e {
    FileAppend("FAIL: " e.Message " (line " e.Line ")`n", RESULT_FILE)
    ExitApp(1)
} finally {
    if FileExist(SETTINGS_FILE)
        FileDelete(SETTINGS_FILE)
}

if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)
ExitApp(0)

CheckEqual(name, actual, expected) {
    if (actual != expected)
        throw Error(name " expected [" expected "] got [" actual "]")
}

CheckThrows(name, callback, fragment) {
    try {
        callback.Call()
    } catch as e {
        if InStr(e.Message, fragment)
            return
        throw Error(name " failed with an unexpected error: " e.Message)
    }
    throw Error(name " did not reject the unsupported setting")
}

RecordRoutingNotification(message, title, options) {
    global routingNotifications
    routingNotifications.Push(message)
}

RecordReviewAndCancel(state, text) {
    state["calls"] += 1
    state["text"] := text
    return Map("cancelled", true)
}

ThrowReviewUnavailable() {
    throw Error("Review Before Send is unavailable")
}

RecordApiDispatch(args*) {
    global apiDispatchCalls
    apiDispatchCalls += 1
}

RecordRoutingCopy(text) {
    global routingCopies
    routingCopies.Push(text)
    return true
}
