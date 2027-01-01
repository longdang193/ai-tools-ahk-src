; Shared native appearance. No process-wide theme hooks, undocumented ordinals,
; per-paint GDI allocation, or polling. AHK retains the native controls and
; their keyboard/accessibility behavior. High contrast always takes precedence.
global _uiThemeMode := "system"
global _uiThemePreferenceLoader := ""
global _uiThemeEffective := ""
global _uiThemeWindows := Map()
global _uiThemeBrushes := Map()
global _uiThemePalette := ""
global _uiThemeInstalled := false

UIThemeNormalize(value) {
    value := Type(value) = "String" ? StrLower(Trim(value)) : ""
    return value = "dark" || value = "light" ? value : "system"
}

UIThemeUsePreferenceLoader(loader) {
    global _uiThemePreferenceLoader, _uiThemeEffective, _uiThemePalette
    _uiThemePreferenceLoader := loader
    _uiThemeEffective := "", _uiThemePalette := ""
}

UIThemeMode() {
    global _uiThemeMode, _uiThemePreferenceLoader
    if IsObject(_uiThemePreferenceLoader) {
        loader := _uiThemePreferenceLoader, _uiThemePreferenceLoader := ""
        try _uiThemeMode := UIThemeNormalize(loader.Call())
    }
    return _uiThemeMode
}

UIThemeResolve(mode, systemLight, highContrast := false) {
    mode := UIThemeNormalize(mode)
    return highContrast ? "contrast" : (mode = "system" ? (systemLight ? "light" : "dark") : mode)
}

UIThemeSystemMode() {
    ; SPI_GETHIGHCONTRAST, HIGHCONTRASTW: cbSize, dwFlags, LPWSTR.
    hc := Buffer(A_PtrSize = 8 ? 16 : 12, 0)
    NumPut("UInt", hc.Size, hc)
    highContrast := DllCall("SystemParametersInfoW", "uint", 0x42, "uint", hc.Size, "ptr", hc, "uint", 0)
        && (NumGet(hc, 4, "UInt") & 1)
    light := 1
    try light := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1)
    return UIThemeResolve(UIThemeMode(), light, highContrast)
}

UIThemeRgb(rgb) => ((rgb & 0xFF) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 0xFF)

UIThemeColors(mode) {
    if mode = "dark"
        return Map("window", 0x202227, "title", 0x191B20, "input", 0x191C21, "surface", 0x292C32, "text", 0xF1F3F6, "secondary", 0xBFC6D1, "border", 0x535964, "button", 0x353941, "hover", 0x444B55, "accent", 0x8AB9F2, "primary", 0x2466A5, "white", 0xFFFFFF, "disabled", 0x888F9A, "disabledBg", 0x2B2E34, "selected", 0x293B51)
    return Map("window", 0xF3F4F6, "title", 0xFAFAFA, "input", 0xFFFFFF, "surface", 0xFFFFFF, "text", 0x151B23, "secondary", 0x3F4A58, "border", 0xA5ADB8, "button", 0xE5E8ED, "hover", 0xD9E2EC, "accent", 0x1767AC, "primary", 0x1767AC, "white", 0xFFFFFF, "disabled", 0x777E87, "disabledBg", 0xE5E7EB, "selected", 0xDCECFF)
}

UIThemePalette() {
    global _uiThemePalette, _uiThemeEffective
    if !IsObject(_uiThemePalette) {
        _uiThemeEffective := UIThemeSystemMode()
        _uiThemePalette := UIThemeColors(_uiThemeEffective)
    }
    return _uiThemePalette
}

UIThemeEffective() {
    global _uiThemeEffective
    UIThemePalette()
    return _uiThemeEffective
}

UIThemeBrush(rgb) {
    global _uiThemeBrushes
    if !_uiThemeBrushes.Has(rgb)
        _uiThemeBrushes[rgb] := DllCall("gdi32\CreateSolidBrush", "uint", UIThemeRgb(rgb), "ptr")
    return _uiThemeBrushes[rgb]
}

UIThemeInstall() {
    global _uiThemeInstalled
    if _uiThemeInstalled
        return
    _uiThemeInstalled := true
    for _, message in [0x133, 0x134, 0x135, 0x138] ; edit, listbox, button, static/read-only edit
        OnMessage(message, UIThemeCtlColor)
    OnMessage(0x2B, UIThemeDrawComboItem) ; WM_DRAWITEM, owner-drawn dropdown items
    OnMessage(0x1A, UIThemeSettingChange) ; WM_SETTINGCHANGE
    OnMessage(0x31A, UIThemeSettingChange) ; WM_THEMECHANGED
    OnExit(UIThemeStopMonitoring)
}

UIThemeSettingChange(*) {
    ; Coalesce broadcasts to all existing windows; no periodic timer.
    SetTimer(UIThemeRefresh, -1)
}

