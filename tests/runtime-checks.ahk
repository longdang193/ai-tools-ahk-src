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

testId := A_TickCount "-" DllCall("GetCurrentProcessId", "UInt")
SETTINGS_FILE := A_ScriptDir "\runtime-checks-" testId ".ini"
RESULT_FILE := A_ScriptDir "\runtime-checks-" testId ".result"
if FileExist(SETTINGS_FILE)
    FileDelete(SETTINGS_FILE)
if FileExist(RESULT_FILE)
    FileDelete(RESULT_FILE)
clipboardSnapshot := ClipboardAll()

try {
    CheckEqual("initial input acquisition timing", _lastInputAcquisitionMs, 0)
    FileAppend("[known]`nvalue=kept`n", SETTINGS_FILE)
    CheckEqual("cached setting", GetSetting("known", "value", "fallback"), "kept")
    CheckEqual("missing key first fallback", GetSetting("known", "missing", "first"), "first")
    CheckEqual("missing key caller fallback", GetSetting("known", "missing", "second"), "second")

    quote := Chr(34)
    validJson := "{" quote "choices" quote ":[{" quote "message" quote ":{" quote "content" quote ":" quote "ok" quote "}}]}"
    CheckEqual("valid response JSON", LoadJsonResponse(validJson)["choices"][1]["message"]["content"], "ok")
    CheckEqual("BOM response JSON", LoadJsonResponse(Chr(0xFEFF) validJson)["choices"][1]["message"]["content"], "ok")
    CheckEqual("wrapped response JSON", LoadJsonResponse("proxy response: " validJson " done")["choices"][1]["message"]["content"], "ok")

    CheckEqual("429 is retryable", ShouldRetryHttpStatus(429), true)
    CheckEqual("500 is not replayed without idempotency", ShouldRetryHttpStatus(500), false)
    CheckEqual("Retry-After seconds", ParseRetryAfter("3"), 3000)
    CheckEqual("future Retry-After date is honored", ParseRetryAfter("Thu, 01 Jan 2099 00:00:00 GMT") > 0, true)
    CheckEqual("past Retry-After date is ignored", ParseRetryAfter("Mon, 01 Jan 2001 00:00:00 GMT"), 0)
    CheckEqual("bounded numeric setting", ClampNumber(-1, 0, 10, 7), 0)
    CheckEqual("invalid numeric setting fallback", ClampNumber("invalid", 0, 10, 7), 7)
    CheckEqual("compact JSON serialization", InStr(Jxon_dump(Map("key", "value")), "`n"), 0)

    A_Clipboard := "__ahk_runtime_check__"
    sequence := DllCall("GetClipboardSequenceNumber", "UInt")
    CheckEqual("stale clipboard owner cannot restore", RestoreClipboardIfOwned(clipboardSnapshot, sequence - 1), false)
    CheckEqual("new clipboard content survives", A_Clipboard, "__ahk_runtime_check__")

    _running := true
    PromptHandler("overlap")
    CheckEqual("overlap does not clear another busy guard", _running, true)
    _running := false
} catch as e {
    FileAppend("FAIL: " e.Message "`n", RESULT_FILE)
    ExitApp(1)
} finally {
    A_Clipboard := clipboardSnapshot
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
