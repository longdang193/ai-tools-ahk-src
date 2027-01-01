; API.ahk - OpenAI/Azure API client
; Part of ai-tools-ahk - https://github.com/ecornell/ai-tools-ahk

;# Globals (shared with main script)
global _running := false
global _activeRequestContext := ""
global _requestMetrics := ""
global _apiDispatchHook := ""
global _waitCursorChanged := false

;# Detect API provider based on endpoint URL
DetectProvider(endpoint) {
    endpoint := StrLower(endpoint)

    ; Match the official HTTPS host, not a path or lookalike domain. A
    ; DeepSeek key must never be selected for an unrelated custom endpoint.
    if RegExMatch(endpoint, "^https://api\.deepseek\.com(?::443)?/")
        return "deepseek"
    if (InStr(endpoint, "generativelanguage.googleapis.com")) {
        return "gemini"
    } else if (InStr(endpoint, "openai.azure.com")) {
        return "azure"
    } else {
        return "openai"
    }
}

GetProviderKeyField(provider) {
    switch provider {
        case "gemini": return "default_api_key_gemini"
        case "deepseek": return "default_api_key_deepseek"
        default: return "default_api_key"
    }
}

GetProviderAuthHeaders(provider, apiKey) {
    headers := Map()
    if (provider == "gemini") {
        headers["x-goog-api-key"] := apiKey
    } else {
        headers["Authorization"] := "Bearer " apiKey
        if (provider == "azure")
            headers["api-key"] := apiKey
    }
    return headers
}

ResolveProviderEndpoint(endpoint, provider, model := "") {
    if (provider != "gemini")
        return endpoint
    if !InStr(endpoint, "{model}")
        throw Error("Gemini endpoint must contain the {model} placeholder")
    return StrReplace(endpoint, "{model}", Trim(String(model), '"'))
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
        promptVal := GetSetting(promptName, key, promptName = "vocabulary_capture" && key = "max_tokens" ? 3000 : "")
        params[key] := (promptVal != "" && promptVal != key) ? promptVal : modeVal
    }

    return params
}

;# Build request body for API call
GetBody(mode, promptName, prompt, input, promptEnd, modelOverride := unset) {
    body := Map()

    ; Get all parameters efficiently in one call
    params := GetBodyParams(mode, promptName)

    model := IsSet(modelOverride) ? modelOverride : params["model"]
    max_tokens := params["max_tokens"]
    temperature := params["temperature"]
    frequency_penalty := ValidateProviderNumber(params["frequency_penalty"], "frequency_penalty", -2, 2, "")
    presence_penalty := ValidateProviderNumber(params["presence_penalty"], "presence_penalty", -2, 2, "")
    top_p := params["top_p"]
    stop := params["stop"]
    bestOf := params["best_of"]

    ;; validate model is set and not a placeholder
    if (!IsValidSetting(model, "model")) {
        throw Error("Model not configured for mode '" mode "'")
    }

    ;; validate numeric settings
    max_tokens := ValidateProviderInteger(max_tokens, "max_tokens", 1, DEFAULT_MAX_TOKENS)
    temperature := ValidateProviderNumber(temperature, "temperature", 0, 2, DEFAULT_TEMPERATURE)
    top_p := ValidateProviderNumber(top_p, "top_p", 0, 1, DEFAULT_TOP_P)
    if (bestOf != "")
        throw Error("The configured best_of parameter is not supported by chat completion endpoints")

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
    if (frequency_penalty != "")
        body["frequency_penalty"] := frequency_penalty
    if (presence_penalty != "")
        body["presence_penalty"] := presence_penalty
    body["top_p"] := top_p
    body["model"] := model
    if (stop != "")
        body["stop"] := stop

    ; DeepSeek's current Chat Completions models enable thinking by default.
    ; Explicitly disable it by default for latency-sensitive personal tasks;
    ; an independent profile or prompt can opt in. Other providers never
    ; receive this provider-specific parameter.
    if DetectProvider(GetSetting(mode, "endpoint")) = "deepseek" {
        effort := StrLower(Trim(String(GetSetting(promptName, "reasoning_effort", GetSetting(mode, "reasoning_effort", "none")))))
        if effort = ""
            effort := "none"
        if !RegExMatch(effort, "^(none|low|high|max)$")
            throw Error("DeepSeek reasoning_effort must be none, low, high or max")
        body["reasoning_effort"] := effort
    }
    return body
}

