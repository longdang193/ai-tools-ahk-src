; API.ahk - OpenAI/Azure API client
; Part of ai-tools-ahk - https://github.com/ecornell/ai-tools-ahk

;# Globals (shared with main script)
global _running := false
global _activeRequestContext := ""
global _requestMetrics := ""
global _waitCursorChanged := false

;# Detect API provider based on endpoint URL
DetectProvider(endpoint) {
    endpoint := StrLower(endpoint)

    if (InStr(endpoint, "generativelanguage.googleapis.com")) {
        return "gemini"
    } else if (InStr(endpoint, "openai.azure.com")) {
        return "azure"
    } else {
        return "openai"
    }
}

;# Get model parameters with mode defaults and prompt overrides
GetBodyParams(mode, promptName) {
    ; Efficiently load all parameters with mode defaults and prompt overrides
    params := Map()

    ; Define the parameter keys to fetch
    paramKeys := ["model", "max_tokens", "temperature", "frequency_penalty", "presence_penalty", "top_p", "best_of", "stop"]

    ; Load all parameters at once (leveraging cache)
    for _, key in paramKeys {
        modeVal := GetSetting(mode, key, "")
        promptVal := GetSetting(promptName, key, "")
        params[key] := (promptVal != "" && promptVal != key) ? promptVal : modeVal
    }

    return params
}

;# Build request body for API call
GetBody(mode, promptName, prompt, input, promptEnd) {
    body := Map()

    ; Get all parameters efficiently in one call
    params := GetBodyParams(mode, promptName)

    model := params["model"]
    max_tokens := params["max_tokens"]
    temperature := params["temperature"]
    frequency_penalty := params["frequency_penalty"]
    presence_penalty := params["presence_penalty"]
    top_p := params["top_p"]
    stop := params["stop"]

    ;; validate model is set and not a placeholder
    if (!IsValidSetting(model, "model")) {
        throw Error("Model not configured for mode '" mode "'")
    }

    ;; validate numeric settings
    if (!IsNumber(max_tokens) or max_tokens <= 0) {
        max_tokens := DEFAULT_MAX_TOKENS
    }
    if (!IsNumber(temperature) or temperature < 0 or temperature > 2) {
        temperature := DEFAULT_TEMPERATURE
    }
    if (!IsNumber(top_p) or top_p < 0 or top_p > 1) {
        top_p := DEFAULT_TOP_P
    }

    content := prompt . input . promptEnd
    messages := []
    prompt_system := GetSetting(promptName, "prompt_system", "")
    if (prompt_system != "") {
        messages.Push(Map("role", "system", "content", prompt_system))
    }
    messages.Push(Map("role", "user", "content", content))
    body["messages"] := messages
    body["max_tokens"] := max_tokens
    body["temperature"] := temperature
    body["frequency_penalty"] := frequency_penalty
    body["presence_penalty"] := presence_penalty
    body["top_p"] := top_p
    body["model"] := model

    return body
}

;# Build request body for Gemini API call
GetBodyGemini(mode, promptName, prompt, input, promptEnd) {
    body := Map()
    params := GetBodyParams(mode, promptName)

    model := params["model"]
    max_tokens := params["max_tokens"]
    temperature := params["temperature"]
    top_p := params["top_p"]
    stop := params["stop"]

    ;; validate model
    if (!IsValidSetting(model, "model")) {
        throw Error("Model not configured for mode '" mode "'")
    }

    ;; validate numeric settings with defaults
    if (!IsNumber(max_tokens) or max_tokens <= 0) {
        max_tokens := DEFAULT_MAX_TOKENS
    }
    if (!IsNumber(temperature) or temperature < 0 or temperature > 2) {
        temperature := DEFAULT_TEMPERATURE
    }
    if (!IsNumber(top_p) or top_p < 0 or top_p > 1) {
        top_p := DEFAULT_TOP_P
    }

    ; Build content (merge system prompt into user content for Gemini)
    content := ""
    prompt_system := GetSetting(promptName, "prompt_system", "")
    if (prompt_system != "") {
        content := prompt_system . "`n`n"
    }
    content .= prompt . input . promptEnd

    ; Build Gemini request structure
    parts := []
    parts.Push(Map("text", content))

    contents := []
    contents.Push(Map("parts", parts))

    body["contents"] := contents

    ; Add generation config with camelCase naming
    generationConfig := Map()
    generationConfig["temperature"] := temperature
    generationConfig["topP"] := top_p
    generationConfig["maxOutputTokens"] := max_tokens

    ; Add stop sequences if configured
    if (IsSet(stop) && stop != "") {
        if (Type(stop) == "String") {
            stopSequences := [stop]
        } else {
            stopSequences := stop
        }
        generationConfig["stopSequences"] := stopSequences
    }

    body["generationConfig"] := generationConfig

    ; Add thinking mode support if configured
    thinkingBudget := GetSetting(promptName, "thinking_budget", GetSetting(mode, "thinking_budget", ""))
    if (thinkingBudget != "" && IsNumber(thinkingBudget)) {
        thinkingConfig := Map()
        thinkingConfig["thinkingBudget"] := thinkingBudget
        body["thinkingConfig"] := thinkingConfig
    }

    return body
}