UIThemeStopMonitoring(*) {
    global _uiThemeInstalled
    _uiThemeInstalled := false
    SetTimer(UIThemeRefresh, 0)
    for _, message in [0x133, 0x134, 0x135, 0x138]
        OnMessage(message, UIThemeCtlColor, 0)
    OnMessage(0x2B, UIThemeDrawComboItem, 0)
    OnMessage(0x1A, UIThemeSettingChange, 0)
    OnMessage(0x31A, UIThemeSettingChange, 0)
    ; Brushes have a fixed palette bound and are reclaimed by Windows on
    ; exit. Don't delete them while native windows may still be painting.
}

UIThemeSetMode(mode) {
    global _uiThemeMode, _uiThemePreferenceLoader
    _uiThemePreferenceLoader := ""
    _uiThemeMode := UIThemeNormalize(mode)
    UIThemeRefresh()
}

UIThemeRefresh() {
    global _uiThemeEffective, _uiThemePalette, _uiThemeWindows
    next := UIThemeSystemMode()
    if next = _uiThemeEffective && IsObject(_uiThemePalette)
        return
    _uiThemeEffective := next
    _uiThemePalette := UIThemeColors(next)
    for hwnd in _uiThemeWindows.Clone() {
        g := GuiFromHwnd(hwnd)
        if !IsObject(g) || !g.HasOwnProp("_aiTheme") {
            ; A window can disappear while another native control repaints.
            ; Deletion is idempotent even if a nested refresh pruned it.
            try _uiThemeWindows.Delete(hwnd)
        } else UIThemeApply(g)
    }
}

UIThemeClass(hwnd) {
    name := Buffer(128*2, 0)
    DllCall("GetClassNameW", "ptr", hwnd, "ptr", name, "int", 128)
    return StrGet(name, "UTF-16")
}

UIThemeCtlColor(hdc, child, msg, hwnd) {
    global _uiThemeWindows, _uiThemeEffective
    if !IsSet(_uiThemeWindows) || !_uiThemeWindows.Has(hwnd) || !IsSet(_uiThemeEffective) || _uiThemeEffective = "contrast"
        return
    p := UIThemePalette()
    ; Read-only Edit sends WM_CTLCOLORSTATIC. Keep its input surface rather
    ; than turning it into a label. All other unowned GUIs are untouched.
    className := UIThemeClass(child)
    input := msg = 0x133 || msg = 0x134 || className = "Edit" || className = "ComboLBox"
    bg := input ? p["input"] : p["window"]
    fg := DllCall("IsWindowEnabled", "ptr", child) ? p["text"] : p["disabled"]
    DllCall("gdi32\SetTextColor", "ptr", hdc, "uint", UIThemeRgb(fg))
    DllCall("gdi32\SetBkColor", "ptr", hdc, "uint", UIThemeRgb(bg))
    return UIThemeBrush(bg)
}

UIThemeNativeTitle(hwnd, dark, contrast := false) {
    ; Windows 11 caption colors also support explicit dark while the OS is
    ; light. Older versions ignore unsupported attributes; use the documented
    ; immersive title flag, with its older Windows 10 attribute as fallback.
    value := dark ? 1 : 0
    try {
        result := DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", 20, "int*", &value, "uint", 4, "int")
        if result
            DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", 19, "int*", &value, "uint", 4)
        p := UIThemePalette()
        caption := dark && !contrast ? UIThemeRgb(p["title"]) : 0xFFFFFFFF
        text := dark && !contrast ? UIThemeRgb(p["text"]) : 0xFFFFFFFF
        DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", 35, "uint*", &caption, "uint", 4)
        DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", 36, "uint*", &text, "uint", 4)
    }
}

UIThemeSetNative(hwnd, theme) {
    ; Best-effort control theme on Windows versions exposing dark visual
    ; styles. Core text/background colors are supplied through Win32 messages.
    try DllCall("uxtheme\SetWindowTheme", "ptr", hwnd, "ptr", theme = "" ? 0 : StrPtr(theme), "ptr", 0)
}