;# Build request body for Gemini API call
GetBodyGemini(mode, promptName, prompt, input, promptEnd, modelOverride := unset) {
    body := Map()
    params := GetBodyParams(mode, promptName)

    model := IsSet(modelOverride) ? modelOverride : params["model"]
    max_tokens := params["max_tokens"]
    temperature := params["temperature"]
    top_p := params["top_p"]
    stop := params["stop"]

    ;; validate model
    if (!IsValidSetting(model, "model")) {
        throw Error("Model not configured for mode '" mode "'")
    }

    ;; validate numeric settings with defaults
    if (params["frequency_penalty"] != "" || params["presence_penalty"] != "" || params["best_of"] != "")
        throw Error("frequency_penalty, presence_penalty, and best_of are not supported by Gemini")
    max_tokens := ValidateProviderInteger(max_tokens, "max_tokens", 1, DEFAULT_MAX_TOKENS)
    temperature := ValidateProviderNumber(temperature, "temperature", 0, 2, DEFAULT_TEMPERATURE)
    top_p := ValidateProviderNumber(top_p, "top_p", 0, 1, DEFAULT_TOP_P)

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
    if (thinkingBudget != "") {
        thinkingBudget := ValidateProviderInteger(thinkingBudget, "thinking_budget", -1, 0)
        thinkingConfig := Map()
        thinkingConfig["thinkingBudget"] := thinkingBudget
        body["thinkingConfig"] := thinkingConfig
    }

    return body
}

; Only explicit image consumers add multimodal content to the existing body.
APIAttachImage(body, provider, image) {
    if !(image is Map) || image.Get("mime", "") != "image/png" || Type(image.Get("data", 0)) != "String"
        || StrLen(image["data"]) < 12 || StrLen(image["data"]) > 11184812
        throw Error("Invalid or oversized image payload.")
    if provider = "gemini" {
        body["contents"][1]["parts"].Push(Map("inline_data",Map("mime_type",image["mime"],"data",image["data"])))
    } else {
        messages := body["messages"], user := messages[messages.Length]
        user["content"] := [Map("type","text","text",user["content"]), Map("type","image_url","image_url",Map("url","data:" image["mime"] ";base64," image["data"]))]
    }
}

ValidateProviderNumber(value, name, minimum, maximum, fallback) {
    if (value == "")
        return fallback
    if (!IsNumber(value) || Number(value) < minimum || Number(value) > maximum)
        throw Error("Invalid " name " value: expected a number from " minimum " to " maximum)
    return Number(value)
}

ValidateProviderInteger(value, name, minimum, fallback, maximum := "") {
    if (value == "")
        return fallback
    if (!IsNumber(value) || Number(value) < minimum || (maximum != "" && Number(value) > maximum) || Mod(Number(value), 1) != 0)
        throw Error("Invalid " name " value: expected an integer of at least " minimum (maximum != "" ? " and at most " maximum : ""))
    return Integer(value)
}

; Image data URIs can be megabytes. Keep base64 in the standard JSON
; string path but omit the optional forward-slash escape pass.
; Text requests retain the exact legacy serialization.
APISerializeBody(body, imageRequest := false) => Jxon_dump(body, "", 1, !imageRequest)