;# Prepare and dispatch one asynchronous API request
CallAPI(mode, promptName, prompt, input, promptEnd) {
    global _activeRequestContext, _requestMetrics, _activeWin, _displayResponse
    prepareStart := A_TickCount
    try {
        endpoint := GetSetting(mode, "endpoint")
        provider := DetectProvider(endpoint)
        body := provider == "gemini" ? GetBodyGemini(mode, promptName, prompt, input, promptEnd) : GetBody(mode, promptName, prompt, input, promptEnd)
    } catch as e {
        MsgBox("Error: " e.Message "`n`nPlease check your settings.ini file.", , MSGBOX_ERROR)
        return
    }

    defaultApiKey := provider == "gemini" ? GetSetting("settings", "default_api_key_gemini") : GetSetting("settings", "default_api_key")
    apiKey := GetSetting(mode, "api_key", defaultApiKey)
    timeout := GetSetting("settings", "timeout", DEFAULT_API_TIMEOUT)
    connectTimeout := GetSetting("settings", "connect_timeout", DEFAULT_CONNECT_TIMEOUT)
    sendTimeout := GetSetting("settings", "send_timeout", DEFAULT_SEND_TIMEOUT)
    maxRetries := ClampNumber(GetSetting("settings", "max_retries", 2), 0, 5, 2)
    retryInitialDelay := ClampNumber(GetSetting("settings", "retry_initial_delay", 1000), 100, 30000, 1000)
    retryMaxDelay := ClampNumber(GetSetting("settings", "retry_max_delay", 8000), retryInitialDelay, 60000, 8000)
    requestDeadline := ClampNumber(GetSetting("settings", "request_deadline", 300000), 1000, 1800000, 300000)

    if !IsValidSetting(endpoint, "endpoint") {
        MsgBox("Error: API endpoint not configured for mode '" mode "'.`n`nPlease check your settings.ini file.", , MSGBOX_ERROR)
        return
    }
    apiKeyFieldName := provider == "gemini" ? "default_api_key_gemini" : "default_api_key"
    if !IsValidSetting(apiKey, apiKeyFieldName) {
        MsgBox("Error: API key not configured.`n`nPlease check your settings.ini file.", , MSGBOX_ERROR)
        return
    }

    apiEndpoint := endpoint
    if (provider == "gemini") {
        modelName := StrReplace(GetSetting(mode, "model"), '"', '')
        apiEndpoint := StrReplace(endpoint, "{model}", modelName)
    }
    bodyJson := Jxon_dump(body)
    if IsObject(_requestMetrics)
        _requestMetrics["prepare_ms"] := A_TickCount - prepareStart
    responseType := GetSetting(promptName, "response_type", "")
    explicitPopup := IsExplicitPopupResponseType(responseType)

    context := Map(
        "mode", mode,
        "promptName", promptName,
        "input", input,
        "targetHwnd", _activeWin,
        "replaceSelected", GetSetting(promptName, "replace_selected"),
        "explicitPopup", explicitPopup,
        "showPopup", _displayResponse || explicitPopup,
        "provider", provider,
        "endpoint", apiEndpoint,
        "apiKey", apiKey,
        "bodyJson", bodyJson,
        "timeout", timeout,
        "connectTimeout", connectTimeout,
        "sendTimeout", sendTimeout,
        "maxRetries", maxRetries,
        "retryInitialDelay", retryInitialDelay,
        "retryMaxDelay", retryMaxDelay,
        "deadlineTick", A_TickCount + requestDeadline,
        "attempt", 0,
        "retryCount", 0,
        "request", "",
        "pollCallback", "",
        "retryCallback", "",
        "terminal", false,
        "sendStarted", false,
        "apiStart", A_TickCount
    )
    _activeRequestContext := context
    BeginRequestAttempt(context)
}