UIThemeApply(g, primary := unset) {
    global _uiThemeWindows
    UIThemeInstall()
    p := UIThemePalette(), mode := UIThemeEffective(), dark := mode = "dark", contrast := mode = "contrast"
    if !g.HasOwnProp("_aiTheme")
        g._aiTheme := Map()
    if IsSet(primary) {
        g._aiTheme := Map()
        for _, ctrl in primary
            g._aiTheme[ctrl.Hwnd] := true
    }
    ; Prune when registering a new window, not for each existing window
    ; during a theme refresh. HWNDs are non-owning, so destroyed dialogs
    ; are not kept alive and stale registrations stay bounded.
    if !_uiThemeWindows.Has(g.Hwnd) {
        for hwnd in _uiThemeWindows.Clone()
            if !IsObject(GuiFromHwnd(hwnd)) {
                try _uiThemeWindows.Delete(hwnd)
            }
        _uiThemeWindows[g.Hwnd] := true
    }
    g.BackColor := contrast ? "Default" : Format("{:06X}", p["window"])
    UIThemeNativeTitle(g.Hwnd, dark, contrast)
    for _, ctrl in g {
        type := ctrl.Type
        if type = "ListView" {
            ; LVM_{SETBKCOLOR,SETTEXTCOLOR,SETTEXTBKCOLOR}.
            bg := contrast ? DllCall("GetSysColor", "int", 5, "uint") : UIThemeRgb(p["input"])
            fg := contrast ? DllCall("GetSysColor", "int", 8, "uint") : UIThemeRgb(p["text"])
            UIThemeSetNative(ctrl.Hwnd, dark ? "DarkMode_Explorer" : "")
            SendMessage(0x1001, 0, bg, ctrl.Hwnd)
            SendMessage(0x1024, 0, fg, ctrl.Hwnd)
            SendMessage(0x1026, 0, bg, ctrl.Hwnd)
            header := SendMessage(0x101F, 0, 0, ctrl.Hwnd)
            if header {
                UIThemeSetNative(header, dark ? "DarkMode_ItemsView" : "")
                UIThemeSubclass(header, 1)
            }
            if !ctrl.HasOwnProp("_aiThemeListDraw") {
                ctrl._aiThemeListDraw := true
                ctrl.OnNotify(-12, UIThemeListDraw)
            }
        } else if type = "Button" || type = "CheckBox" {
            if type = "CheckBox" {
                ; The themed checkbox paints its label itself, ignoring the
                ; parent CTLCOLOR result. Use native custom draw for both
                ; glyph and label, retaining BS_AUTOCHECKBOX behavior.
                UIThemeSetNative(ctrl.Hwnd, dark ? "DarkMode_Explorer" : "")
            }
            if !ctrl.HasOwnProp("_aiThemeDraw") {
                ctrl._aiThemeDraw := true
                ; Native push buttons notify NM_CUSTOMDRAW, without changing
                ; default-button style, focus, hotkeys or native click events.
                ctrl.OnNotify(-12, UIThemeButtonDraw)
            }
            UIThemeSubclass(ctrl.Hwnd, 2)
        } else if type = "Text" {
            ; Also set the AHK native text color so static disclosure labels
            ; retain contrast even when no CTLCOLOR callback is dispatched.
            ctrl.SetFont(contrast ? "cDefault" : "c" Format("{:06X}", p["text"]))
        } else if type = "DropDownList" {
            UIThemeSetNative(ctrl.Hwnd, dark ? "DarkMode_CFD" : "")
            UIThemeSubclass(ctrl.Hwnd, 3)
        } else if type = "Edit" || type = "ComboBox" || type = "Slider" {
            UIThemeSetNative(ctrl.Hwnd, dark ? "DarkMode_Explorer" : "")
        } else if type = "Custom" && UIThemeClass(ctrl.Hwnd) = "RICHEDIT50W" {
            UIThemeRichColors(ctrl, ctrl.HasOwnProp("_aiThemeSpans") ? ctrl._aiThemeSpans : [])
        } else if type = "ActiveX" {
            ; Shell.Explorer uses legacy CSS, so add concrete palette rules
            ; to the existing document; do not navigate or rewrite its body.
            try UIThemeResponseDocument(ctrl.Value.document)
        }
    }
    DllCall("RedrawWindow", "ptr", g.Hwnd, "ptr", 0, "ptr", 0, "uint", 0x185) ; invalidate, erase, all children
}

UIThemeButtonDraw(ctrl, nm) {
    if UIThemeEffective() = "contrast"
        return
    stageOffset := A_PtrSize = 8 ? 24 : 12
    if NumGet(nm, stageOffset, "UInt") != 1 ; CDDS_PREPAINT
        return
    hdc := NumGet(nm, A_PtrSize = 8 ? 32 : 16, "Ptr")
    rc := nm + (A_PtrSize = 8 ? 40 : 20)
    state := NumGet(nm, A_PtrSize = 8 ? 64 : 40, "UInt")
    UIThemePaintButton(ctrl, hdc, rc, state)
    return 4 ; CDRF_SKIPDEFAULT
}

UIThemePaintButton(ctrl, hdc, rc, state) {
    p := UIThemePalette(), primary := ctrl.Gui._aiTheme.Has(ctrl.Hwnd)
    disabled := !DllCall("IsWindowEnabled", "ptr", ctrl.Hwnd) || (state & 4)
    if ctrl.Type = "CheckBox" {
        UIThemeCheckBoxDraw(ctrl, hdc, rc, state, p, disabled)
        return
    }
    fill := disabled ? p["disabledBg"] : (primary ? p["primary"] : ((state & 0x41) ? p["hover"] : p["button"]))
    fg := disabled ? p["disabled"] : (primary ? p["white"] : p["text"])
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", UIThemeBrush(fill))
    DllCall("FrameRect", "ptr", hdc, "ptr", rc, "ptr", UIThemeBrush(primary && !disabled ? p["primary"] : p["border"]))
    padded := UIThemeCopyRect(rc)
    DllCall("InflateRect", "ptr", padded, "int", -4, "int", -2)
    UIThemeControlText(ctrl, hdc, padded, ctrl.Text, fg, 0x1 | 0x4 | 0x20 | 0x8000, !disabled && (state & 0x10))
}

