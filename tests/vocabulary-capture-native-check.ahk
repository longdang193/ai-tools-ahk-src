#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off
#Include ..\lib\VocabularySelection.ahk
#Include ..\lib\_jxon.ahk

if A_Args.Length && A_Args[1] = "fixture" {
    g := Gui("+AlwaysOnTop", "Vocabulary Capture synthetic UIA fixture")
    e := g.AddEdit("w620 h130", "Previous sentence. Obwohl ich anfangs Zweifel hatte, stellte sich die Entscheidung im Nachhinein als richtig heraus. Next sentence.")
    g.OnEvent("Close", (*) => ExitApp())
    g.Show()
    e.Focus()
    start := InStr(e.Value, "Zweifel") - 1
    SendMessage(0xB1, start, start + StrLen("Zweifel"), e.Hwnd)
    FileAppend(g.Hwnd, A_Args[2], "UTF-8-RAW")
    Persistent()
    return
}
path := A_Temp "\vocab-uia-fixture-" A_TickCount ".txt"
pid := 0
appPid := 0
serverPid := 0
portPath := path ".port"
settingsPath := A_ScriptDir "\..\settings.ini"
createdSettings := false
exitCode := 0
try {
    Run('"' A_AhkPath '" /ErrorStdOut "' A_ScriptFullPath '" fixture "' path '"', , , &pid)
    start := A_TickCount
    while !FileExist(path) {
        if A_TickCount - start > 4000
            throw Error("Scratch fixture did not open")
        Sleep(25)
    }
    hwnd := Integer(FileRead(path))
    if !WinWaitActive("ahk_id " hwnd, , 2)
        throw Error("Scratch fixture was not foreground")
    t := A_TickCount
    result := VocabReadSelection(hwnd)
    elapsed := A_TickCount - t
    if result.Get("selected", "") != "Zweifel"
        throw Error("No exact selected word was recovered")
    expected := "Obwohl ich anfangs Zweifel hatte, stellte sich die Entscheidung im Nachhinein als richtig heraus."
    if result.Get("sentence", "") != expected || !result.Get("verified", false)
        throw Error("Full sentence not recovered: " result.Get("sentence", "<empty>"))
    if !WinActive("ahk_id " hwnd)
        throw Error("Selection capture changed foreground")
    FileAppend("PASS native UIA selected word and sentence in " elapsed "ms`n", "*")
    if A_Args.Length && A_Args[1] = "--entrypoint" {
        if FileExist(settingsPath)
            throw Error("Entrypoint test requires an isolated checkout with no settings.ini")
        Run('node "' A_ScriptDir '\vocabulary-capture-mock.js" "' portPath '"', , "Hide", &serverPid)
        started := A_TickCount
        while !FileExist(portPath) {
            if A_TickCount - started > 5000
                throw Error("Scratch delayed mock server did not start.")
            Sleep(25)
        }
        endpoint := "http://127.0.0.1:" Trim(FileRead(portPath)) "/v1/chat/completions?slow=1"
        FileAppend("[settings]`ndefault_mode=mode_fixture`nconfirm_before_send=true`nmine_hotkey=^!+F12`nmenu_hotkey=^!+F11`ncancel_hotkey=^!+F10`n[mode_fixture]`nendpoint=" endpoint "`napi_key=test-only-key`nmodel=fixture`n[popup_menu]`n", settingsPath, "UTF-8-RAW")
        createdSettings := true
        Run('"' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\..\AI-Tools.ahk"', , "Hide", &appPid)
        Sleep(600)
        if !ProcessExist(appPid)
            throw Error("Production entry point failed to start.")
        if !WinActive("ahk_id " hwnd)
            throw Error("Fixture no longer foreground; refusing to send test hotkey.")
        ; Leave ask_hotkey absent to exercise the exact new default.
        statsUrl := "http://127.0.0.1:" Trim(FileRead(portPath))
        clipSequence := DllCall("GetClipboardSequenceNumber", "UInt")
        Send("^!+m")
        askPopup := WinWait("AI Tools · Vocabulary Capture ahk_pid " appPid, , 5)
        if !askPopup
            throw Error("Default Ctrl+Alt+Shift+M did not open Ask.")
        if !InStr(WinGetText("ahk_id " askPopup), "Question or situation")
            throw Error("Default shortcut opened the wrong mode.")
        askSource := ControlGetHwnd("Edit1", "ahk_id " askPopup)
        if ControlGetText(askSource) != ""
            throw Error("Ask shortcut unexpectedly captured the source selection.")
        if DllCall("GetClipboardSequenceNumber", "UInt") != clipSequence
            throw Error("Ask shortcut touched the clipboard.")
        stats := ReadMockStats(statsUrl)
        if stats["ai"] != 0 || stats["adds"] != 0
            throw Error("Ask shortcut generated or exported without confirmation.")
        FileAppend("PASS default Ctrl+Alt+Shift+M opens blank Ask, zero clipboard or AI actions`n", "*")
        WinActivate("ahk_id " hwnd)
        if !WinWaitActive("ahk_id " hwnd, , 2)
            throw Error("Fixture no longer foreground before testing Mine.")
        Send("^!+{F12}")
        popup := WinWaitActive("AI Tools · Vocabulary Capture ahk_pid " appPid, , 5)
        if !popup
            throw Error("Production shortcut did not open mining popup.")
        if !InStr(WinGetText("ahk_id " popup), expected)
            throw Error("Production shortcut did not recover exact sentence.")
        FileAppend("PASS production global hotkey and popup full-sentence capture`n", "*")
        generate := 0
        for _, ctrl in WinGetControlsHwnd("ahk_id " popup) {
            if ControlGetText(ctrl) = "Generate" {
                generate := ctrl
                break
            }
        }
        if !generate
            throw Error("Native Generate button not found.")
        PostMessage(0xF5, 0, 0, generate)
        started := A_TickCount
        while !InStr(WinGetText("ahk_id " popup), "Generating vocabulary") {
            if A_TickCount - started > 1500
                throw Error("Delayed provider did not enter generating state.")
            Sleep(25)
        }
        ; Test global cancellation while the synthetic source window has focus.
        WinActivate("ahk_id " hwnd)
        if !WinWaitActive("ahk_id " hwnd, , 1)
            throw Error("Refusing to inject shortcut without scratch foreground.")
        Sleep(100)
        SendLevel(1)
        SendEvent("^!+{F10}")
        SendLevel(0)
        started := A_TickCount
        while !InStr(WinGetText("ahk_id " popup), "Request cancelled") {
            if A_TickCount - started > 2000
                throw Error("Global cancellation shortcut did not stop the request.")
            Sleep(25)
        }
        FileAppend("PASS production global cancellation shortcut, source foreground `n", "*")
        ; Exercise the actual Mine-mode per-entry button in the production window.
        Sleep(250)
        WinActivate("ahk_id " popup)
        if !WinWaitActive("ahk_id " popup, , 2)
            throw Error("Synthetic mining popup was not foreground.")
        PostMessage(0xF5, 0, 0, generate)
        WaitPopupText(popup, "2 result(s)", 6500)
        newExample := FindPopupControl(popup, "New example")
        PostMessage(0xF5, 0, 0, newExample)
        WaitPopupText(popup, "New example ready", 6500)
        if !InStr(WinGetText("ahk_id " popup), "Ich hatte Zweifel an dem Plan.")
            throw Error("Mine mode did not display the alternative example.")
        toggleExample := FindPopupControl(popup, "Use original")
        PostMessage(0xF5, 0, 0, toggleExample)
        WaitPopupText(popup, "Use new", 1500)
        if !InStr(WinGetText("ahk_id " popup), expected)
            throw Error("Mine mode failed to restore the original.")
        PostMessage(0xF5, 0, 0, toggleExample)
        WaitPopupText(popup, "Ich hatte Zweifel an dem Plan.", 1500)
        FileAppend("PASS production Mine New example and original/new toggle`n", "*")

        ; The same production window offers Ask & Mine directly, with no source capture.
        modeButton := 0, sourceCtrl := 0
        for _, ctrl in WinGetControlsHwnd("ahk_id " popup) {
            label := ControlGetText(ctrl)
            if label = "Ask && Mine"
                modeButton := ctrl
            if label = expected
                sourceCtrl := ctrl
        }
        if !modeButton || !sourceCtrl
            throw Error("Native Ask mode switch or original input was not found.")
        WinActivate("ahk_id " hwnd)
        if !WinWaitActive("ahk_id " hwnd, , 2)
            throw Error("Fixture not foreground before Ask shortcut.")
        clipSequence := DllCall("GetClipboardSequenceNumber", "UInt")
        Send("^!+m")
        started := A_TickCount
        while !InStr(WinGetText("ahk_id " popup), "Question or situation") {
            if A_TickCount - started > 2000
                throw Error("Production Ask mode did not open.")
            Sleep(25)
        }
        if ControlGetText(sourceCtrl) != ""
            throw Error("Ask mode unexpectedly copied the selected source.")
        if DllCall("GetClipboardSequenceNumber", "UInt") != clipSequence
            throw Error("Repeated Ask shortcut touched clipboard.")
        ControlSetText("How do I confirm the train direction?", sourceCtrl)
        WinActivate("ahk_id " hwnd)
        if !WinWaitActive("ahk_id " hwnd, , 2)
            throw Error("Fixture not foreground before reopening Ask draft.")
        Send("^!+m")
        if !WinWaitActive("ahk_id " popup, , 2)
            throw Error("Ask shortcut could not reopen draft.")
        if ControlGetText(sourceCtrl) != "How do I confirm the train direction?"
            throw Error("Reopening Ask lost its draft.")
        if ReadMockStats(statsUrl)["ask"] != 0
            throw Error("Draft was submitted before explicit Generate.")
        FileAppend("PASS repeated Ask shortcut reopens draft without generating`n", "*")
        PostMessage(0xF5, 0, 0, generate)
        started := A_TickCount
        while !InStr(WinGetText("ahk_id " popup), "3 result(s)") {
            if A_TickCount - started > 6500
                throw Error("Production Ask generation did not return three results.")
            Sleep(50)
        }
        if !InStr(WinGetText("ahk_id " popup), "Entschuldigung, in welche Richtung")
            throw Error("Production preview did not use a generated example.")
        FileAppend("PASS production Ask & Mine mode and generated example`n", "*")
        PostMessage(0xF5, 0, 0, newExample)
        WaitPopupText(popup, "New example ready", 6500)
        if !InStr(WinGetText("ahk_id " popup), "am Nachmittag?") || ControlGetText(sourceCtrl) != "How do I confirm the train direction?"
            throw Error("Ask mode failed to generate an alternative without changing the question.")
        PostMessage(0xF5, 0, 0, toggleExample)
        WaitPopupText(popup, "Entschuldigung, in welche Richtung", 1500)
        stats := ReadMockStats(statsUrl)
        if stats["examples"] != 2 || stats["adds"] != 0
            throw Error("Unexpected per-entry request/export count.")
        FileAppend("PASS production Ask New example and revert; two explicit alternative requests, zero note writes`n", "*")


    }
} catch as e {
    FileAppend("FAIL: " e.Message "`n" e.Stack "`n", "**")
    exitCode := 1
} finally {
    if appPid
        try ProcessClose(appPid)
    if serverPid
        try ProcessClose(serverPid)
    if FileExist(portPath)
        try FileDelete(portPath)
    if createdSettings && FileExist(settingsPath)
        try FileDelete(settingsPath)
    if pid
        try ProcessClose(pid)
    if FileExist(path)
        try FileDelete(path)
}
ExitApp(exitCode)

ReadMockStats(baseUrl) {
    req := ComObject("WinHttp.WinHttpRequest.5.1")
    req.SetTimeouts(1000, 1000, 1000, 1000)
    req.Open("POST", baseUrl, false)
    req.SetRequestHeader("Content-Type", "application/json")
    req.Send('{"action":"testStats","version":6}')
    if req.Status != 200
        throw Error("Mock stats request failed.")
    body := req.ResponseText
    return Jxon_Load(&body)["result"]
}

FindPopupControl(hwnd, label) {
    for _, ctrl in WinGetControlsHwnd("ahk_id " hwnd)
        if ControlGetText(ctrl) = label
            return ctrl
    throw Error("Native control not found: " label)
}

WaitPopupText(hwnd, text, timeout) {
    started := A_TickCount
    while !InStr(WinGetText("ahk_id " hwnd), text) {
        if A_TickCount - started > timeout
            throw Error("Timed out waiting for " text ": " WinGetText("ahk_id " hwnd))
        Sleep(25)
    }
}