BeginRequestAttempt(context) {
    global _activeRequestContext, HTTP_RESOLVE_TIMEOUT
    if (context["terminal"] || _activeRequestContext != context)
        return
    if (A_TickCount >= context["deadlineTick"]) {
        CompleteAPIRequest(context, "The request deadline expired before a response arrived.")
        return
    }

    context["attempt"] += 1
    context["sendStarted"] := false
    try {
        req := ComObject("Msxml2.ServerXMLHTTP")
        req.open("POST", context["endpoint"], true)
        req.SetRequestHeader("Content-Type", "application/json")
        if (context["provider"] == "gemini") {
            req.SetRequestHeader("x-goog-api-key", context["apiKey"])
        } else {
            req.SetRequestHeader("Authorization", "Bearer " context["apiKey"])
            req.SetRequestHeader("api-key", context["apiKey"])
        }
        remaining := context["deadlineTick"] - A_TickCount
        req.SetTimeouts(Min(HTTP_RESOLVE_TIMEOUT, remaining), Min(context["connectTimeout"] * 1000, remaining), Min(context["sendTimeout"] * 1000, remaining), Min(context["timeout"] * 1000, remaining))
        context["request"] := req
        context["sendStarted"] := true
        req.send(context["bodyJson"] "")
        context["pollCallback"] := (*) => PollAPIRequest(context)
        SetTimer(context["pollCallback"], 50)
    } catch as e {
        context["request"] := ""
        message := context["sendStarted"] ? "The request outcome is uncertain; it was not retried." : "Unable to prepare the API request: " e.Message
        CompleteAPIRequest(context, message)
    }
}

PollAPIRequest(context) {
    global _activeRequestContext
    if (context["terminal"] || _activeRequestContext != context) {
        StopAPIRequestTimers(context)
        return
    }
    if (A_TickCount >= context["deadlineTick"]) {
        CompleteAPIRequest(context, "The request deadline expired; the provider may have accepted it.", "", 0, true)
        return
    }

    try {
        req := context["request"]
        if (req.readyState != 4)
            return
        status := req.status
        data := req.responseText
        if ShouldRetryHttpStatus(status) {
            retryAfter := 0
            try retryAfter := ParseRetryAfter(req.getResponseHeader("Retry-After"))
            ScheduleAPIRequestRetry(context, "The provider is rate limiting this request.", retryAfter)
        } else if (status >= 200 && status < 300) {
            CompleteAPIRequest(context, "", data, status)
        } else {
            CompleteAPIRequest(context, "API request failed with HTTP status " status ".")
        }
    } catch as e {
        CompleteAPIRequest(context, "The request outcome is uncertain: " e.Message, "", 0, true)
    }
}

ScheduleAPIRequestRetry(context, reason, retryAfterMs := 0) {
    global _requestMetrics
    if (context["terminal"])
        return
    StopAPIRequestTimers(context)
    context["request"] := ""
    if (context["attempt"] > context["maxRetries"]) {
        CompleteAPIRequest(context, reason " Retry limit reached.")
        return
    }

    delay := Min(context["retryInitialDelay"] * (2 ** (context["attempt"] - 1)), context["retryMaxDelay"])
    if (retryAfterMs > delay)
        delay := retryAfterMs
    if (A_TickCount + delay >= context["deadlineTick"]) {
        CompleteAPIRequest(context, reason " Retry delay exceeds the remaining request deadline.")
        return
    }

    context["retryCount"] += 1
    if IsObject(_requestMetrics)
        _requestMetrics["retries"] := context["retryCount"]
    context["retryCallback"] := (*) => BeginRequestAttempt(context)
    SetTimer(context["retryCallback"], -delay)
}

StopAPIRequestTimers(context) {
    if IsObject(context["pollCallback"])
        SetTimer(context["pollCallback"], 0)
    if IsObject(context["retryCallback"])
        SetTimer(context["retryCallback"], 0)
    context["pollCallback"] := ""
    context["retryCallback"] := ""
}

