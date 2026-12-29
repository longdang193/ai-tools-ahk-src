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
        FileAppend("[settings]`ndefault_mode=mode_fixture`nconfirm_before_send=true`nmine_hotkey=^!+F12`nask_hotkey=^!+F8`nmenu_hotkey=^!+F11`ncancel_hotkey=^!+F10`n[mode_fixture]`nendpoint=" endpoint "`napi_key=test-only-key`nmodel=fixture`n[popup_menu]`n", settingsPath, "UTF-8-RAW")
        createdSettings := true
        Run('"' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\..\AI-Tools.ahk"', , "Hide", &appPid)
        Sleep(600)
        if !ProcessExist(appPid)
            throw Error("Production entry point failed to start.")
        if !WinActive("ahk_id " hwnd)
            throw Error("Fixture no longer foreground; refusing to send test hotkey.")
        ; Use a scratch-only Ask shortcut so a running installed copy keeps its default.
        statsUrl := "http://127.0.0.1:" Trim(FileRead(portPath))
        clipSequence := DllCall("GetClipboardSequenceNumber", "UInt")
        SendLevel(1)
        SendEvent("^!+{F8}")
        SendLevel(0)
        askPopup := WinWait("AI Tools · Vocabulary Capture ahk_pid " appPid, , 5)
        if !askPopup {
            for _, testWindow in WinGetList("ahk_pid " appPid)
                FileAppend("Test app window: " WinGetTitle("ahk_id " testWindow) " | " WinGetText("ahk_id " testWindow) "`n", "**")
            throw Error("Configured scratch Ask hotkey did not open Ask.")
        }
        if !InStr(WinGetText("ahk_id " askPopup), "Question or situation")
            throw Error("Configured shortcut opened the wrong mode.")
        askSource := ControlGetHwnd("Edit1", "ahk_id " askPopup)
        if ControlGetText(askSource) != ""
            throw Error("Ask shortcut unexpectedly captured the source selection.")
        if DllCall("GetClipboardSequenceNumber", "UInt") != clipSequence
            throw Error("Ask shortcut touched the clipboard.")
        stats := ReadMockStats(statsUrl)
        if stats["ai"] != 0 || stats["adds"] != 0
            throw Error("Ask shortcut generated or exported without confirmation.")
        FileAppend("PASS configured scratch Ask hotkey opens blank Ask, zero clipboard or AI actions`n", "*")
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
        ; Double-click both real native result cells, commit by Enter and
        ; cancel by Esc. No Anki destination or credential is configured.
        listCtrl := ControlGetHwnd("SysListView321", "ahk_id " popup)
        DoubleClickResultCell(popup, listCtrl, 1, 1)
        WaitPopupText(popup, "Zweifel haben", 1500)
        if !FindVisibleEditor(popup, "Zweifel haben")
            throw Error("Double-click did not open expression editor.")
        SendText("Zweifel haben (note)")
        Send("{Enter}")
        WaitPopupText(popup, "Draft edited", 1500)
        if !InStr(ListViewGetContent("Col1", listCtrl), "Zweifel haben (note)")
            throw Error("Enter did not save edited result expression.")
        if !InStr(WinGetText("ahk_id " popup), "Ich hatte Zweifel an dem Plan.")
            throw Error("Editing changed the selected example.")
        DoubleClickResultCell(popup, listCtrl, 1, 2)
        if !FindVisibleEditor(popup, "to have doubts")
            throw Error("Double-click did not open meaning editor.")
        SendText("cancel this edit")
        Send("{Esc}")
        Sleep(100)
        if InStr(ListViewGetContent("Col2", listCtrl), "cancel this edit")
            throw Error("Escape committed an edit.")
        if !WinActive("ahk_id " popup)
            throw Error("Escape closed the mining window instead of cancelling edit.")
        DoubleClickResultCell(popup, listCtrl, 1, 2)
        SendText("to be uncertain")
        Send("{Enter}")
        WaitPopupText(popup, "Draft edited", 1500)
        if !InStr(ListViewGetContent("Col2", listCtrl), "to be uncertain")
            throw Error("Meaning column change was not saved.")
        if ReadMockStats(statsUrl)["adds"] != 0
            throw Error("Editing wrote an Anki note without explicit Add.")
        FileAppend("PASS native double-click cell edits, Enter save, Esc cancel, existing example preserved, zero Anki writes`n", "*")
        ; Exercise production control/window resizing, not just layout math.
        splitters := []
        for _, ctrl in WinGetControlsHwnd("ahk_id " popup) {
            ControlGetPos(, , &cw, &ch, ctrl)
            if WinGetClass("ahk_id " ctrl) = "Static" && ControlGetText(ctrl) = ""
                && cw > 300 && ch <= Ceil(14 * A_ScreenDPI / 96)
                splitters.Push(ctrl)
        }
        if splitters.Length != 2
            throw Error("Unlabeled native resize splitters not found.")
        translationCtrl := FindPopupControl(popup, "I had doubts about the plan.")
        listCtrl := ControlGetHwnd("SysListView321", "ahk_id " popup)
        exampleCtrl := FindPopupControl(popup, "Ich hatte Zweifel an dem Plan.")
        ControlGetPos(,, &oldTranslationW, &oldTranslationH, translationCtrl)
        WinGetPos(&wx, &wy, &oldW, &oldH, "ahk_id " popup)
        if !(WinGetStyle("ahk_id " popup) & 0x40000)
            throw Error("Vocabulary window has no native sizing frame.")
        WinMove(wx, wy, oldW + 90, oldH + 70, "ahk_id " popup)
        Sleep(250)
        ControlGetPos(,, &grownTranslationW, &grownTranslationH, translationCtrl)
        if grownTranslationW <= oldTranslationW || grownTranslationH <= oldTranslationH
            throw Error("Window resize did not enlarge translation field.")
        ControlGetPos(,,, &exampleH, exampleCtrl)
        ControlGetPos(,,, &listH, listCtrl)
        DragPopupSplitter(popup, splitters[2], -32)
        ControlGetPos(,,, &draggedTranslationH, translationCtrl)
        ControlGetPos(,,, &draggedExampleH, exampleCtrl)
        ControlGetPos(,,, &draggedListH, listCtrl)
        if draggedTranslationH <= grownTranslationH || draggedExampleH >= exampleH || draggedListH != listH
            throw Error("Translation splitter did not resize adjacent panes.")
        DragPopupSplitter(popup, splitters[1], -22)
        ControlGetPos(,,, &finalListH, listCtrl)
        ControlGetPos(,,, &finalExampleH, exampleCtrl)
        ControlGetPos(,,, &savedTranslationH, translationCtrl)
        if finalListH >= draggedListH || finalExampleH <= draggedExampleH || savedTranslationH != draggedTranslationH
            throw Error("Result splitter did not resize adjacent panes.")
        WinGetPos(,, &savedW, &savedH, "ahk_id " popup)
        if !InStr(WinGetText("ahk_id " popup), "Ich hatte Zweifel an dem Plan.")
            throw Error("Resizing lost the selected alternative example.")
        ControlFocus(listCtrl)
        if !WinActive("ahk_id " popup)
            throw Error("Fixture popup not foreground before keyboard selection.")
        Send("{Down}")
        Sleep(100)
        if SendMessage(0x100C, -1, 2, listCtrl) != 1
            throw Error("Keyboard navigation failed after resizing.")
        Send("{Up}")
        Sleep(100)
        if SendMessage(0x100C, -1, 2, listCtrl) != 0
            throw Error("Keyboard navigation did not restore first result.")
        selectAllCtrl := FindPopupControl(popup, "Select all")
        PostMessage(0xF5, 0, 0, selectAllCtrl)
        WaitPopupText(popup, "+ Add 2 to Anki", 1500)
        if SendMessage(0x1032, 0, 0, listCtrl) != 2
            throw Error("Multi-select failed after resizing.")
        FileAppend("PASS production native window resize, unlabeled divider hover cursor, both physical splitter drags, keyboard navigation and multi-select`n", "*")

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
        SendLevel(1)
        SendEvent("^!+{F8}")
        SendLevel(0)
        started := A_TickCount
        while !InStr(WinGetText("ahk_id " popup), "Question or situation") {
            if A_TickCount - started > 2000
                throw Error("Production Ask mode did not open.")
            Sleep(25)
        }
        if ControlGetText(sourceCtrl) != ""
            throw Error("Ask mode unexpectedly copied the selected source.")
        WinGetPos(,, &askW, &askH, "ahk_id " popup)
        ControlGetPos(,,, &askTranslationH, translationCtrl)
        if Abs(askW-savedW) > 2 || Abs(askH-savedH) > 2 || Abs(askTranslationH-savedTranslationH) > 2
            throw Error("Mode change reset the chosen window or translation size.")
        FileAppend("PASS Ask and Mine retain resized window and pane sizes`n", "*")
        if DllCall("GetClipboardSequenceNumber", "UInt") != clipSequence
            throw Error("Repeated Ask shortcut touched clipboard.")
        ControlSetText("How do I confirm the train direction?", sourceCtrl)
        WinActivate("ahk_id " hwnd)
        if !WinWaitActive("ahk_id " hwnd, , 2)
            throw Error("Fixture not foreground before reopening Ask draft.")
        SendLevel(1)
        SendEvent("^!+{F8}")
        SendLevel(0)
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
DragPopupSplitter(popup, splitter, deltaY) {
    WinActivate("ahk_id " popup)
    if !WinWaitActive("ahk_id " popup, , 2)
        throw Error("Refusing mouse drag without synthetic popup foreground.")
    rect := Buffer(16)
    DllCall("GetWindowRect", "ptr", splitter, "ptr", rect.Ptr)
    x := (NumGet(rect, 0, "int") + NumGet(rect, 8, "int")) // 2
    y := (NumGet(rect, 4, "int") + NumGet(rect, 12, "int")) // 2
    CoordMode("Mouse", "Screen")
    MouseGetPos(&oldX, &oldY)
    MouseMove(x, y, 0)
    Sleep(100)
    clicked := false
    try {
        hit := DllCall("WindowFromPoint", "Int64", (y << 32) | (x & 0xFFFFFFFF), "ptr")
        if DllCall("GetAncestor", "ptr", hit, "uint", 2, "ptr") != popup
            throw Error("Refusing mouse drag outside synthetic popup.")
        cursorInfo := Buffer(A_PtrSize = 8 ? 24 : 20, 0)
        NumPut("uint", cursorInfo.Size, cursorInfo, 0)
        if !DllCall("GetCursorInfo", "ptr", cursorInfo.Ptr)
            throw Error("Cannot inspect native hover cursor.")
        resizeCursor := DllCall("LoadCursorW", "ptr", 0, "ptr", 32645, "ptr")
        if NumGet(cursorInfo, 8, "ptr") != resizeCursor
            throw Error("Hover cursor is not native vertical resize.")
        Click("Down")
        clicked := true
        Sleep(75)
        MouseMove(x, y + deltaY, 8)
        Sleep(100)
    } finally {
        if clicked
            Click("Up")
        MouseMove(oldX, oldY, 0)
    }
    Sleep(200)
}
FindVisibleEditor(popup, value) {
    for _, ctrl in WinGetControlsHwnd("ahk_id " popup)
        if WinGetClass("ahk_id " ctrl) = "Edit" && DllCall("IsWindowVisible", "ptr", ctrl)
            && ControlGetText(ctrl) = value
            return ctrl
    return 0
}

DoubleClickResultCell(popup, listCtrl, row, column) {
    WinActivate("ahk_id " popup)
    if !WinWaitActive("ahk_id " popup, , 2)
        throw Error("Refusing mouse click without synthetic popup foreground.")
    ; For cross-process hit testing use the native item height as observed from
    ; the header/window positions. Existing ListView has a fixed first row.
    WinGetPos(&listX, &listY, &listW, &listH, "ahk_id " listCtrl)
    header := SendMessage(0x101F, 0, 0, listCtrl)
    WinGetPos(,, , &headerH, "ahk_id " header)
    firstWidth := SendMessage(0x101D, 0, 0, listCtrl)
    x := listX + (column = 1 ? 40 : firstWidth + 40)
    y := listY + headerH + Round(10 * A_ScreenDPI / 96) + 1
    CoordMode("Mouse", "Screen")
    MouseGetPos(&oldX, &oldY)
    try {
        MouseMove(x, y, 0)
        hit := DllCall("WindowFromPoint", "Int64", (y << 32) | (x & 0xFFFFFFFF), "ptr")
        if hit != listCtrl
            throw Error("Refusing double-click outside synthetic result list.")
        Click(2)
        Sleep(150)
    } finally MouseMove(oldX, oldY, 0)
}