UIThemeCopyRect(rc) {
    dst := Buffer(16, 0)
    Loop 4
        NumPut("Int", NumGet(rc, (A_Index-1)*4, "Int"), dst, (A_Index-1)*4)
    return dst
}

UIThemeCheckBoxDraw(ctrl, hdc, rc, state, p, disabled) {
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", UIThemeBrush(p["window"]))
    left := NumGet(rc, 0, "Int"), top := NumGet(rc, 4, "Int"), bottom := NumGet(rc, 12, "Int")
    dpi := A_ScreenDPI
    try dpi := DllCall("GetDpiForWindow", "ptr", ctrl.Hwnd, "uint")
    ; GetDpiForWindow may be unavailable on older Windows. Preserve the
    ; native control size and use a DPI-scaled indicator and label gap.
    if dpi < 48
        dpi := A_ScreenDPI
    size := Min(bottom-top-2, Max(10, Round(14*dpi/96)))
    if size < 2
        return
    gap := Max(4, Round(6*dpi/96))
    x := left+1, y := top + Floor((bottom-top-size)/2)
    glyph := Buffer(16, 0)
    NumPut("Int", x, "Int", y, "Int", x+size, "Int", y+size, glyph)
    checked := SendMessage(0xF0, 0, 0, ctrl.Hwnd) ; BM_GETCHECK, incl. indeterminate
    fill := disabled ? p["disabledBg"] : (checked ? p["primary"] : p["input"])
    border := disabled ? p["border"] : ((state & 0x41) || checked ? p["accent"] : p["border"])
    DllCall("FillRect", "ptr", hdc, "ptr", glyph, "ptr", UIThemeBrush(fill))
    DllCall("FrameRect", "ptr", hdc, "ptr", glyph, "ptr", UIThemeBrush(border))
    if checked {
        ; Draw the mark with a stock DC pen, not a font-dependent glyph
        ; or a new GDI handle per paint. Restore the HDC state afterwards.
        oldPen := DllCall("gdi32\SelectObject", "ptr", hdc, "ptr", DllCall("gdi32\GetStockObject", "int", 19, "ptr"), "ptr")
        oldColor := DllCall("gdi32\SetDCPenColor", "ptr", hdc, "uint", UIThemeRgb(disabled ? p["disabled"] : p["white"]), "uint")
        try {
            if checked = 2 {
                DllCall("gdi32\MoveToEx", "ptr", hdc, "int", x+Round(size*.25), "int", y+Floor(size/2), "ptr", 0)
                DllCall("gdi32\LineTo", "ptr", hdc, "int", x+Round(size*.75), "int", y+Floor(size/2))
            } else {
                Loop 2 {
                    dy := A_Index-1
                    DllCall("gdi32\MoveToEx", "ptr", hdc, "int", x+Round(size*.22), "int", y+Round(size*.49)+dy, "ptr", 0)
                    DllCall("gdi32\LineTo", "ptr", hdc, "int", x+Round(size*.43), "int", y+Round(size*.68)+dy)
                    DllCall("gdi32\LineTo", "ptr", hdc, "int", x+Round(size*.78), "int", y+Round(size*.29)+dy)
                }
            }
        } finally {
            DllCall("gdi32\SetDCPenColor", "ptr", hdc, "uint", oldColor)
            if oldPen
                DllCall("gdi32\SelectObject", "ptr", hdc, "ptr", oldPen)
        }
    }
    labelRect := UIThemeCopyRect(rc)
    NumPut("Int",x+size+gap,labelRect,0)
    ; Label is painted separately, guaranteeing readable text on the dark
    ; window even when a native checkbox ignores WM_CTLCOLORSTATIC.
    UIThemeControlText(ctrl, hdc, labelRect, ctrl.Text, disabled ? p["disabled"] : p["text"], 0x10, !disabled && (state & 0x10))
}

