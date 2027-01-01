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
#Include ..\lib\VocabularySelection.ahk
#Include ..\lib\VocabularyCore.ahk
#Include ..\lib\Vocabulary.ahk
#Include ..\lib\VocabularyChromeBridge.ahk

SETTINGS_FILE := A_Temp "\ahk-appearance-" A_TickCount "\settings.ini"
DEBUG_LOG_FILE := SETTINGS_FILE ".log"
SplitPath(SETTINGS_FILE,, &folder)
DirCreate(folder)
checks := 0, exitCode := 0, g := "", testGui := ""
OnError(ReportUnhandled)
try {
    Check("missing or malformed preference defaults to system", UIThemeNormalize("unknown"), "system")
    Check("normalize choice", UIThemeNormalize(" Dark "), "dark")
    Check("system dark", UIThemeResolve("system",0), "dark")
    Check("system light", UIThemeResolve("system",1), "light")
    Check("explicit dark overrides system", UIThemeResolve("dark",1), "dark")
    Check("explicit light overrides system", UIThemeResolve("light",0), "light")
    Check("high contrast overrides explicit dark", UIThemeResolve("dark",0,true), "contrast")
    state := VocabNewState()
    Check("existing local settings default", state["appearance"], "system")
    state.Delete("appearance"), VocabSaveState(state)
    Check("old local settings migrate", VocabLoadState()["appearance"], "system")
    state["appearance"] := "dark", VocabSaveState(state)
    _vocabState := VocabLoadState()
    Check("saved theme preference", _vocabState["appearance"], "dark")
    UIThemeUsePreferenceLoader(() => VocabEnsureState()["appearance"])
    Check("lazy persisted application preference", UIThemeMode(), "dark")
    FileAppend("Building dark window`n","*")
    _vocabWindow := VocabBuildWindow(), w := _vocabWindow, g := w["gui"]
    FileAppend("Showing dark window`n","*")
    g.Show("NA w710 h730")
    FileAppend("Dark window shown`n","*")
    sentence := "Ich kämpfe mit etwas."
    w["source"].Value := sentence
    w["request"].Value := "kämpfen"
    entry := Map("expression","kämpfen","meaning","struggle","example",sentence,"translation","I struggle with something.","ranges",[Map("start",5,"length",6)])
    w["rows"] := [entry], w["resultSource"] := sentence, w["resultEffective"] := sentence
    VocabRenderRows()
    VocabSetPreview(w, entry)
    w["source"].Focus()
    SendMessage(0xB1,2,7,w["source"].Hwnd)
    if w["rich"]
        SendMessage(0xB1,4,10,w["example"].Hwnd)
    oldSelection := SendMessage(0xB0,0,0,w["source"].Hwnd)
    oldRichSelection := w["rich"] ? SendMessage(0xB0,0,0,w["example"].Hwnd) : 0
    beforeDark := UIThemeEffective()
    if beforeDark != "contrast" {
        Check("real dark list view background", SendMessage(0x1000,0,0,w["list"].Hwnd), UIThemeRgb(UIThemeColors("dark")["input"]))
        Check("real dark list view text", SendMessage(0x1023,0,0,w["list"].Hwnd), UIThemeRgb(UIThemeColors("dark")["text"]))
        if w["rich"] {
            cf := Buffer(92,0), NumPut("UInt",92,cf)
            SendMessage(0x43A,1,cf.Ptr,w["example"].Hwnd)
            Check("verified span remains bold",NumGet(cf,8,"UInt") & 1,1)
            Check("verified span uses dark accent",NumGet(cf,20,"UInt"),UIThemeRgb(UIThemeColors("dark")["accent"]))
        }
    }
    UIThemeSetMode("light")
    if UIThemeEffective() != "contrast"
        Check("native list view switches back to light",SendMessage(0x1000,0,0,w["list"].Hwnd),UIThemeRgb(UIThemeColors("light")["input"]))
    Check("original text remains intact",w["source"].Value,sentence)
    Check("expression remains intact",w["request"].Value,"kämpfen")
    Check("edit selection preserved",SendMessage(0xB0,0,0,w["source"].Hwnd),oldSelection)
    Check("result selection preserved",w["list"].GetCount("S"),1)
    if w["rich"]
        Check("rich edit selection preserved",SendMessage(0xB0,0,0,w["example"].Hwnd),oldRichSelection)
    Check("reviewed example preserved",w["previewText"],sentence)
    Check("translated example preserved",w["translation"].Value,entry["translation"])
    UIThemeSetMode("dark")
    ; Verify the actual push-button custom draw operation renders the palette
    ; to a native HDC without replacing native button style or its Click event.
    testGui := Gui(,"Appearance fixture"), button := testGui.AddButton("w140 h35 Default","Generate")
    autoGenerate := VocabAddAutoGenerateOption(testGui,VocabNewState())
    autoCorrect := VocabAddAutoCorrectOption(testGui,VocabNewState())
    disclosures := []
    for _, ctrl in testGui
        if ctrl.Type = "Text"
            disclosures.Push(ctrl)
    global appearanceClicks := 0
    button.OnEvent("Click",CountAppearanceClick)
    style := DllCall("GetWindowLongW","ptr",button.Hwnd,"int",-16,"uint")
    UIThemeApply(testGui,[button]), testGui.Show()
    Check("native button style preserved",DllCall("GetWindowLongW","ptr",button.Hwnd,"int",-16,"uint"),style)
    if UIThemeEffective() != "contrast" {
        dc := DllCall("gdi32\CreateCompatibleDC","ptr",0,"ptr")
        bitmap := DllCall("gdi32\CreateBitmap","int",140,"int",35,"uint",1,"uint",32,"ptr",0,"ptr")
        old := DllCall("gdi32\SelectObject","ptr",dc,"ptr",bitmap,"ptr")
        try {
            nm := Buffer(A_PtrSize=8?80:48,0)
            stage := A_PtrSize=8?24:12, hdcOffset := A_PtrSize=8?32:16, rcOffset := A_PtrSize=8?40:20
            NumPut("UInt",1,nm,stage),NumPut("Ptr",dc,nm,hdcOffset)
            NumPut("Int",140,nm,rcOffset+8),NumPut("Int",35,nm,rcOffset+12)
            id := DllCall("GetDlgCtrlID","ptr",button.Hwnd,"int")
            NumPut("Ptr",button.Hwnd,nm,0),NumPut("UPtr",id,nm,A_PtrSize),NumPut("Int",-12,nm,2*A_PtrSize)
            Check("native custom draw notification reaches palette",SendMessage(0x4E,id,nm.Ptr,testGui.Hwnd),4)
            Check("rendered primary pixel",DllCall("gdi32\GetPixel","ptr",dc,"int",4,"int",4,"uint"),UIThemeRgb(UIThemeColors("dark")["primary"]))
            button.Enabled := false
            UIThemeButtonDraw(button,nm.Ptr)
            Check("rendered disabled pixel",DllCall("gdi32\GetPixel","ptr",dc,"int",4,"int",4,"uint"),UIThemeRgb(UIThemeColors("dark")["disabledBg"]))
            button.Enabled := true
        } finally {
            DllCall("gdi32\SelectObject","ptr",dc,"ptr",old)
            DllCall("gdi32\DeleteObject","ptr",bitmap),DllCall("gdi32\DeleteDC","ptr",dc)
        }
    }
    SendMessage(0xF5,0,0,button.Hwnd),Sleep(50) ; BM_CLICK
    Check("native Click event still works",appearanceClicks,1)
    if UIThemeEffective() != "contrast" {
        CheckRenderedContrast(autoGenerate, "auto-generate checkbox", true)
        CheckRenderedContrast(autoCorrect, "auto-fix checkbox", true)
        for i, disclosure in disclosures
            CheckRenderedContrast(disclosure, "settings disclosure " i, false)
        beforeCheck := autoGenerate.Value
        SendMessage(0xF5,0,0,autoGenerate.Hwnd),Sleep(50)
        Check("native checkbox click toggles state",autoGenerate.Value,1-beforeCheck)
        button.Focus()
        CheckRenderedContrast(autoGenerate,"checked auto-generate checkbox",true)
    }
    ; Warm both palettes, then repeatedly change theme and destroy modal GUIs.
    UIThemeSetMode("light"),UIThemeSetMode("dark"),Sleep(50)
    before := GuiResources(0)
    Loop 15 {
        UIThemeSetMode(A_Index & 1 ? "light" : "dark")
        temp := Gui(,"Theme cycle")
        temp.AddText("","Label"), temp.AddEdit("w120","Text"), temp.AddButton("","OK")
        UIThemeApply(temp),temp.Show("Hide"),temp.Destroy()
    }
    Sleep(50)
    after := GuiResources(0)
    Check("theme cycles do not accumulate GDI handles",after<=before+8,true)
    Check("persistent preference unchanged by preview",VocabLoadState()["appearance"],"dark")
    FileAppend(checks " appearance checks passed. GDI handles " before " -> " after ".`n","*")
} catch as e {
    FileAppend(e.Message "`n" e.Stack "`n","**"),exitCode:=1
} finally {
    if IsObject(testGui)
        try testGui.Destroy()
    if IsObject(g)
        try g.Destroy()
    try DirDelete(folder,1)
}
ExitApp exitCode
Check(label, actual, expected) {
    global checks
    if actual != expected
        throw Error(label ": expected " expected ", got " actual)
    checks++
    FileAppend("PASS " label "`n","*")
}
GuiResources(kind) => DllCall("GetGuiResources","ptr",DllCall("GetCurrentProcess","ptr"),"uint",kind,"uint")

