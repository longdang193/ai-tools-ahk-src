#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off
#Include ..\lib\VocabularySelection.ahk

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
settingsPath := A_ScriptDir "\..\settings.ini"
createdSettings := false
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
        FileAppend("[settings]`ndefault_mode=mode_fixture`nconfirm_before_send=true`nmine_hotkey=^!+F12`nmenu_hotkey=^!+F11`n[mode_fixture]`nendpoint=http://127.0.0.1:1`napi_key=fixture`nmodel=fixture`n[popup_menu]`n", settingsPath, "UTF-8-RAW")
        createdSettings := true
        Run('"' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\..\AI-Tools.ahk"', , "Hide", &appPid)
        Sleep(600)
        if !ProcessExist(appPid)
            throw Error("Production entry point failed to start.")
        if !WinActive("ahk_id " hwnd)
            throw Error("Fixture no longer foreground; refusing to send test hotkey.")
        Send("^!+{F12}")
        popup := WinWait("AI Tools · Vocabulary Capture ahk_pid " appPid, , 5)
        if !popup
            throw Error("Production shortcut did not open mining popup.")
        if !InStr(WinGetText("ahk_id " popup), expected)
            throw Error("Production shortcut did not recover exact sentence.")
        FileAppend("PASS production global hotkey and popup full-sentence capture`n", "*")
    }
} catch as e {
    FileAppend("FAIL: " e.Message "`n" e.Stack "`n", "**")
    ExitApp(1)
} finally {
    if appPid
        try ProcessClose(appPid)
    if createdSettings && FileExist(settingsPath)
        try FileDelete(settingsPath)
    if pid
        try ProcessClose(pid)
    if FileExist(path)
        try FileDelete(path)
}
ExitApp(0)