UIThemeControlText(ctrl, hdc, rect, text, color, flags, focused := false) {
    previousColor := DllCall("gdi32\SetTextColor", "ptr", hdc, "uint", UIThemeRgb(color), "uint")
    previousMode := DllCall("gdi32\SetBkMode", "ptr", hdc, "int", 1)
    font := SendMessage(0x31, 0, 0, ctrl.Hwnd)
    oldFont := font ? DllCall("gdi32\SelectObject", "ptr", hdc, "ptr", font, "ptr") : 0
    try {
        if SendMessage(0x129, 0, 0, ctrl.Hwnd) & 2 ; UISF_HIDEACCEL
            flags |= 0x100000
        if flags & 0x10 { ; DT_WORDBREAK: retain full disclosure, not ellipsis.
            extent := UIThemeCopyRect(rect.Ptr)
            DllCall("DrawTextW", "ptr", hdc, "wstr", text, "int", -1, "ptr", extent, "uint", flags | 0x400)
            height := NumGet(extent,12,"Int")-NumGet(extent,4,"Int")
            available := NumGet(rect,12,"Int")-NumGet(rect,4,"Int")
            if height < available
                NumPut("Int",NumGet(rect,4,"Int")+Floor((available-height)/2),rect,4)
        }
        DllCall("DrawTextW", "ptr", hdc, "wstr", text, "int", -1, "ptr", rect, "uint", flags)
        if focused
            DllCall("DrawFocusRect", "ptr", hdc, "ptr", rect)
    } finally {
        if oldFont
            DllCall("gdi32\SelectObject", "ptr", hdc, "ptr", oldFont)
        DllCall("gdi32\SetTextColor", "ptr", hdc, "uint", previousColor)
        DllCall("gdi32\SetBkMode", "ptr", hdc, "int", previousMode)
    }
}

; Documented per-window subclassing only for controls whose native dark
; visuals ignore the palette. Windows still owns selection/input/events.
UIThemeSubclassCallback() {
    static proc := CallbackCreate(UIThemeSubclassProc, , 6)
    return proc
}

UIThemeSubclass(hwnd, kind) {
    proc := UIThemeSubclassCallback()
    ; A repeated SetWindowSubclass for the same (proc,id) updates refData.
    DllCall("comctl32\SetWindowSubclass", "ptr", hwnd, "ptr", proc, "uptr", 1, "uptr", kind)
}

UIThemeSubclassProc(hwnd, msg, wParam, lParam, id, kind) {
    global _uiThemeInstalled, _uiThemeEffective
    if msg = 0x82 { ; WM_NCDESTROY
        DllCall("RemovePropW","ptr",hwnd,"str","AI.Tools.Dark.Hot","ptr")
        DllCall("comctl32\RemoveWindowSubclass","ptr",hwnd,"ptr",UIThemeSubclassCallback(),"uptr",id)
        return DllCall("comctl32\DefSubclassProc","ptr",hwnd,"uint",msg,"uptr",wParam,"ptr",lParam,"ptr")
    }
    dark := IsSet(_uiThemeInstalled) && _uiThemeInstalled && IsSet(_uiThemeEffective) && _uiThemeEffective="dark"
    if dark && (msg = 0xF || msg = 0x318 || msg = 0x317) {
        ps := Buffer(A_PtrSize = 8 ? 72 : 64, 0)
        hdc := msg = 0xF ? DllCall("BeginPaint","ptr",hwnd,"ptr",ps,"ptr") : wParam
        try {
            if hdc {
                rc := Buffer(16, 0)
                DllCall("GetClientRect","ptr",hwnd,"ptr",rc)
                if kind = 1
                    UIThemePaintHeader(hwnd, hdc, rc)
                else {
                    ctrl := GuiCtrlFromHwnd(hwnd)
                    if IsObject(ctrl) {
                        if kind = 2
                            UIThemePaintButton(ctrl, hdc, rc, UIThemeButtonState(hwnd))
                        else UIThemePaintCombo(ctrl, hdc, rc)
                    }
                }
            }
        } finally {
            if msg = 0xF
                DllCall("EndPaint","ptr",hwnd,"ptr",ps)
        }
        return 0
    }
    result := DllCall("comctl32\DefSubclassProc","ptr",hwnd,"uint",msg,"uptr",wParam,"ptr",lParam,"ptr")
    ; Native interaction is unchanged. Repaint on transitions (rather than
    ; a timer or replacing the control) to prevent a standard hover/press
    ; paint slipping through. WM_MOUSELEAVE is requested by native controls.
    if dark && kind != 1 && (msg = 0x200 || msg = 0x2A3 || msg = 0x201 || msg = 0x202 || msg = 0x7 || msg = 0x8 || msg = 0xA || msg = 0xC || msg = 0xF3 || msg = 0xF4 || msg = 0x14E || msg = 0x14F || msg = 0x100 || msg = 0x101) {
        if msg = 0x200 {
            if DllCall("GetPropW","ptr",hwnd,"str","AI.Tools.Dark.Hot","ptr")
                return result
            DllCall("SetPropW","ptr",hwnd,"str","AI.Tools.Dark.Hot","ptr",1)
            tme := Buffer(A_PtrSize = 8 ? 24 : 16,0)
            NumPut("UInt",tme.Size,"UInt",2,"Ptr",hwnd,tme)
            DllCall("TrackMouseEvent","ptr",tme)
        } else if msg = 0x2A3
            DllCall("RemovePropW","ptr",hwnd,"str","AI.Tools.Dark.Hot","ptr")
        DllCall("InvalidateRect","ptr",hwnd,"ptr",0,"int",0)
    }
    return result
}