CompleteAPIRequest(context, errorMessage := "", data := "", status := 0, abortRequest := false) {
    global _activeRequestContext, _requestMetrics, _running
    if (context["terminal"])
        return
    context["terminal"] := true
    StopAPIRequestTimers(context)
    req := context["request"]
    if (abortRequest && IsObject(req)) {
        try req.abort()
    }
    context["request"] := ""
    if (_activeRequestContext == context)
        _activeRequestContext := ""
    if IsObject(_requestMetrics)
        _requestMetrics["api_ms"] := A_TickCount - context["apiStart"]

    if (status >= 200 && status < 300) {
        try {
            HandleResponse(data, context["mode"], context["promptName"], context["input"], context["provider"], context)
        } catch as e {
            MsgBox "Response processing failed: " e.Message, , MSGBOX_ERROR
            FinalizeRequest("processing_error")
        }
    } else {
        if (errorMessage == "Request cancelled.") {
            ToolTip("Request cancelled.")
            SetTimer(() => ToolTip(), -TOOLTIP_CLEAR_DELAY)
        } else {
            MsgBox "Error: " errorMessage, , MSGBOX_ERROR
        }
        FinalizeRequest(errorMessage == "Request cancelled." ? "cancelled" : "error")
    }
}

CancelActiveRequest(*) {
    global _activeRequestContext
    if IsObject(_activeRequestContext)
        CompleteAPIRequest(_activeRequestContext, "Request cancelled.", "", 0, true)
}

ShouldRetryHttpStatus(status) {
    return status == 429
}

ParseRetryAfter(value) {
    value := Trim(value)
    if (value != "" && IsNumber(value))
        return Max(0, Number(value) * 1000)
    if !RegExMatch(value, "i)^[A-Za-z]{3}, (\d{2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$", &date)
        return 0
    months := Map("jan", "01", "feb", "02", "mar", "03", "apr", "04", "may", "05", "jun", "06", "jul", "07", "aug", "08", "sep", "09", "oct", "10", "nov", "11", "dec", "12")
    month := StrLower(date[2])
    if !months.Has(month)
        return 0
    retryAt := date[3] months[month] date[1] date[4] date[5] date[6]
    seconds := DateDiff(retryAt, FormatTime(A_NowUTC, "yyyyMMddHHmmss"), "Seconds")
    return Max(0, seconds * 1000)
}