;# Prepare and dispatch one asynchronous API request
CallAPI(mode, promptName, prompt, input, promptEnd, originalSource := unset, outputSource := unset, targetContext := unset, resultHandler := unset, cancelHandler := unset, imagePayload := unset, failureHandler := unset) {
    global _activeRequestContext, _requestMetrics, _activeWin, _activeTargetContext, _displayResponse, _startTime
    prepareStart := A_TickCount
    try {
        endpoint := GetSetting(mode, "endpoint")
        provider := DetectProvider(endpoint)
        if IsSet(imagePayload) {
            model := imagePayload["model"]
            body := provider = "gemini" ? GetBodyGemini(mode,promptName,prompt,input,promptEnd,model) : GetBody(mode,promptName,prompt,input,promptEnd,model)
            APIAttachImage(body,provider,imagePayload)
        } else
            body := provider == "gemini" ? GetBodyGemini(mode, promptName, prompt, input, promptEnd) : GetBody(mode, promptName, prompt, input, promptEnd)
    } catch as e {
        if IsObject(_requestMetrics) {
            _requestMetrics["prepare_ms"] := A_TickCount - prepareStart
            _requestMetrics["outcome"] := "configuration_error"
        }
        APIReportFailure(IsSet(failureHandler) ? failureHandler : "", "AI provider configuration is invalid. Check settings.ini.", "Error: " e.Message "`n`nPlease check your settings.ini file.")
        return
    }

    apiKeyFieldName := GetProviderKeyField(provider)
    defaultApiKey := GetSetting("settings", apiKeyFieldName)
    apiKey := GetSetting(mode, "api_key", defaultApiKey)
    timeout := GetSetting("settings", "timeout", DEFAULT_API_TIMEOUT)
    connectTimeout := GetSetting("settings", "connect_timeout", DEFAULT_CONNECT_TIMEOUT)
    sendTimeout := GetSetting("settings", "send_timeout", DEFAULT_SEND_TIMEOUT)
    maxRetries := ClampNumber(GetSetting("settings", "max_retries", 2), 0, 5, 2)
    retryInitialDelay := ClampNumber(GetSetting("settings", "retry_initial_delay", 1000), 100, 30000, 1000)
    retryMaxDelay := ClampNumber(GetSetting("settings", "retry_max_delay", 8000), retryInitialDelay, 60000, 8000)
    requestDeadline := ClampNumber(GetSetting("settings", "request_deadline", 300000), 1000, 1800000, 300000)

    if !IsValidSetting(endpoint, "endpoint") {
        if IsObject(_requestMetrics) {
            _requestMetrics["prepare_ms"] := A_TickCount - prepareStart
            _requestMetrics["outcome"] := "configuration_error"
        }
        APIReportFailure(IsSet(failureHandler) ? failureHandler : "", "API endpoint is not configured. Check settings.ini.", "Error: API endpoint not configured for mode '" mode "'.`n`nPlease check your settings.ini file.")
        return
    }
    if !IsValidSetting(apiKey, apiKeyFieldName) {
        if IsObject(_requestMetrics) {
            _requestMetrics["prepare_ms"] := A_TickCount - prepareStart
            _requestMetrics["outcome"] := "configuration_error"
        }
        APIReportFailure(IsSet(failureHandler) ? failureHandler : "", "API key is not configured. Check settings.ini.", "Error: API key not configured.`n`nPlease check your settings.ini file.")
        return
    }

    apiEndpoint := endpoint
    if (provider == "gemini") {
        resolvedParams := GetBodyParams(mode, promptName)
        try apiEndpoint := ResolveProviderEndpoint(endpoint, provider, IsSet(imagePayload) ? imagePayload["model"] : resolvedParams["model"])
        catch as e {
            if IsObject(_requestMetrics) {
                _requestMetrics["prepare_ms"] := A_TickCount - prepareStart
                _requestMetrics["outcome"] := "configuration_error"
            }
            APIReportFailure(IsSet(failureHandler) ? failureHandler : "", "AI provider configuration is invalid. Check settings.ini.", "Error: " e.Message "`n`nPlease check your settings.ini file.")
            return
        }
    }
    bodyJson := APISerializeBody(body, IsSet(imagePayload))
    if IsObject(_requestMetrics)
        _requestMetrics["prepare_ms"] := A_TickCount - prepareStart
    responseType := GetSetting(promptName, "response_type", "")
    explicitPopup := IsExplicitPopupResponseType(responseType)
    sourceText := IsSet(originalSource) ? originalSource : input
    outputText := IsSet(outputSource) ? outputSource : sourceText
    capturedTarget := IsSet(targetContext) ? targetContext : _activeTargetContext
    if !IsObject(capturedTarget)
        capturedTarget := CaptureTargetContext(_activeWin)

    context := Map(
        "mode", mode,
        "resultHandler", IsSet(resultHandler) ? resultHandler : "",
        "cancelHandler", IsSet(cancelHandler) ? cancelHandler : "",
        "failureHandler", IsSet(failureHandler) ? failureHandler : "",
        "promptName", promptName,
        "input", input,
        "apiInput", input,
        "originalSource", sourceText,
        "outputSource", outputText,
        "targetHwnd", _activeWin,
        "targetContext", capturedTarget,
        "replaceSelected", GetSetting(promptName, "replace_selected"),
        "responseStart", GetSetting(promptName, "response_start", ""),
        "responseEnd", GetSetting(promptName, "response_end", ""),
        "explicitPopup", explicitPopup,
        "showPopup", _displayResponse || explicitPopup,
        "unverifiedTargetPolicy", StrLower(Trim(String(GetSetting("settings", "unverified_target_policy", "popup")))),
        "provider", provider,
        "endpoint", apiEndpoint,
        "apiKey", apiKey,
        "bodyJson", bodyJson,
        "imageRequest", IsSet(imagePayload),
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
    _startTime := context["apiStart"]
    ShowWaitTooltip()
    BeginRequestAttempt(context)
}

; WinHTTP exposes an explicit redirect policy. Restrict this transport to image
; requests so existing text request behavior remains unchanged.
APICreateTransport(endpoint, imageRequest := false) {
    req := ComObject(imageRequest ? "WinHttp.WinHttpRequest.5.1" : "Msxml2.ServerXMLHTTP")
    req.open("POST", endpoint, true)
    if imageRequest
        req.Option[6] := false ; WinHttpRequestOption_EnableRedirects
    return req
}

APIRequestReady(req, imageRequest := false) {
    ; A zero-second async wait polls WinHTTP without blocking the GUI thread.
    return imageRequest ? !!req.WaitForResponse(0) : req.readyState = 4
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
        req := APICreateTransport(context["endpoint"], context.Get("imageRequest", false))
        req.SetRequestHeader("Content-Type", "application/json")
        authHeaders := GetProviderAuthHeaders(context["provider"], context["apiKey"])
        for headerName, headerValue in authHeaders
            req.SetRequestHeader(headerName, headerValue)
        remaining := context["deadlineTick"] - A_TickCount
        req.SetTimeouts(Min(HTTP_RESOLVE_TIMEOUT, remaining), Min(context["connectTimeout"] * 1000, remaining), Min(context["sendTimeout"] * 1000, remaining), Min(context["timeout"] * 1000, remaining))
        ; A hotkey could interrupt preparation or async send. Never arm a stale timer.
        if context["terminal"] || _activeRequestContext != context
            return
        context["request"] := req
        context["sendStarted"] := true
        req.send(context["bodyJson"] "")
        if context["terminal"] || _activeRequestContext != context
            return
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
        if !APIRequestReady(req, context.Get("imageRequest", false))
            return
        status := req.status
        data := req.responseText
        if context.Get("imageRequest", false) && StrLen(data) > 400000 {
            CompleteAPIRequest(context, "Image response exceeded the size limit.")
            return
        }
        if ShouldRetryHttpStatus(status) {
            retryAfter := 0
            try retryAfter := ParseRetryAfter(req.getResponseHeader("Retry-After"))
            ScheduleAPIRequestRetry(context, "The provider is rate limiting this request.", retryAfter)
        } else if (status >= 200 && status < 300) {
            CompleteAPIRequest(context, "", data, status)
        } else {
            errorMessage := "API request failed with HTTP status " status "."
            if context.Get("imageRequest",false) {
                if status >= 300 && status < 400
                    errorMessage .= " Image redirects are blocked. Configure the final provider endpoint and retry explicitly."
                else if status=400 || status=415 || status=422
                    errorMessage .= " Verify the configured model accepts image input; no text-only fallback was sent."
                else if status=413
                    errorMessage .= " Crop a smaller image region."
            }
            CompleteAPIRequest(context,errorMessage)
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

; Opt-in structured requests own their error UI and recovery. All other
; callers keep the existing message boxes. Do not send provider bodies or
; API keys to a failure callback.
APIReportFailure(handler, reason, legacyMessage, options := unset) {
    if IsObject(handler) {
        try {
            handler.Call(reason)
            return
        }
    }
    MsgBox(legacyMessage,,IsSet(options)?options:GetMsgBoxErrorOption())
}

CompleteAPIRequest(context, errorMessage := "", data := "", status := 0, abortRequest := false) {
    global _activeRequestContext, _requestMetrics, _running
    if (context["terminal"])
        return
    context["terminal"] := true
    if context.Get("imageRequest", false)
        context["bodyJson"] := ""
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
            APIReportFailure(context.Get("failureHandler", ""), "Response processing failed.", "Response processing failed: " e.Message)
            FinalizeRequest("processing_error")
        }
    } else {
        if (errorMessage == "Request cancelled.") {
            FinalizeRequest("cancelled")
            callback := context.Get("cancelHandler", "")
            if IsObject(callback)
                try callback.Call()
            ; Separate tooltip ID so the old dismissal cannot erase a new request.
            ToolTip("Request cancelled.", , , 2)
            SetTimer(() => ToolTip(, , , 2), -GetTooltipClearDelayMs())
        } else {
            APIReportFailure(context.Get("failureHandler", ""), errorMessage, "Error: " errorMessage)
            FinalizeRequest("error")
        }
    }
}

CanCancelActiveRequest(*) {
    global _activeRequestContext
    return IsObject(_activeRequestContext) && !_activeRequestContext.Get("terminal", true)
}

CancelActiveRequest(*) {
    global _activeRequestContext
    if CanCancelActiveRequest()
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
    global _requestMetrics, _outputRoutingHooks
    parseStart := A_TickCount

    try {

        try {
            var := LoadJsonResponse(data)
        } catch as e {
            if IsObject(_requestMetrics) {
                _requestMetrics["outcome"] := "parse_error"
                _requestMetrics["parse_ms"] := A_TickCount - parseStart
            }
            LogDebug "Error: Failed to parse API response JSON: " e.Message
            APIReportFailure(IsObject(requestContext)?requestContext.Get("failureHandler", ""):"", "The provider returned invalid JSON.", "Error: Invalid response from API. Unable to parse JSON.`n`nParser: " e.Message, 16)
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

                text := ExtractGeminiFinalText(candidates[1])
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
            if IsObject(_requestMetrics) {
                _requestMetrics["outcome"] := "content_error"
                _requestMetrics["parse_ms"] := A_TickCount - parseStart
            }
            LogDebug "Error: Failed to extract content from API response: " e.Message
            APIReportFailure(IsObject(requestContext)?requestContext.Get("failureHandler", ""):"", "The provider returned an invalid or empty response structure.", "Error: Invalid API response structure.`n`nDetails: " e.Message, 16)
            return
        }

        if text == "" {
            if IsObject(_requestMetrics) {
                _requestMetrics["outcome"] := "empty_response"
                _requestMetrics["parse_ms"] := A_TickCount - parseStart
            }
            APIReportFailure(IsObject(requestContext)?requestContext.Get("failureHandler", ""):"", "The provider returned no generated text.", "No text was generated. Consider modifying your input.", 0)
            return
        }

        if IsObject(_requestMetrics)
            _requestMetrics["parse_ms"] := A_TickCount - parseStart
        ; Explicit structured consumer bypasses text formatting, popup and paste routes.
        if IsObject(requestContext) && IsObject(requestContext.Get("resultHandler", "")) {
            requestContext["resultHandler"].Call(text, responseTruncated)
            return
        }
        if (responseTruncated && MsgBox("The provider stopped at its output limit. The response may be incomplete. Continue?", "Incomplete response", "YesNo Icon!") = "No") {
            if IsObject(_requestMetrics)
                _requestMetrics["outcome"] := "truncated_declined"
            return
        }

        ;; Clean up response text
        text := StrReplace(text, '`r', "") ; remove carriage returns
        replaceSelected := IsObject(requestContext) ? requestContext["replaceSelected"] : GetSetting(promptName, "replace_selected")
        sourceText := IsObject(requestContext) ? requestContext.Get("outputSource", input) : input
        responseStart := IsObject(requestContext) && requestContext.Has("responseStart") ? requestContext["responseStart"] : GetSetting(promptName, "response_start", "")
        responseEnd := IsObject(requestContext) && requestContext.Has("responseEnd") ? requestContext["responseEnd"] : GetSetting(promptName, "response_end", "")
        text := FormatResponseOutput(text, replaceSelected, sourceText, responseStart, responseEnd)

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
            targetContext := IsObject(requestContext) ? requestContext.Get("targetContext", "") : ""
            policy := IsObject(requestContext) ? requestContext.Get("unverifiedTargetPolicy", "popup") : "popup"
            delivery := IsObject(_outputRoutingHooks) && _outputRoutingHooks.Has("paste")
                ? "paste"
                : GetTargetDeliveryDecision(targetContext, policy, "", targetHwnd)
            if (delivery == "popup") {
                if !ShowResponseWindow(text, targetHwnd, true) {
                    if IsObject(_requestMetrics)
                        _requestMetrics["outcome"] := "target_recovery_error"
                } else if IsObject(_requestMetrics) {
                    _requestMetrics["outcome"] := "target_recovered_popup"
                }
            } else if (delivery == "clipboard") {
                if CopyResponseToClipboard(text)
                    NotifyOutputRouting("The original selection could not be verified. The response is on the clipboard for recovery.")
                else {
                    NotifyOutputRouting("The original selection could not be verified, and copying the response failed.", , GetMsgBoxErrorOption())
                    if IsObject(_requestMetrics)
                        _requestMetrics["outcome"] := "target_recovery_error"
                }
            } else if !PasteResponseToTarget(text, targetHwnd, "", targetContext, policy) && IsObject(_requestMetrics) {
                _requestMetrics["outcome"] := "paste_target_error"
            }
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

ExtractGeminiFinalText(candidate) {
    if !candidate.Has("content") || !candidate["content"].Has("parts")
        throw Error("Missing content parts in Gemini response")
    text := ""
    for _, part in candidate["content"]["parts"] {
        ; Gemini marks internal reasoning with thought=true. Preserve only
        ; user-facing text parts, in provider-defined order.
        if (part.Has("thought") && part["thought"])
            continue
        if (part.Has("text"))
            text .= part["text"]
    }
    return text
}

FormatResponseOutput(text, replaceSelected, sourceText, responseStart := "", responseEnd := "") {
    if (StrLower(String(replaceSelected)) == "false")
        return sourceText . responseStart . text . responseEnd
    while SubStr(text, 1, 1) == '`n'
        text := SubStr(text, 2)
    text := Trim(text, " `t`r`n")
    if (StrLen(text) > 1 && SubStr(text, 1, 1) == '"' && SubStr(text, StrLen(text), 1) == '"')
        text := SubStr(text, 2, StrLen(text) - 2)
    return text
}

; Return paste only when the user explicitly permits an unverifiable selection.
; Window/process/control checks can detect a changed target, but cannot prove
; that the exact original selection is still present.
GetTargetDeliveryDecision(targetContext, policy := "popup", hooks := "", targetHwnd := 0) {
    state := "unverified"
    if (IsObject(hooks) && hooks.Has("targetState")) {
        try state := hooks["targetState"].Call(targetContext)
        catch
            state := "unverified"
    } else {
        hwnd := IsObject(targetContext) ? targetContext.Get("hwnd", targetHwnd) : targetHwnd
        if hwnd {
            target := "ahk_id " hwnd
            try {
                if !WinExist(target)
                    state := "changed"
                else if (IsObject(targetContext) && targetContext.Get("pid", 0) && WinGetPID(target) != targetContext["pid"])
                    state := "changed"
                else if (IsObject(targetContext) && targetContext.Get("class", "") != "" && WinGetClass(target) != targetContext["class"])
                    state := "changed"
                else if (IsObject(targetContext) && targetContext.Get("controlHwnd", 0)) {
                    controlName := ControlGetFocus(target)
                    focusedHwnd := controlName != "" ? ControlGetHwnd(controlName, target) : 0
                    state := focusedHwnd && focusedHwnd != targetContext["controlHwnd"] ? "changed" : "unverified"
                }
            } catch {
                state := "unverified"
            }
        }
    }

    if (state == "changed")
        return "popup"
    policy := StrLower(Trim(String(policy)))
    return policy == "paste" ? "paste" : (policy == "clipboard" ? "clipboard" : "popup")
}

PasteResponseToTarget(text, targetHwnd, hooks := "", targetContext := "", policy := "popup") {
    global WINDOW_ACTIVATION_TIMEOUT, SLEEP_BEFORE_RESTORE, _outputRoutingHooks
    activeHooks := IsObject(hooks) ? hooks : _outputRoutingHooks
    if (IsObject(activeHooks) && activeHooks.Has("paste"))
        return !!activeHooks["paste"].Call(text, targetHwnd)
    if (targetHwnd && GetTargetDeliveryDecision(targetContext, policy, "", targetHwnd) != "paste") {
        if CopyResponseToClipboard(text, activeHooks)
            NotifyOutputRouting("The original selection could not be verified. The response is on the clipboard for recovery.", , "", activeHooks)
        else
            NotifyOutputRouting("The original selection could not be verified, and copying the response failed.", , GetMsgBoxErrorOption(), activeHooks)
        return false
    }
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

    ; Recheck after activation and immediately before taking clipboard ownership.
    if (GetTargetDeliveryDecision(targetContext, policy, "", targetHwnd) != "paste") {
        if CopyResponseToClipboard(text, activeHooks)
            NotifyOutputRouting("The original selection changed or could not be verified. The response is on the clipboard for recovery.", , "", activeHooks)
        else
            NotifyOutputRouting("The original selection changed or could not be verified, and copying the response failed.", , GetMsgBoxErrorOption(), activeHooks)
        return false
    }

    clipboardSnapshot := ClipboardAll()
    A_Clipboard := text
    ownedSequence := DllCall("GetClipboardSequenceNumber", "UInt")
    try {
        Send "^v"
        Sleep SLEEP_BEFORE_RESTORE
    } finally {
        RestoreClipboardIfOwned(clipboardSnapshot, ownedSequence)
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
GetMsgBoxErrorOption() {
    global MSGBOX_ERROR
    return IsSet(MSGBOX_ERROR) ? MSGBOX_ERROR : 16
}

GetTooltipClearDelayMs() {
    global TOOLTIP_CLEAR_DELAY
    return IsSet(TOOLTIP_CLEAR_DELAY) ? TOOLTIP_CLEAR_DELAY : 2000
}

FormatCaptureFailureReason(reason) {
    switch reason {
        case "missing_target":
            return "No active target window found"
        case "target_changed":
            return "Active target window changed during capture"
        case "copy_failed":
            return "Copy command failed"
        case "clipboard_owner_mismatch":
            return "Clipboard update came from a different window"
        case "clipboard_read_failed":
            return "Unable to read clipboard contents"
        case "clipboard_unstable":
            return "Clipboard changed repeatedly during read"
        case "capture_timeout":
            return "Clipboard text was not ready before the capture deadline"
        case "no_clipboard_update", "":
            return "No text selected"
        default:
            return reason
    }
}

ApplyCaptureContextToMetrics(capture, &requestTargetContext) {
    global _requestMetrics, _activeWin
    global _lastInputAcquisitionMs, _lastInputAcquisitionStart, _activeTargetContext
    if !IsObject(capture)
        return
    if (capture.Has("elapsedMs"))
        _requestMetrics["input_ms"] := capture["elapsedMs"]
    if (capture.Has("startedAt") && capture["startedAt"])
        _requestMetrics["totalStart"] := capture["startedAt"]
    if (capture.Has("targetContext") && IsObject(capture["targetContext"])) {
        requestTargetContext := capture["targetContext"]
        if (requestTargetContext.Get("hwnd", 0))
            _activeWin := requestTargetContext["hwnd"]
    }
    _lastInputAcquisitionMs := 0
    _lastInputAcquisitionStart := 0
    _activeTargetContext := ""
}

ConsumeCaptureResult(capture) {
    if (!capture.Get("ok", false))
        throw Error(FormatCaptureFailureReason(capture.Get("reason", "")))
    return ValidateSelectedText(capture.Get("text", ""))
}

PromptHandler(promptName, append := false, capturedInput := unset, capturedTargetContext := unset) {
    global _running, _startTime, _activeWin, _activeRequestContext
    global _requestMetrics, _lastInputAcquisitionMs, _lastInputAcquisitionStart, _activeTargetContext, _waitCursorChanged
    global _apiDispatchHook
    ownsRequest := false

    try {

        if (_running) {
            LogDebug("request_metrics outcome=overlap total_ms=0")
            ShowBusyTooltip()

            return
        }

        _running := true
        ownsRequest := true
        captureIsMap := IsSet(capturedInput) && IsObject(capturedInput)
        captureEvidence := captureIsMap ? capturedInput : ""
        captureStartedAt := (captureIsMap && capturedInput.Has("startedAt") && capturedInput["startedAt"]) ? capturedInput["startedAt"] : _lastInputAcquisitionStart
        captureElapsedMs := (captureIsMap && capturedInput.Has("elapsedMs")) ? capturedInput["elapsedMs"] : _lastInputAcquisitionMs
        actionStart := captureStartedAt ? captureStartedAt : A_TickCount
        _startTime := actionStart
        _requestMetrics := Map("totalStart", actionStart, "input_ms", captureElapsedMs, "review_ms", 0, "prepare_ms", 0, "api_ms", 0, "parse_ms", 0, "render_ms", 0, "cleanup_ms", 0, "retries", 0, "outcome", "completed", "finished", false)
        _lastInputAcquisitionMs := 0
        _lastInputAcquisitionStart := 0

        requestTargetContext := ""
        if (IsSet(capturedTargetContext) && IsObject(capturedTargetContext)) {
            requestTargetContext := capturedTargetContext
        } else if (captureIsMap && capturedInput.Has("targetContext") && IsObject(capturedInput["targetContext"])) {
            requestTargetContext := capturedInput["targetContext"]
        } else if (IsObject(_activeTargetContext)) {
            requestTargetContext := _activeTargetContext
        }
        _activeTargetContext := ""
        if (IsObject(requestTargetContext) && requestTargetContext.Get("hwnd", 0))
            _activeWin := requestTargetContext["hwnd"]

        prompt := GetSetting(promptName, "prompt")
        promptEnd := GetSetting(promptName, "prompt_end")
        mode := GetSetting(promptName, "mode", GetSetting("settings", "default_mode"))

        ; Validate required settings
        if (mode == "" or mode == "default_mode") {
            _requestMetrics["outcome"] := "validation_error"
            MsgBox("Error: Mode not configured for prompt '" promptName "'.`n`nPlease check your settings.ini file.", , GetMsgBoxErrorOption())
            return
        }
        if (prompt == "" or prompt == "prompt") {
            _requestMetrics["outcome"] := "validation_error"
            MsgBox("Error: Prompt text not configured for '" promptName "'.`n`nPlease check your settings.ini file.", , GetMsgBoxErrorOption())
            return
        }

        try {
            if (captureIsMap) {
                input := ConsumeCaptureResult(capturedInput)
            } else if (IsSet(capturedInput)) {
                input := ValidateSelectedText(capturedInput)
            } else {
                freshCapture := CaptureExistingSelection()
                captureEvidence := freshCapture
                ApplyCaptureContextToMetrics(freshCapture, &requestTargetContext)
                input := IsObject(freshCapture) ? ConsumeCaptureResult(freshCapture) : ValidateSelectedText(freshCapture)
            }



        } catch as e {
            _requestMetrics["outcome"] := "input_error"
            NotifyOutputRouting("Unable to capture input: " e.Message)
            return
        }
        originalSource := input
        outputSource := input
        apiInput := input

        ; Optional: confirm/review before send (global or per-prompt override)
        confirmSetting := GetSetting(promptName, "confirm_before_send", GetSetting("settings", "confirm_before_send", "false"))
        confirm := (confirmSetting == 1) || (Type(confirmSetting) == "String" && StrLower(confirmSetting) == "true")
        allowUnverifiedOwner := GetSetting("settings", "allow_unverified_clipboard_owner", false)
        allowUnverifiedOwner := (allowUnverifiedOwner == true || allowUnverifiedOwner == 1 || (Type(allowUnverifiedOwner) == "String" && StrLower(allowUnverifiedOwner) == "true"))
        if (IsObject(captureEvidence) && ShouldReviewUnverifiedClipboardOwner(captureEvidence, allowUnverifiedOwner))
            confirm := true
        if (confirm) {
            reviewStart := A_TickCount
            try draft := ShowReviewBeforeSend(promptName, input)
            catch as e {
                _requestMetrics["outcome"] := "review_unavailable"
                NotifyOutputRouting("Unable to review captured input: " e.Message)
                return
            }
            _requestMetrics["review_ms"] := A_TickCount - reviewStart
            if (draft.Has("cancelled") && draft["cancelled"]) {
                _requestMetrics["outcome"] := "cancelled"
                ; Restore focus to prior window
                RestoreTargetFocusIfAvailable(_activeWin)
                return
            }

            promptName := draft["promptName"]
            prompt := draft["templateText"]
            input := draft["selectedText"]
            outputSource := input
            apiInput := input
            extraContext := draft["extraContext"]

            ; Re-resolve prompt-scoped settings based on selected template
            promptEnd := GetSetting(promptName, "prompt_end")
            mode := GetSetting(promptName, "mode", GetSetting("settings", "default_mode"))

            if (prompt == "" or prompt == "prompt") {
                _requestMetrics["outcome"] := "validation_error"
                MsgBox("Error: Prompt text not configured for '" promptName "'.`n`nPlease check your settings.ini file.", , GetMsgBoxErrorOption())
                return
            }

            if (extraContext != "")
                apiInput .= "`n`nExtra context:`n" extraContext
        }

        _waitCursorChanged := true
        SetSystemCursor(GetSetting("settings", "cursor_wait_file", "wait"))

        if (IsObject(_apiDispatchHook) && _apiDispatchHook.Has("callApi"))
            _apiDispatchHook["callApi"].Call(mode, promptName, prompt, apiInput, promptEnd, originalSource, outputSource, requestTargetContext)
        else
            CallAPI(mode, promptName, prompt, apiInput, promptEnd, originalSource, outputSource, requestTargetContext)

    } catch as err {
        if IsObject(_requestMetrics)
            _requestMetrics["outcome"] := "processing_error"
        MsgBox Format("{1}: {2}.`n`nFile:`t{3}`nLine:`t{4}`nWhat:`t{5}", type(err), err.Message, err.File, err.Line, err.What), , 16
    } finally {
        if (ownsRequest && !IsObject(_activeRequestContext))
            FinalizeRequest(IsObject(_requestMetrics) ? _requestMetrics.Get("outcome", "aborted") : "aborted")
    }
}

RestoreTargetFocusIfAvailable(targetHwnd, hooks := "") {
    if !targetHwnd
        return false
    exists := false
    try {
        if (IsObject(hooks) && hooks.Has("windowExists"))
            exists := !!hooks["windowExists"].Call(targetHwnd)
        else
            exists := !!WinExist("ahk_id " targetHwnd)
        if !exists
            return false
        if (IsObject(hooks) && hooks.Has("activateWindow"))
            hooks["activateWindow"].Call(targetHwnd)
        else
            WinActivate("ahk_id " targetHwnd)
        return true
    } catch {
        return false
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