UIThemeButtonState(hwnd) {
    state := SendMessage(0xF2,0,0,hwnd) ; BM_GETSTATE (not the paint message)
    point := Buffer(8,0), rect := Buffer(16,0)
    DllCall("GetCursorPos","ptr",point)
    DllCall("GetWindowRect","ptr",hwnd,"ptr",rect)
    x := NumGet(point,0,"Int"), y := NumGet(point,4,"Int")
    hot := x>=NumGet(rect,0,"Int") && x<NumGet(rect,8,"Int") && y>=NumGet(rect,4,"Int") && y<NumGet(rect,12,"Int")
    return ((state & 4) ? 1 : 0) | ((state & 8) ? 0x10 : 0) | ((hot || (state & 0x200) || DllCall("GetPropW","ptr",hwnd,"str","AI.Tools.Dark.Hot","ptr")) ? 0x40 : 0)
}

; Header is a child of SysListView32, not an AHK Gui control. Paint only
; the report header, using live native column rectangles and titles.
UIThemePaintHeader(hwnd, hdc, rc) {
    p := UIThemePalette()
    DllCall("FillRect","ptr",hdc,"ptr",rc,"ptr",UIThemeBrush(p["surface"]))
    list := GuiCtrlFromHwnd(DllCall("GetParent","ptr",hwnd,"ptr"))
    if !IsObject(list)
        return
    Loop SendMessage(0x1200,0,0,hwnd) ; HDM_GETITEMCOUNT
    {
        i := A_Index-1, cell := Buffer(16,0)
        if !SendMessage(0x1207,i,cell.Ptr,hwnd) ; HDM_GETITEMRECT
            continue
        DllCall("FrameRect","ptr",hdc,"ptr",cell,"ptr",UIThemeBrush(p["border"]))
        DllCall("InflateRect","ptr",cell,"int",-5,"int",-1)
        UIThemeControlText(list,hdc,cell,list.GetText(0,i+1),p["text"],0x4|0x20|0x8000|0x800)
    }
}

UIThemeListDraw(ctrl, nm) {
    if UIThemeEffective() != "dark"
        return
    stage := NumGet(nm,A_PtrSize=8?24:12,"UInt")
    if stage = 1
        return 0x20 ; CDRF_NOTIFYITEMDRAW
    if stage != 0x10001
        return
    ; Draw each full visible row from the native header geometry. Suppress
    ; only default painting, never the underlying selected/focused state.
    row := NumGet(nm,A_PtrSize=8?56:36,"UPtr")
    state := NumGet(nm,A_PtrSize=8?64:40,"UInt")
    nativeState := SendMessage(0x102C,row,3,ctrl.Hwnd) ; LVM_GETITEMSTATE
    hdc := NumGet(nm,A_PtrSize=8?32:16,"Ptr")
    rc := UIThemeCopyRect(nm+(A_PtrSize=8?40:20))
    p := UIThemePalette(), selected := nativeState & 2
    fill := selected ? p["selected"] : p["input"]
    DllCall("FillRect","ptr",hdc,"ptr",rc,"ptr",UIThemeBrush(fill))
    header := SendMessage(0x101F,0,0,ctrl.Hwnd)
    if !header
        return
    Loop SendMessage(0x1200,0,0,header) {
        cell := Buffer(16,0)
        if !SendMessage(0x1207,A_Index-1,cell.Ptr,header)
            continue
        DllCall("MapWindowPoints","ptr",header,"ptr",ctrl.Hwnd,"ptr",cell,"uint",2)
        NumPut("Int",NumGet(rc,4,"Int"),cell,4)
        NumPut("Int",NumGet(rc,12,"Int"),cell,12)
        DllCall("FillRect","ptr",hdc,"ptr",cell,"ptr",UIThemeBrush(fill))
        DllCall("InflateRect","ptr",cell,"int",-5,"int",0)
        UIThemeControlText(ctrl,hdc,cell,ctrl.GetText(row+1,A_Index),p["text"],0x4|0x20|0x8000|0x800)
    }
    if (nativeState & 1) && DllCall("GetFocus","ptr")=ctrl.Hwnd
        DllCall("FrameRect","ptr",hdc,"ptr",rc,"ptr",UIThemeBrush(p["accent"]))
    return 4
}

; All current dropdowns are noneditable text lists. Owner-draw list items
; use native CBS_HASSTRINGS, so AHK Add/Delete/Choose/Text stay unchanged.
UIThemeDropDown(g, options, items) {
    UIThemeInstall()
    ctrl := g.AddDropDownList(options " +0x210", items) ; CBS_OWNERDRAWFIXED | CBS_HASSTRINGS
    ctrl._aiThemeCombo := true
    dc := DllCall("GetDC","ptr",ctrl.Hwnd,"ptr")
    if dc {
        font := SendMessage(0x31,0,0,ctrl.Hwnd)
        old := font ? DllCall("gdi32\SelectObject","ptr",dc,"ptr",font,"ptr") : 0
        try {
            tm := Buffer(60,0)
            if DllCall("gdi32\GetTextMetricsW","ptr",dc,"ptr",tm) {
                height := NumGet(tm,0,"Int")+Max(4,Round(4*A_ScreenDPI/96))
                SendMessage(0x153,0,Max(SendMessage(0x154,0,0,ctrl.Hwnd),height),ctrl.Hwnd)
                ; Owner-draw also requires a valid selection-field height.
                SendMessage(0x153,-1,Max(SendMessage(0x154,-1,0,ctrl.Hwnd),height),ctrl.Hwnd)
            }
        } finally {
            if old
                DllCall("gdi32\SelectObject","ptr",dc,"ptr",old)
            DllCall("ReleaseDC","ptr",ctrl.Hwnd,"ptr",dc)
        }
    }
    return ctrl
}

