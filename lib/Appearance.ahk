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
    OnMessage(0x1A, UIThemeSettingChange) ; WM_SETTINGCHANGE
    OnMessage(0x31A, UIThemeSettingChange) ; WM_THEMECHANGED
    OnExit(UIThemeStopMonitoring)
}

UIThemeSettingChange(*) {
    ; Coalesce broadcasts to all existing windows; no periodic timer.
    SetTimer(UIThemeRefresh, -1)
}

UIThemeStopMonitoring(*) {
    SetTimer(UIThemeRefresh, 0)
    for _, message in [0x133, 0x134, 0x135, 0x138]
        OnMessage(message, UIThemeCtlColor, 0)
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
            if header
                UIThemeSetNative(header, dark ? "DarkMode_ItemsView" : "")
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
        } else if type = "Text" {
            ; Also set the AHK native text color so static disclosure labels
            ; retain contrast even when no CTLCOLOR callback is dispatched.
            ctrl.SetFont(contrast ? "cDefault" : "c" Format("{:06X}", p["text"]))
        } else if type = "Edit" || type = "DropDownList" || type = "ComboBox" || type = "Slider" {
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
    p := UIThemePalette(), primary := ctrl.Gui._aiTheme.Has(ctrl.Hwnd)
    disabled := !DllCall("IsWindowEnabled", "ptr", ctrl.Hwnd) || (state & 4)
    if ctrl.Type = "CheckBox" {
        UIThemeCheckBoxDraw(ctrl, hdc, rc, state, p, disabled)
        return 4
    }
    fill := disabled ? p["disabledBg"] : (primary ? p["primary"] : ((state & 0x41) ? p["hover"] : p["button"]))
    fg := disabled ? p["disabled"] : (primary ? p["white"] : p["text"])
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", UIThemeBrush(fill))
    DllCall("FrameRect", "ptr", hdc, "ptr", rc, "ptr", UIThemeBrush(primary && !disabled ? p["primary"] : p["border"]))
    padded := UIThemeCopyRect(rc)
    DllCall("InflateRect", "ptr", padded, "int", -4, "int", -2)
    UIThemeControlText(ctrl, hdc, padded, ctrl.Text, fg, 0x1 | 0x4 | 0x20 | 0x8000, !disabled && (state & 0x10))
    return 4 ; CDRF_SKIPDEFAULT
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