ReportUnhandled(err, mode) {
    FileAppend("Unhandled appearance fixture error: " err.Message "`n" err.Stack "`n","**")
    ExitApp 1
}

CountAppearanceClick(*) {
    global appearanceClicks
    appearanceClicks++
}

; Render the actual control through Windows WM_PRINTCLIENT into a native
; bitmap. Inspect foreground pixels in the label (not its checkmark/focus
; frame). This catches theme-controlled black-on-dark checkbox text.
CheckRenderedContrast(ctrl,label,checkbox) {
    rc := Buffer(16,0)
    DllCall("GetClientRect","ptr",ctrl.Hwnd,"ptr",rc)
    width := NumGet(rc,8,"Int"), height := NumGet(rc,12,"Int")
    dc := DllCall("gdi32\CreateCompatibleDC","ptr",0,"ptr")
    bmp := DllCall("gdi32\CreateBitmap","int",width,"int",height,"uint",1,"uint",32,"ptr",0,"ptr")
    old := DllCall("gdi32\SelectObject","ptr",dc,"ptr",bmp,"ptr")
    try {
        expected := UIThemeRgb(UIThemeColors("dark")["window"])
        DllCall("FillRect","ptr",dc,"ptr",rc,"ptr",UIThemeBrush(UIThemeColors("dark")["window"]))
        ; WM_PRINTCLIENT sends actual paint notifications for the native
        ; BUTTON/STATIC controls, unlike calling our customdraw function.
        SendMessage(0x318,dc,0xC,ctrl.Hwnd)
        startX := checkbox ? Round(24*A_ScreenDPI/96) : 2
        bg := DllCall("gdi32\GetPixel","ptr",dc,"int",width-3,"int",2,"uint")
        Check(label " rendered dark background", bg, expected)
        colors := Map(), bright := 0, highest := 0.0
        Loop height-6 {
            y := A_Index+2
            Loop Max(0,width-startX-4) {
                x := startX+A_Index-1
                pixel := DllCall("gdi32\GetPixel","ptr",dc,"int",x,"int",y,"uint")
                if pixel = bg || pixel = 0xFFFFFFFF
                    continue
                if !colors.Has(pixel)
                    colors[pixel] := ContrastRatio(pixel,bg)
                ratio := colors[pixel]
                if ratio>=4.5 && Luminance(pixel)>Luminance(bg)
                    bright++
                highest := Max(highest, ratio)
            }
        }
        Check(label " readable text pixels", bright>=8, true)
        FileAppend(label " rendered max contrast " Round(highest,2) ":1; " bright " readable foreground pixels.`n","*")
    } finally {
        DllCall("gdi32\SelectObject","ptr",dc,"ptr",old)
        DllCall("gdi32\DeleteObject","ptr",bmp),DllCall("gdi32\DeleteDC","ptr",dc)
    }
}

Luminance(color) {
    return 0.2126*LinearChannel(color & 0xFF)+0.7152*LinearChannel((color>>8)&0xFF)+0.0722*LinearChannel((color>>16)&0xFF)
}
LinearChannel(x) {
    x /= 255.0
    return x<=0.04045 ? x/12.92 : ((x+0.055)/1.055)**2.4
}
ContrastRatio(a,b) {
    a := Luminance(a), b := Luminance(b)
    return (Max(a,b)+0.05)/(Min(a,b)+0.05)
}