ClampNumber(value, minimum, maximum, fallback) {
    return IsNumber(value) ? Min(maximum, Max(minimum, Number(value))) : fallback
}
;# Handle API response and display result
HandleResponse(data, mode, promptName, input, provider := "openai", requestContext := "") {
    global _running, _activeWin, _displayResponse
    global _requestMetrics
    parseStart := A_TickCount

    try {

        try {
            var := LoadJsonResponse(data)
        } catch as e {
            if IsObject(_requestMetrics)
                _requestMetrics["outcome"] := "parse_error"
            LogDebug "Error: Failed to parse API response JSON: " e.Message
            MsgBox "Error: Invalid response from API. Unable to parse JSON.`n`nParser: " e.Message, , 16
            return
        }

        responseTruncated := false
        try {
            ; Parse response based on provider
            if (provider == "gemini") {
                ; Gemini: candidates[0].content.parts[0].text
                if (!var.Has("candidates")) {
                    throw Error("Missing 'candidates' field in Gemini API response")
                }

                candidates := var["candidates"]
                if (candidates.Length = 0) {
                    throw Error("No candidates returned in Gemini API response")
                }

                if (!candidates[1].Has("content")) {
                    throw Error("Missing 'content' field in Gemini response")
                }

                if (!candidates[1]["content"].Has("parts")) {
                    throw Error("Missing 'parts' field in Gemini response")
                }

                parts := candidates[1]["content"]["parts"]
                if (parts.Length = 0) {
                    throw Error("No parts in Gemini response")
                }

                if (!parts[1].Has("text")) {
                    throw Error("Missing 'text' field in Gemini response")
                }

                text := parts[1]["text"]
                responseTruncated := candidates[1].Has("finishReason") && candidates[1]["finishReason"] = "MAX_TOKENS"

                if (text = "") {
                    throw Error("Text field is empty in Gemini response")
                }
            } else {
                ; OpenAI/Azure: choices[0].message.content
                if (!var.Has("choices")) {
                    throw Error("Missing 'choices' field in API response")
                }

                choices := var["choices"]
                if (choices.Length = 0) {
                    throw Error("No choices returned in API response")
                }

                if (!choices[1].Has("message")) {
                    throw Error("Missing 'message' field in response choice")
                }

                if (!choices[1]["message"].Has("content")) {
                    throw Error("Missing 'content' field in response message")
                }

                text := choices[1]["message"]["content"]
                responseTruncated := choices[1].Has("finish_reason") && choices[1]["finish_reason"] = "length"

                if (text = "") {
                    throw Error("Content field is empty")
                }
            }
        } catch as e {
            if IsObject(_requestMetrics)
                _requestMetrics["outcome"] := "content_error"
            LogDebug "Error: Failed to extract content from API response: " e.Message
            MsgBox "Error: Invalid API response structure.`n`nDetails: " e.Message, , 16
            return
        }

        if text == "" {
            if IsObject(_requestMetrics)
                _requestMetrics["outcome"] := "empty_response"
            MsgBox "No text was generated. Consider modifying your input."
            return
        }

        if IsObject(_requestMetrics)
            _requestMetrics["parse_ms"] := A_TickCount - parseStart
        if (responseTruncated && MsgBox("The provider stopped at its output limit. The response may be incomplete. Continue?", "Incomplete response", "YesNo Icon!") = "No") {
            if IsObject(_requestMetrics)
                _requestMetrics["outcome"] := "truncated_declined"
            return
        }

        ;; Clean up response text
        text := StrReplace(text, '`r', "") ; remove carriage returns
        replaceSelected := IsObject(requestContext) ? requestContext["replaceSelected"] : GetSetting(promptName, "replace_selected")

        if StrLower(replaceSelected) == "false" {
            responseStart := GetSetting(promptName, "response_start", "")
            responseEnd := GetSetting(promptName, "response_end", "")
            text := input . responseStart . text . responseEnd
        } else {
            ;# Remove leading newlines
            while SubStr(text, 1, 1) == '`n' {
                text := SubStr(text, 2)
            }
            text := Trim(text)
            ;# Remove enclosing quotes
            if StrLen(text) > 1 and SubStr(text, 1, 1) == '"' and SubStr(text, 0) == '"' {
                text := SubStr(text, 2, -1)
            }
        }

        explicitPopup := IsObject(requestContext)
            ? requestContext.Get("explicitPopup", false)
            : IsExplicitPopupResponseType(GetSetting(promptName, "response_type", ""))
        showPopup := IsObject(requestContext)
            ? requestContext.Get("showPopup", explicitPopup)
            : (_displayResponse || explicitPopup)
        renderStart := A_TickCount
        if showPopup {
            targetHwnd := IsObject(requestContext) ? requestContext["targetHwnd"] : _activeWin
            if !ShowResponseWindow(text, targetHwnd, explicitPopup) && IsObject(_requestMetrics)
                _requestMetrics["outcome"] := "popup_render_error"
            if IsObject(_requestMetrics)
                _requestMetrics["render_ms"] := A_TickCount - renderStart
        } else {
            targetHwnd := IsObject(requestContext) ? requestContext["targetHwnd"] : _activeWin
            if !PasteResponseToTarget(text, targetHwnd) && IsObject(_requestMetrics)
                _requestMetrics["outcome"] := "paste_target_error"
            if IsObject(_requestMetrics)
                _requestMetrics["render_ms"] := A_TickCount - renderStart
        }

    } finally {
        FinalizeRequest(IsObject(_requestMetrics) ? _requestMetrics.Get("outcome", "completed") : "completed")
    }
}

IsExplicitPopupResponseType(responseType) {
    return StrLower(Trim(String(responseType))) == "popup"
}