UIThemeDrawComboItem(wParam, data, msg, hwnd) {
    if !data || NumGet(data,0,"UInt")!=3 ; ODT_COMBOBOX
        return
    child := NumGet(data,A_PtrSize=8?24:20,"Ptr"), ctrl := GuiCtrlFromHwnd(child)
    if !IsObject(ctrl) || ctrl.Type!="DropDownList" || !ctrl.HasOwnProp("_aiThemeCombo")
        return
    item := NumGet(data,8,"UInt"), state := NumGet(data,16,"UInt")
    hdc := NumGet(data,A_PtrSize=8?32:24,"Ptr")
    rc := UIThemeCopyRect(data+(A_PtrSize=8?40:28))
    ; System colors for high contrast; the owner must draw even in light mode.
    p := UIThemePalette(), selected := state & 1, disabled := state & 4, contrast := UIThemeEffective()="contrast"
    bg := contrast ? UIThemeSystemColor(selected?13:5) : (selected?p["selected"]:p["input"])
    fg := contrast ? UIThemeSystemColor(disabled?17:(selected?14:8)) : (disabled?p["disabled"]:p["text"])
    DllCall("FillRect","ptr",hdc,"ptr",rc,"ptr",contrast?DllCall("GetSysColorBrush","int",selected?13:5,"ptr"):UIThemeBrush(bg))
    if item!=0xFFFFFFFF {
        length := SendMessage(0x149,item,0,child) ; CB_GETLBTEXTLEN
        if length>=0 {
            buf := Buffer((length+1)*2,0)
            SendMessage(0x148,item,buf.Ptr,child)
            DllCall("InflateRect","ptr",rc,"int",-4,"int",0)
            UIThemeControlText(ctrl,hdc,rc,StrGet(buf,"UTF-16"),fg,0x4|0x20|0x8000|0x800,!!(state&0x10))
        }
    }
    return 1
}
UIThemeSystemColor(index) => UIThemeRgb(DllCall("GetSysColor","int",index,"uint"))

UIThemeComboText(hwnd) {
    item := SendMessage(0x147,0,0,hwnd) ; CB_GETCURSEL
    if item<0 || item=0xFFFFFFFF
        return ""
    length := SendMessage(0x149,item,0,hwnd)
    if length<=0
        return ""
    buf := Buffer((length+1)*2,0)
    SendMessage(0x148,item,buf.Ptr,hwnd)
    return StrGet(buf,"UTF-16")
}

