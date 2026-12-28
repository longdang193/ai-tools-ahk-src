; Utils.ahk - Utility functions for logging, tooltips, and helpers
; Part of ai-tools-ahk - https://github.com/ecornell/ai-tools-ahk

;# Globals (shared with main script)
global _waitTooltipActive := false
global _startTime := 0
global _outputRoutingHooks := ""

;# Check if a Map object is empty
MapIsEmpty(m) {
    if (!IsObject(m))
        return true
    for k, v in m
        return false
    return true
}

;# Show wait tooltip with elapsed time
ShowWaitTooltip() {
    global _running, _startTime, _waitTooltipActive, WAIT_TOOLTIP_UPDATE_INTERVAL

    if (_running) {
        ToolTip(, , , 2) ; dismiss a previous cancellation notice
        _waitTooltipActive := true
        SuppressNextWaitCursor(!IsWaitCursorEnabled())
        elapsedTime := (A_TickCount - _startTime) / 1000
        ToolTip WaitTooltipText(elapsedTime)
        SetTimer UpdateWaitTooltip, WAIT_TOOLTIP_UPDATE_INTERVAL
    } else {
        ClearWaitTooltip()
    }
}

;# Update wait tooltip timer callback
UpdateWaitTooltip() {
    global _running, _startTime, _waitTooltipActive

    if (_running and _waitTooltipActive) {
        elapsedTime := (A_TickCount - _startTime) / 1000
        ToolTip WaitTooltipText(elapsedTime)
    } else {
        ClearWaitTooltip()
    }
}

WaitTooltipText(elapsedTime) {
    global _registeredHotkeys
    key := IsSet(_registeredHotkeys) && IsObject(_registeredHotkeys) ? _registeredHotkeys.Get("cancel_hotkey", "") : ""
    hint := key = "" ? "Tray menu: Cancel active request" : "Cancel: " FormatCancellationHotkey(key)
    return "Generating response... " Format("{:0.2f}", elapsedTime) "s" . Chr(10) . hint
}

FormatCancellationHotkey(key) {
    if !RegExMatch(key, "^([!^+#]*)([A-Za-z0-9]+)$", &parts)
        return key
    label := ""
    for _, pair in [["^", "Ctrl+"], ["!", "Alt+"], ["+", "Shift+"], ["#", "Win+"]] {
        if InStr(parts[1], pair[1])
            label .= pair[2]
    }
    name := parts[2]
    return label (StrLower(name) = "escape" ? "Esc" : StrLen(name) = 1 ? StrUpper(name) : name)
}

;# Clear wait tooltip and stop timer
ClearWaitTooltip() {
    global _waitTooltipActive
    wasActive := _waitTooltipActive
    _waitTooltipActive := false
    SuppressNextWaitCursor(false)
    SetTimer UpdateWaitTooltip, 0  ; Kill the timer
    if (wasActive)
        ToolTip()  ; Clear the tooltip
    SchedulePendingReloadIfIdle()
}

;# Write debug message to log file
LogDebug(msg) {
    global _debug, DEBUG_LOG_FILE

    if (ParseBooleanValue(_debug, false)) {
        try {
            now := FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")
            logMsg := "[" . now . "] " . msg . "`n"
            FileAppend(logMsg, DEBUG_LOG_FILE)
        } catch {
            ; Silently fail if unable to write to log file
        }
    }
}

;# Parse boolean-like values safely
ParseBooleanValue(value, defaultValue := false) {
    if (Type(value) == "Integer" || Type(value) == "Float")
        return value != 0
    if (Type(value) == "String") {
        normalized := StrLower(Trim(value))
        if (normalized == "true" || normalized == "1" || normalized == "yes" || normalized == "on")
            return true
        if (normalized == "false" || normalized == "0" || normalized == "no" || normalized == "off")
            return false
    }
    return !!defaultValue
}

;# Copy text to the system clipboard and report whether the write succeeded
CopyResponseToClipboard(text, hooks := "") {
    global _outputRoutingHooks
    activeHooks := IsObject(hooks) ? hooks : _outputRoutingHooks
    try {
        if (IsObject(activeHooks) && activeHooks.Has("copyToClipboard"))
            return !!activeHooks["copyToClipboard"].Call(text)
        A_Clipboard := text
        return A_Clipboard == text
    } catch {
        return false
    }
}

;# Display an output-routing notification (overridable in tests)
NotifyOutputRouting(message, title := "", options := "", hooks := "") {
    global _outputRoutingHooks
    activeHooks := IsObject(hooks) ? hooks : _outputRoutingHooks
    if (IsObject(activeHooks) && activeHooks.Has("notify")) {
        activeHooks["notify"].Call(message, title, options)
        return
    }
    MsgBox(message, title, options)
}