PasteResponseToTarget(text, targetHwnd, hooks := "") {
    global WINDOW_ACTIVATION_TIMEOUT, SLEEP_BEFORE_RESTORE, _outputRoutingHooks
    activeHooks := IsObject(hooks) ? hooks : _outputRoutingHooks
    if (IsObject(activeHooks) && activeHooks.Has("paste"))
        return !!activeHooks["paste"].Call(text, targetHwnd)
    target := "ahk_id " targetHwnd
    activated := false
    if (targetHwnd && WinExist(target)) {
        try {
            WinActivate(target)
            activated := WinWaitActive(target, , WINDOW_ACTIVATION_TIMEOUT)
        } catch {
            activated := false
        }
    }
    if !activated {
        errorOptions := IsSet(MSGBOX_ERROR) ? MSGBOX_ERROR : 16
        if CopyResponseToClipboard(text, activeHooks)
            NotifyOutputRouting("Error: Unable to activate the target window. The response is on the clipboard for manual paste.", , "", activeHooks)
        else
            NotifyOutputRouting("Error: Unable to activate the target window, and copying the response to the clipboard failed.", , errorOptions, activeHooks)
        return false
    }

    clipboardSnapshot := ClipboardAll()
    A_Clipboard := text
    ownedSequence := DllCall("GetClipboardSequenceNumber", "UInt")
    try {
        Send "^v"
        Sleep SLEEP_BEFORE_RESTORE
    } finally {
        if (DllCall("GetClipboardSequenceNumber", "UInt") = ownedSequence) {
            try A_Clipboard := clipboardSnapshot
        }
    }
    return true
}

;# Parse JSON more defensively for proxy/model quirks
LoadJsonResponse(data) {
    raw := Trim(data, " `t`r`n")

    ; Remove BOM if present
    if (SubStr(raw, 1, 1) = Chr(0xFEFF)) {
        raw := SubStr(raw, 2)
    }

    try {
        return Jxon_Load(&raw)
    } catch as firstError {
        ; If the transport added extra text before/after JSON, try to trim to the outer JSON object.
        trimmed := TrimToOuterJson(raw)
        if (trimmed != "") {
            try {
                return Jxon_Load(&trimmed)
            } catch {
                raw := trimmed
            }
        }

        ; If the model/proxy emitted raw control characters inside JSON strings,
        ; normalize them and try once more.
        repaired := EscapeJsonControlChars(raw)
        if (repaired != raw) {
            try {
                return Jxon_Load(&repaired)
            } catch {
                raw := repaired
            }
        }

        throw firstError
    }
}

;# Best-effort trim to a single top-level JSON object/array
TrimToOuterJson(text) {
    firstObj := InStr(text, "{")
    lastObj := InStr(text, "}",, -1)
    if (firstObj && lastObj && lastObj > firstObj)
        return SubStr(text, firstObj, lastObj - firstObj + 1)

    firstArr := InStr(text, "[")
    lastArr := InStr(text, "]",, -1)
    if (firstArr && lastArr && lastArr > firstArr)
        return SubStr(text, firstArr, lastArr - firstArr + 1)

    return ""
}

;# Escape raw control characters that appear inside JSON strings
EscapeJsonControlChars(text) {
    output := ""
    inString := false
    escapeNext := false

    Loop StrLen(text) {
        ch := SubStr(text, A_Index, 1)

        if (inString) {
            if (escapeNext) {
                output .= ch
                escapeNext := false
                continue
            }

            if (ch = "\") {
                output .= ch
                escapeNext := true
                continue
            }

            if (ch = '"') {
                inString := false
                output .= ch
                continue
            }

            if (ch = "`r") {
                output .= "\r"
                continue
            }

            if (ch = "`n") {
                output .= "\n"
                continue
            }

            if (ch = "`t") {
                output .= "\t"
                continue
            }
        } else if (ch = '"') {
            inString := true
        }

        output .= ch
    }

    return output
}