UIThemePaintCombo(ctrl, hdc, rc) {
    global _uiThemeTraceCombo
    p := UIThemePalette(), enabled := ctrl.Enabled
    DllCall("FillRect","ptr",hdc,"ptr",rc,"ptr",UIThemeBrush(enabled?p["input"]:p["disabledBg"]))
    focus := DllCall("GetFocus","ptr")=ctrl.Hwnd
    DllCall("FrameRect","ptr",hdc,"ptr",rc,"ptr",UIThemeBrush(focus?p["accent"]:p["border"]))
    textRect := UIThemeCopyRect(rc), right := NumGet(rc,8,"Int"), bottom := NumGet(rc,12,"Int")
    dpi := A_ScreenDPI
    try dpi := DllCall("GetDpiForWindow","ptr",ctrl.Hwnd,"uint")
    arrowWidth := Max(16,Round(24*dpi/96))
    NumPut("Int",right-arrowWidth,textRect,8)
    DllCall("InflateRect","ptr",textRect,"int",-4,"int",-1)
    selectedText := UIThemeComboText(ctrl.Hwnd)
    ; Combo boxes may have their own internal drawing state; render text
    ; with a saved HDC state and an explicit font, color and mapping.
    saved := DllCall("gdi32\SaveDC","ptr",hdc,"int")
    try {
        font := SendMessage(0x31,0,0,ctrl.Hwnd)
        if font
            DllCall("gdi32\SelectObject","ptr",hdc,"ptr",font,"ptr")
        DllCall("gdi32\SetBkMode","ptr",hdc,"int",1)
        DllCall("gdi32\SetTextColor","ptr",hdc,"uint",UIThemeRgb(enabled?p["text"]:p["disabled"]))
        drawn := DllCall("DrawTextW","ptr",hdc,"wstr",selectedText,"int",StrLen(selectedText),"ptr",textRect,"uint",0x4|0x20|0x8000|0x800,"int")
        if IsSet(_uiThemeTraceCombo) && _uiThemeTraceCombo {
            clip := Buffer(16,0), clipType := DllCall("gdi32\GetClipBox","ptr",hdc,"ptr",clip,"int")
            FileAppend("Combo paint: text=" selectedText "; dpi=" dpi "; rect=" NumGet(textRect,0,"Int") "," NumGet(textRect,4,"Int") "," NumGet(textRect,8,"Int") "," NumGet(textRect,12,"Int") "; result=" drawn "; clip=" clipType " " NumGet(clip,0,"Int") "," NumGet(clip,4,"Int") "," NumGet(clip,8,"Int") "," NumGet(clip,12,"Int") "; font=" font "`n","*")
        }
    } finally {
        if saved
            DllCall("gdi32\RestoreDC","ptr",hdc,"int",saved)
    }
    center := right-Floor(arrowWidth/2), middle := Floor(bottom/2)
    old := DllCall("gdi32\SelectObject","ptr",hdc,"ptr",DllCall("gdi32\GetStockObject","int",19,"ptr"),"ptr")
    previous := DllCall("gdi32\SetDCPenColor","ptr",hdc,"uint",UIThemeRgb(enabled?p["text"]:p["disabled"]),"uint")
    try {
        DllCall("gdi32\MoveToEx","ptr",hdc,"int",center-4,"int",middle-2,"ptr",0)
        DllCall("gdi32\LineTo","ptr",hdc,"int",center,"int",middle+2)
        DllCall("gdi32\LineTo","ptr",hdc,"int",center+5,"int",middle-3)
    } finally {
        DllCall("gdi32\SetDCPenColor","ptr",hdc,"uint",previous)
        if old
            DllCall("gdi32\SelectObject","ptr",hdc,"ptr",old)
    }
}

UIThemeRichColors(ctrl, spans) {
    mode := UIThemeEffective(), p := UIThemePalette(), contrast := mode = "contrast"
    hwnd := ctrl.Hwnd, sel := Buffer(8, 0), scroll := Buffer(8, 0)
    SendMessage(0x434, 0, sel.Ptr, hwnd) ; EM_EXGETSEL
    SendMessage(0x4DD, 0, scroll.Ptr, hwnd) ; EM_GETSCROLLPOS
    SendMessage(0x443, contrast ? 1 : 0, contrast ? 0 : UIThemeRgb(p["surface"]), hwnd)
    ; Color-only formatting: keep bold and all verified UTF-16 ranges, and
    ; preserve native text selection and scroll on a theme change.
    cf := Buffer(92, 0)
    NumPut("UInt", 92, cf), NumPut("UInt", 0x40000000, cf, 4)
    NumPut("UInt", contrast ? 0x40000000 : 0, cf, 8)
    NumPut("UInt", UIThemeRgb(p["text"]), cf, 20)
    SendMessage(0x444, 4, cf.Ptr, hwnd) ; SCF_ALL
    if !contrast {
        NumPut("UInt", UIThemeRgb(p["accent"]), cf, 20)
        for _, span in spans {
            start := span["start"] - 1
            SendMessage(0xB1, start, start + span["length"], hwnd)
            SendMessage(0x444, 1, cf.Ptr, hwnd)
        }
    }
    SendMessage(0x437, 0, sel.Ptr, hwnd)
    SendMessage(0x4DE, 0, scroll.Ptr, hwnd)
}

UIThemeResponseDocument(doc) {
    p := UIThemePalette(), contrast := UIThemeEffective() = "contrast"
    bg := contrast ? "Window" : "#" Format("{:06X}", p["window"])
    surface := contrast ? "Window" : "#" Format("{:06X}", p["surface"])
    text := contrast ? "WindowText" : "#" Format("{:06X}", p["text"])
    accent := contrast ? "WindowText" : "#" Format("{:06X}", p["accent"])
    border := contrast ? "WindowText" : "#" Format("{:06X}", p["border"])
    ; Concrete CSS works even in the IE document mode used by Shell.Explorer.
    css := "html,body,#toc-container {background-color:" bg ";color:" text ";} "
        . "a,a:link,a:visited,h1,h2,h3,h4,h5,h6 {color:" accent ";} "
        . "em,strong,blockquote {color:" text ";} "
        . "pre,code,table.normal tr th,table.normal tr td,.header-menu {color:" text ";background:" surface ";border-color:" border ";} "
        . "blockquote,hr,.underline,#toc-container {border-color:" border ";}"
    style := doc.getElementById("ai-tools-appearance")
    if !IsObject(style) {
        style := doc.createElement("style")
        style.type := "text/css", style.id := "ai-tools-appearance"
        doc.getElementsByTagName("head").item(0).appendChild(style)
    }
    style.styleSheet.cssText := css
}