;# Main prompt handler - orchestrates the entire flow
PromptHandler(promptName, append := false, capturedInput := unset) {
    global _running, _startTime, _activeWin, _activeRequestContext
    global _requestMetrics, _lastInputAcquisitionMs, _waitCursorChanged
    ownsRequest := false

    try {

        if (_running) {
            ToolTip("Request already in progress. Please wait for it to complete.")
            SetTimer(() => ToolTip(), -TOOLTIP_CLEAR_DELAY)
            return
        }

        _running := true
        ownsRequest := true
        _startTime := A_TickCount
        _requestMetrics := Map("totalStart", A_TickCount, "input_ms", _lastInputAcquisitionMs, "review_ms", 0, "prepare_ms", 0, "api_ms", 0, "parse_ms", 0, "render_ms", 0, "cleanup_ms", 0, "retries", 0, "outcome", "completed", "finished", false)
        _lastInputAcquisitionMs := 0

        prompt := GetSetting(promptName, "prompt")
        promptEnd := GetSetting(promptName, "prompt_end")
        mode := GetSetting(promptName, "mode", GetSetting("settings", "default_mode"))

        ; Validate required settings
        if (mode == "" or mode == "default_mode") {
            MsgBox("Error: Mode not configured for prompt '" promptName "'.`n`nPlease check your settings.ini file.", , MSGBOX_ERROR)
            return
        }
        if (prompt == "" or prompt == "prompt") {
            MsgBox("Error: Prompt text not configured for '" promptName "'.`n`nPlease check your settings.ini file.", , MSGBOX_ERROR)
            return
        }

        try {
            input := IsSet(capturedInput) ? ValidateSelectedText(capturedInput) : GetTextFromClip()
        } catch {
            return
        }

        ; Optional: confirm/review before send (global or per-prompt override)
        confirmSetting := GetSetting(promptName, "confirm_before_send", GetSetting("settings", "confirm_before_send", "false"))
        confirm := (confirmSetting == 1) || (Type(confirmSetting) == "String" && StrLower(confirmSetting) == "true")
        if (confirm) {
            reviewStart := A_TickCount
            draft := ShowReviewBeforeSend(promptName, input)
            _requestMetrics["review_ms"] := A_TickCount - reviewStart
            if (draft.Has("cancelled") && draft["cancelled"]) {
                ; Restore focus to prior window
                if (_activeWin != "")
                    WinActivate "ahk_id " _activeWin
                return
            }

            promptName := draft["promptName"]
            prompt := draft["templateText"]
            input := draft["selectedText"]
            extraContext := draft["extraContext"]

            ; Re-resolve prompt-scoped settings based on selected template
            promptEnd := GetSetting(promptName, "prompt_end")
            mode := GetSetting(promptName, "mode", GetSetting("settings", "default_mode"))

            if (prompt == "" or prompt == "prompt") {
                MsgBox("Error: Prompt text not configured for '" promptName "'.`n`nPlease check your settings.ini file.", , MSGBOX_ERROR)
                return
            }

            if (extraContext != "") {
                input .= "`n`nExtra context:`n" extraContext
            }
        }

        ShowWaitTooltip()
        _waitCursorChanged := true
        SetSystemCursor(GetSetting("settings", "cursor_wait_file", "wait"))

        CallAPI(mode, promptName, prompt, input, promptEnd)

    } catch as err {
        MsgBox Format("{1}: {2}.`n`nFile:`t{3}`nLine:`t{4}`nWhat:`t{5}", type(err), err.Message, err.File, err.Line, err.What), , 16
    } finally {
        if (ownsRequest && !IsObject(_activeRequestContext))
            FinalizeRequest(IsObject(_requestMetrics) ? _requestMetrics.Get("outcome", "aborted") : "aborted")
    }
}

FinalizeRequest(outcome := "completed") {
    global _running, _requestMetrics, _waitCursorChanged
    cleanupStart := A_TickCount
    _running := false
    ClearWaitTooltip()
    if _waitCursorChanged {
        RestoreCursor()
        _waitCursorChanged := false
    }
    FinishRequestMetrics(outcome, cleanupStart)
}

FinishRequestMetrics(outcome, cleanupStart := 0) {
    global _requestMetrics
    if !IsObject(_requestMetrics) || _requestMetrics["finished"]
        return
    _requestMetrics["outcome"] := outcome
    if cleanupStart
        _requestMetrics["cleanup_ms"] := A_TickCount - cleanupStart
    LogDebug Format("request_metrics outcome={} input_ms={} review_ms={} prepare_ms={} api_ms={} parse_ms={} render_ms={} cleanup_ms={} total_ms={} retries={}", outcome, _requestMetrics.Get("input_ms", 0), _requestMetrics.Get("review_ms", 0), _requestMetrics.Get("prepare_ms", 0), _requestMetrics.Get("api_ms", 0), _requestMetrics.Get("parse_ms", 0), _requestMetrics.Get("render_ms", 0), _requestMetrics.Get("cleanup_ms", 0), A_TickCount - _requestMetrics.Get("totalStart", A_TickCount), _requestMetrics.Get("retries", 0))
    _requestMetrics["finished"] := true
    _requestMetrics := ""
}
