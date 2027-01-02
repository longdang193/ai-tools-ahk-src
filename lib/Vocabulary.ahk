; Vocabulary.ahk - reusable native AHK window.
#Include %A_LineFile%\..\VocabularyImage.ahk
#Include %A_LineFile%\..\VocabularyStudySettings.ahk
global _vocabMenuHandler := VocabFromMenu
global _vocabAskMenuHandler := VocabAskFromMenu
global _vocabWindow := ""
global _vocabCache := Map()
global _vocabState := ""
global _vocabBusy := false
global _vocabModal := ""
global _vocabCaptureDispatch := false

VocabMine(*) {
    if IsObject(_vocabModal) {
        _vocabModal.Show()
        return
    }
    if IsObject(_vocabWindow) && WinActive("ahk_id " _vocabWindow["gui"].Hwnd)
        return
    if IsRequestOrCaptureBusy() || _vocabBusy {
        ShowBusyTooltip()
        return
    }
    VocabCaptureAndShow(GetMenuTargetWindow())
}

VocabFromMenu(*) {
    global _pendingTargetHwnd, _pendingSelection, _pendingSelectionReady
    ; Native menu captures the original foreground before it is opened.
    target := _pendingTargetHwnd
    prior := _pendingSelectionReady ? _pendingSelection : ""
    if !target && IsObject(prior)
        target := prior.Get("targetContext", Map()).Get("hwnd", 0)
    ; Defer until Windows releases menu focus; never capture the mining popup.
    ClearPendingCaptureContext()
    SetTimer(VocabCaptureFromMenu.Bind(target, prior, A_TickCount + 500), -1)
}

VocabAskFromMenu(*) {
    ClearPendingCaptureContext()
    SetTimer(VocabAskAfterMenu.Bind(A_TickCount + 500), -1)
}

VocabAskAfterMenu(deadline) {
    global _popupMenuOpen
    if _popupMenuOpen && A_TickCount < deadline {
        SetTimer(VocabAskAfterMenu.Bind(deadline), -30)
        return
    }
    VocabAsk()
}

; Unlike Mine, Ask opens a question directly and never captures the source
; window or clipboard. Reopening Ask preserves its current draft and results.
VocabAsk(*) {
    global _vocabWindow
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    try {
        if IsObject(_vocabWindow) && _vocabWindow["ask"] {
            VocabShowWindow(_vocabWindow)
            _vocabWindow["source"].Focus()
        } else {
            VocabShow(Map(), true, false)
        }
    } catch as e
        MsgBox("Vocabulary Capture: " e.Message)
}

VocabCaptureFromMenu(target, prior, deadline) {
    global _popupMenuOpen
    if _popupMenuOpen && A_TickCount < deadline {
        SetTimer(VocabCaptureFromMenu.Bind(target, prior, deadline), -30)
        return
    }
    VocabCaptureAndShow(target, prior)
}

VocabCaptureAndShow(target, prior := "") {
    global _captureActive, _vocabWindow, _vocabBusy
    if IsRequestOrCaptureBusy() || _vocabBusy || IsObject(_vocabModal)
        return
    source := Map("selected", "", "sentence", "", "verified", false)
    _captureActive := true
    try {
        if target && WinActive("ahk_id " target) && (!IsObject(_vocabWindow) || target != _vocabWindow["gui"].Hwnd) {
            process := StrLower(WinGetProcessName("ahk_id " target))
            if !RegExMatch(process, "i)^(?:windowsterminal|conhost|cmd|powershell|pwsh|mintty|wezterm-gui|alacritty|keepass.*|1password|bitwarden)\.exe$") {
                direct := VocabReadSelection(target)
                if direct.Get("blocked", false) {
                    source["blocked"] := true
                } else if direct.Get("selected", "") != "" {
                    if !IsObject(prior) || !prior.Get("ok", false) || StrCompare(Trim(prior["text"]), Trim(direct["selected"]), true) = 0
                        source := direct
                    else
                        source := Map("selected", prior["text"], "sentence", Trim(prior["text"]), "verified", false)
                } else {
                    capture := IsObject(prior) ? prior : CaptureExistingSelection(target, CLIPBOARD_WAIT_SHORT, CaptureTargetContext(target))
                    if IsObject(capture) && capture.Get("ok", false) && StrLen(capture.Get("text", "")) <= 4000 {
                        text := Trim(capture["text"])
                        ; Clipboard cannot establish both sentence boundaries.
                        verified := false
                        source := Map("selected", text, "sentence", text, "verified", verified)
                    }
                }
            }
        }
    } catch {
        ; Manual entry is always available, never send an unverified stale clipboard.
    } finally {
        _captureActive := false
        SchedulePendingReloadIfIdle()
    }
    try VocabShow(source)
    catch as e
        MsgBox("Vocabulary Capture: " e.Message)
}

VocabEnsureState() {
    global _vocabState
    if !IsObject(_vocabState)
        _vocabState := VocabLoadState()
    return _vocabState
}

VocabShow(source, ask := false, newCapture := true, activate := true) {
    global _vocabCaptureDispatch
    ; A new capture cannot interrupt the source/anchor/window update. The
    ; bridge's low-numbered WM_COPYDATA message can interrupt Critical, so
    ; its admission check also observes this guard.
    previousCritical := A_IsCritical
    Critical("On")
    _vocabCaptureDispatch := true
    try VocabOpenCapture(source, ask, newCapture, activate)
    finally {
        _vocabCaptureDispatch := false
        Critical(previousCritical)
    }
}

VocabOpenCapture(source, ask, newCapture, activate) {
    global _vocabWindow
    state := VocabEnsureState()
    if !IsObject(_vocabWindow)
        _vocabWindow := VocabBuildWindow()
    w := _vocabWindow
    VocabCancelPendingAuto(w)
    VocabCancelCorrectionContinuation(w)
    w["captureRevision"]++
    w["preparedSource"] := ""
    VocabEndCellEdit(w, false)
    if w["ask"] != ask
        w["drafts"][w["ask"] ? "ask" : "mine"] := w["source"].Value
    w["ask"] := ask
    w["heading"].Text := ask ? "Ask && Mine" : "Mine vocabulary"
    w["modeButton"].Text := ask ? "Mine sentence" : "Ask && Mine"
    w["sourceLabel"].Text := ask ? "Question or situation" : "Original text"
    w["request"].Visible := !ask
    w["enrich"].Visible := !ask
    w["imageButton"].Visible := !ask
    w["selectedButton"].Visible := !ask
    w["source"].Value := source.Get("sentence", w["drafts"].Get(ask ? "ask" : "mine", ""))
    w["resultSource"] := ""
    w["resultEffective"] := ""
    w["resultLanguage"] := ""
    w["generationRoute"] := ""
    w["imageRetry"] := ""
    w["correctedButton"].Visible := false
    w["selected"] := source.Get("selected", "")
    w["verified"] := source.Get("verified", false)
    w["request"].Value := !ask && source.Get("prefill", false) ? w["selected"] : ""
    w["rows"] := []
    w["exampleVariants"] := Map()
    w["rowEdits"] := Map()
    ; Language and learning profile controls live only in Settings.
    w["language"].Visible := false
    w["status"].Text := ask ? "Describe a situation or ask how to say something. Generate when ready."
        : (source.Get("blocked", false) ? "Protected or oversized selection. Paste text manually."
        : (w["verified"] ? "Sentence recovered. Ready to mine." : "Review the original text before generating."))
    VocabRenderRows()
    VocabShowWindow(w, activate)
    if ask
        w["source"].Focus()
    if !ask && newCapture && VocabAutoGenerateEnabled(state) && VocabCanAutoGenerateSource(source)
        VocabScheduleAutoGenerate(w)
}

VocabCanAutoGenerateSource(source) {
    ; UIA verified sentences and the bridge's validated exact caption/expression
    ; are explicit captures. An uncertain clipboard fallback must be reviewed.
    if source.Get("blocked", false) || !(source.Get("verified", false) || source.Get("captionVerified", false))
        return false
    sentence := Trim(source.Get("sentence", ""), " `t`r`n")
    selected := Trim(source.Get("selected", ""), " `t`r`n")
    return sentence != "" && StrLen(sentence) <= 4000 && selected != "" && InStr(sentence, selected, true)
}

VocabCancelPendingAuto(w) {
    ; One shared one-shot timer, never a polling loop. A manual action or
    ; replacement capture consumes the pending auto-generation immediately.
    if IsObject(w.Get("autoCapture", "")) {
        w["autoCapture"] := ""
        SetTimer(VocabRunAutoGenerate, 0)
    }
}

VocabScheduleAutoGenerate(w) {
    w["autoCapture"] := Map("source", w["source"].Value, "selected", w["selected"])
    ; In particular, do not start provider work inside the synchronous Chrome
    ; WM_COPYDATA handler. Acknowledge and return to the browser first.
    SetTimer(VocabRunAutoGenerate, -1)
}

VocabRunAutoGenerate() {
    global _vocabWindow, _vocabBusy, _vocabModal, _vocabCaptureDispatch
    ; Claim the capture before starting the existing asynchronous request.
    ; WM_COPYDATA may interrupt even a critical AHK thread, so the bridge
    ; observes this short-lived admission guard as well.
    previousCritical := A_IsCritical
    Critical("On")
    _vocabCaptureDispatch := true
    try {
        w := _vocabWindow
        if !IsObject(w)
            return
        pending := w.Get("autoCapture", "")
        if !IsObject(pending)
            return
        VocabCancelPendingAuto(w)
        ; User edits, settings/mode changes, hiding the popup, or another request
        ; cancel the automatic action. Never retry a skipped capture in background.
        if w["ask"] || _vocabBusy || IsObject(_vocabModal) || IsRequestOrCaptureBusy()
            || !VocabAutoGenerateEnabled(VocabEnsureState())
            || !DllCall("IsWindowVisible", "ptr", w["gui"].Hwnd, "int")
            || StrCompare(w["source"].Value, pending["source"], true) != 0
            || StrCompare(w["selected"], pending["selected"], true) != 0
            return
        VocabGenerate(false)
    } finally {
        _vocabCaptureDispatch := false
        Critical(previousCritical)
    }
}

VocabHideWindow(w) {
    VocabCancelPendingAuto(w)
    VocabCancelCorrectionContinuation(w)
    VocabEndCellEdit(w, true)
    w["gui"].Hide()
    return 1
}

VocabSwitchMode(*) {
    global _vocabWindow
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    VocabEndCellEdit(_vocabWindow, true)
    VocabShow(Map(), !_vocabWindow["ask"], false)
}

VocabBuildWindow() {
    g := Gui("+AlwaysOnTop +ToolWindow +Resize +MinSize640x585", "AI Tools · Vocabulary Capture")
    g.SetFont("s10", "Segoe UI")
    g.SetFont("s16 Bold")
    heading := g.AddText("x18 y14 w277 h30", "Mine vocabulary")
    g.SetFont("s10 Norm")
    language := g.AddText("x18 y48 w490 h22 Hidden", "")
    modeButton := g.AddButton("x340 y16 w158 h32", "Ask && Mine")
    settings := g.AddButton("x506 y16 w88 h32", "Settings")
    exports := g.AddButton("x600 y16 w92 h32", "Export list")
    sourceLabel := g.AddText("x18 y76 w490", "Original text")
    imageButton := g.AddButton("x180 y71 w120 h24", "Capture image...")
    selectedButton := g.AddButton("x306 y71 w126 h24", "Use selected text")
    correctedButton := g.AddButton("x532 y71 w160 h24 Hidden", "View corrected text")
    source := g.AddEdit("x18 y98 w674 h95 WantTab Wrap", "")
    generate := g.AddButton("x18 y202 w132 h33 Default", "Generate")
    regenerate := g.AddButton("x158 y202 w116 h33", "Regenerate")
    request := g.AddEdit("x282 y204 w254 h30", "")
    enrich := g.AddButton("x544 y202 w148 h33", "+ Add expression")
    status := g.AddText("x18 y244 w578 h23", "")
    statusDetails := g.AddButton("x604 y244 w88 h23", "Details...")
    list := g.AddListView("x18 y274 w674 h166", ["Word / phrase", "Meaning", "Anki status"])
    list.ModifyCol(1, 210), list.ModifyCol(2, 325), list.ModifyCol(3, 110)
    cellEditor := g.AddEdit("x0 y0 w100 h24 Hidden -Multi", "")
    listSplitter := g.AddText("x18 y442 w674 h12 Center +0x100", "")
    exampleLabel := g.AddText("x18 y449 w365", "Example in context")
    newExample := g.AddButton("x388 y442 w140 h27 Disabled", "New example")
    toggleExample := g.AddButton("x534 y442 w158 h27 Disabled", "Use original")
    module := DllCall("LoadLibrary", "str", "Msftedit.dll", "ptr")
    if module {
        example := g.AddCustom("x18 y471 w674 h65 ClassRICHEDIT50W +0x800 +0x4 +0x200000")
        ; ES_READONLY + ES_MULTILINE; formatting sent only to our own control.
    } else {
        example := g.AddEdit("x18 y471 w674 h65 ReadOnly Wrap VScroll", "")
    }
    translationSplitter := g.AddText("x18 y538 w674 h12 Center +0x100", "")
    translationLabel := g.AddText("x18 y551 w674 h19", "Sentence translation")
    translation := g.AddEdit("x18 y570 w674 h100 ReadOnly Wrap VScroll", "")
    add := g.AddButton("x18 y586 w158 h32 Disabled", "+ Add selected")
    selectAll := g.AddButton("x184 y586 w100 h32 Disabled", "Select all")
    cancel := g.AddButton("x508 y586 w88 h32 Disabled", "Cancel AI")
    close := g.AddButton("x604 y586 w88 h32", "Close")
    w := Map("gui", g, "source", source, "language", language, "request", request, "status", status, "statusDetails", statusDetails,
        "cellEditor", cellEditor, "cellEdit", "", "rowEdits", Map(),
        "list", list, "listSplitter", listSplitter, "translationSplitter", translationSplitter, "translationLabel", translationLabel, "example", example, "exampleLabel", exampleLabel, "newExample", newExample, "toggleExample", toggleExample, "exampleVariants", Map(), "rich", !!module, "translation", translation, "add", add, "selectAll", selectAll, "cancel", cancel, "close", close,
        "generate", generate, "regenerate", regenerate, "enrich", enrich, "rows", [], "rowStatuses", [], "selected", "", "verified", false,
        "ask", false, "resultSource", "", "resultEffective", "", "resultLanguage", "", "generationRoute", "", "imageRetry", "", "captureRevision", 0, "preparedSource", "", "correctionNext", "", "correctedButton", correctedButton, "imageButton", imageButton, "selectedButton", selectedButton, "drafts", Map(), "heading", heading, "modeButton", modeButton, "sourceLabel", sourceLabel, "settingsButton", settings, "exportButton", exports,
        "layout", Map("width", 710, "height", 730, "weights", [0.45, 0.20, 0.35], "positions", Map(), "columnWidth", 0, "shown", false, "drag", ""))
    modeButton.OnEvent("Click", VocabSwitchMode)
    source.OnEvent("Change", (*) => VocabInvalidateSource())
    correctedButton.OnEvent("Click", VocabViewCorrected)
    imageButton.OnEvent("Click", VocabImageOpen)
    selectedButton.OnEvent("Click", (*) => VocabUseEditSelection(source,request))
    statusDetails.OnEvent("Click", (*) => VocabStatusDetails(w))
    generate.OnEvent("Click", (*) => VocabGenerate(false))
    regenerate.OnEvent("Click", (*) => VocabGenerate(false, true))
    enrich.OnEvent("Click", (*) => VocabGenerate(true))
    newExample.OnEvent("Click", VocabGenerateExample)
    toggleExample.OnEvent("Click", VocabToggleExample)
    add.OnEvent("Click", VocabAddSelected)
    selectAll.OnEvent("Click", (*) => VocabSelectAll())
    list.OnEvent("ItemSelect", (*) => VocabShowDetails())
    list.OnEvent("Click", (*) => VocabShowDetails())
    list.OnNotify(-3, VocabCellDoubleClick.Bind(w)) ; NM_DBLCLK includes exact row and subitem
    cellEditor.OnEvent("LoseFocus", (*) => VocabEndCellEdit(w, true))
    settings.OnEvent("Click", VocabSettings)
    exports.OnEvent("Click", VocabQueue)
    cancel.OnEvent("Click", (*) => VocabCancel())
    close.OnEvent("Click", (*) => VocabHideWindow(w))
    g.OnEvent("Close", (*) => VocabHideWindow(w))
    g.OnEvent("Escape", (*) => VocabEscape(g))
    g.OnEvent("Size", VocabOnSize.Bind(w))
    VocabInstallWindowHandlers()
    VocabApplyLayout(w, 710, 730)
    UIThemeApply(g, [generate, add])
    return w
}

; All measurements are GUI logical units. Use the same layout in both modes.
; The first show has a larger translation pane; subsequent shows retain size.
VocabShowWindow(w, activate := true) {
    layout := w["layout"]
    if layout["shown"] {
        w["gui"].Show(activate ? "" : "NA")
        return
    }
    MonitorGetWorkArea(, &left, &top, &right, &bottom)
    scale := A_ScreenDPI / 96
    width := Max(640, Min(710, Floor((right-left) / scale) - 24))
    height := Max(585, Min(730, Floor((bottom-top) / scale) - 54))
    w["gui"].Show("w" width " h" height (activate ? "" : " NA"))
    layout["shown"] := true
}

VocabPaneMinima() => [78, 56, 64]

VocabPaneHeights(height, weights) {
    mins := VocabPaneMinima()
    extra := Max(0, height - 361 - mins[1] - mins[2] - mins[3])
    first := Max(0, Min(extra, Round(extra * weights[1])))
    second := Max(0, Min(extra - first, Round(extra * weights[2])))
    return [mins[1] + first, mins[2] + second, mins[3] + extra - first - second]
}

VocabResizePanes(heights, split, delta) {
    mins := VocabPaneMinima()
    adjusted := heights.Clone()
    change := Max(mins[split] - heights[split], Min(delta, heights[split + 1] - mins[split + 1]))
    adjusted[split] += change
    adjusted[split + 1] -= change
    return adjusted
}

VocabPaneWeights(heights, fallback) {
    mins := VocabPaneMinima()
    extra := heights[1] + heights[2] + heights[3] - mins[1] - mins[2] - mins[3]
    if extra <= 0
        return fallback
    return [(heights[1] - mins[1]) / extra, (heights[2] - mins[2]) / extra, (heights[3] - mins[3]) / extra]
}

VocabOnSize(w, guiObj, minMax, width, height) {
    if minMax = -1
        return
    VocabEndCellEdit(w, true)
    VocabEndSplitterDrag(w)
    VocabApplyLayout(w, width, height)
}

VocabMove(w, name, x, y, width, height) {
    ; During drag most controls do not move. Skip redundant Win32 writes.
    pos := x "|" y "|" width "|" height
    positions := w["layout"]["positions"]
    if positions.Get(name, "") != pos {
        w[name].Move(x, y, width, height)
        positions[name] := pos
    }
}

VocabApplyLayout(w, width, height, panes := unset) {
    layout := w["layout"]
    width := Max(640, width), height := Max(585, height)
    if !IsSet(panes)
        panes := VocabPaneHeights(height, layout["weights"])
    layout["width"] := width, layout["height"] := height, layout["heights"] := panes
    margin := 18, contentW := width - 2*margin
    exportX := width - margin - 92, settingsX := exportX - 6 - 88, modeX := settingsX - 6 - 158
    VocabMove(w, "heading", margin, 14, modeX - margin - 8, 30)
    VocabMove(w, "modeButton", modeX, 16, 158, 32)
    VocabMove(w, "settingsButton", settingsX, 16, 88, 32)
    VocabMove(w, "exportButton", exportX, 16, 92, 32)
    VocabMove(w, "sourceLabel", margin, 54, 146, 20)
    VocabMove(w, "imageButton", margin + 146, 48, 116, 25)
    VocabMove(w, "selectedButton", margin + 268, 48, 128, 25)
    VocabMove(w, "correctedButton", width - margin - 160, 48, 160, 25)
    VocabMove(w, "source", margin, 76, contentW, 80)
    VocabMove(w, "generate", margin, 165, 132, 33)
    VocabMove(w, "regenerate", 158, 165, 116, 33)
    enrichX := width - margin - 148
    VocabMove(w, "request", 282, 167, enrichX - 282 - 8, 30)
    VocabMove(w, "enrich", enrichX, 165, 148, 33)
    VocabMove(w, "status", margin, 205, contentW - 96, 23)
    VocabMove(w, "statusDetails", width - margin - 88, 204, 88, 24)
    listY := 229
    VocabMove(w, "list", margin, listY, contentW, panes[1])
    if layout["columnWidth"] != contentW {
        usable := contentW - 25
        statusWidth := 110
        first := Max(155, Round((usable - statusWidth) * 0.38))
        w["list"].ModifyCol(1, first), w["list"].ModifyCol(2, usable - first - statusWidth)
        w["list"].ModifyCol(3, statusWidth)
        layout["columnWidth"] := contentW
    }
    split1 := listY + panes[1]
    VocabMove(w, "listSplitter", margin, split1, contentW, 12)
    headerY := split1 + 17
    toggleX := width - margin - 158, newX := toggleX - 6 - 140
    VocabMove(w, "exampleLabel", margin, headerY + 5, newX - margin - 8, 23)
    VocabMove(w, "newExample", newX, headerY, 140, 27)
    VocabMove(w, "toggleExample", toggleX, headerY, 158, 27)
    exampleY := headerY + 30
    VocabMove(w, "example", margin, exampleY, contentW, panes[2])
    split2 := exampleY + panes[2]
    VocabMove(w, "translationSplitter", margin, split2, contentW, 12)
    translationLabelY := split2 + 17
    VocabMove(w, "translationLabel", margin, translationLabelY, contentW, 19)
    VocabMove(w, "translation", margin, translationLabelY + 20, contentW, panes[3])
    bottomY := height - 40
    VocabMove(w, "add", margin, bottomY, 158, 32)
    VocabMove(w, "selectAll", 184, bottomY, 100, 32)
    closeX := width - margin - 88
    VocabMove(w, "cancel", closeX - 96, bottomY, 88, 32)
    VocabMove(w, "close", closeX, bottomY, 88, 32)
}

VocabInstallWindowHandlers() {
    static installed := false
    if installed
        return
    OnMessage(0x201, VocabSplitterDown) ; WM_LBUTTONDOWN
    OnMessage(0x200, VocabSplitterMove) ; WM_MOUSEMOVE
    OnMessage(0x202, VocabSplitterUp)   ; WM_LBUTTONUP
    OnMessage(0x215, VocabSplitterCaptureChanged) ; WM_CAPTURECHANGED
    OnMessage(0x20, VocabSplitterCursor) ; WM_SETCURSOR
    OnMessage(0x100, VocabListKeyDown) ; WM_KEYDOWN
    OnMessage(0x20A, VocabListScroll) ; WM_MOUSEWHEEL
    OnMessage(0x115, VocabListScroll) ; WM_VSCROLL
    OnMessage(0x114, VocabListScroll) ; WM_HSCROLL
    installed := true
}

VocabSplitterIndex(w, hwnd) {
    if hwnd = w["listSplitter"].Hwnd
        return 1
    if hwnd = w["translationSplitter"].Hwnd
        return 2
    return 0
}

VocabCursorY() {
    point := Buffer(8)
    DllCall("GetCursorPos", "ptr", point.Ptr)
    return NumGet(point, 4, "int")
}

VocabSplitterDown(wParam, lParam, msg, hwnd) {
    global _vocabWindow
    if !IsObject(_vocabWindow)
        return
    w := _vocabWindow
    if hwnd = w["list"].Hwnd || VocabSplitterIndex(w, hwnd)
        VocabEndCellEdit(w, true)
    index := VocabSplitterIndex(w, hwnd)
    if !index
        return
    rect := Buffer(16)
    DllCall("GetClientRect", "ptr", w["gui"].Hwnd, "ptr", rect.Ptr)
    layout := w["layout"]
    scale := Max(0.1, NumGet(rect, 12, "int") / layout["height"])
    layout["drag"] := Map("hwnd", hwnd, "split", index, "y", VocabCursorY(), "scale", scale, "heights", layout["heights"].Clone())
    DllCall("SetCapture", "ptr", hwnd, "ptr")
    if DllCall("GetCapture", "ptr") != hwnd
        layout["drag"] := ""
    return 0
}

VocabSplitterMove(wParam, lParam, msg, hwnd) {
    global _vocabWindow
    if !IsObject(_vocabWindow)
        return
    w := _vocabWindow, layout := w["layout"], drag := layout["drag"]
    if !IsObject(drag) {
        if VocabSplitterIndex(w, hwnd) {
            VocabSetResizeCursor()
            return 0
        }
        return
    }
    if hwnd != drag["hwnd"]
        return
    if !(wParam & 1) || DllCall("GetCapture", "ptr") != hwnd {
        VocabEndSplitterDrag(w)
        return
    }
    delta := Round((VocabCursorY() - drag["y"]) / drag["scale"])
    heights := VocabResizePanes(drag["heights"], drag["split"], delta)
    if heights[drag["split"]] != layout["heights"][drag["split"]] {
        layout["weights"] := VocabPaneWeights(heights, layout["weights"])
        VocabApplyLayout(w, layout["width"], layout["height"], heights)
    }
    return 0
}

VocabSplitterUp(wParam, lParam, msg, hwnd) {
    global _vocabWindow
    if IsObject(_vocabWindow) && IsObject(_vocabWindow["layout"]["drag"])
        && hwnd = _vocabWindow["layout"]["drag"]["hwnd"] {
        VocabEndSplitterDrag(_vocabWindow)
        return 0
    }
}

VocabSplitterCaptureChanged(wParam, lParam, msg, hwnd) {
    global _vocabWindow
    if IsObject(_vocabWindow) && IsObject(_vocabWindow["layout"]["drag"])
        && hwnd = _vocabWindow["layout"]["drag"]["hwnd"]
        _vocabWindow["layout"]["drag"] := ""
}

VocabEndSplitterDrag(w) {
    drag := w["layout"]["drag"]
    if IsObject(drag) {
        w["layout"]["drag"] := ""
        if DllCall("GetCapture", "ptr") = drag["hwnd"]
            DllCall("ReleaseCapture")
    }
}

VocabSplitterCursor(wParam, lParam, msg, hwnd) {
    global _vocabWindow
    if !IsObject(_vocabWindow)
        return
    if VocabSplitterIndex(_vocabWindow, hwnd) || VocabSplitterIndex(_vocabWindow, wParam) {
        VocabSetResizeCursor()
        return 1
    }
}

VocabSetResizeCursor() {
    static resizeCursor := DllCall("LoadCursorW", "ptr", 0, "ptr", 32645, "ptr") ; IDC_SIZENS
    DllCall("SetCursor", "ptr", resizeCursor, "ptr")
}

VocabInvalidateSource() {
    global _vocabWindow
    if !IsObject(_vocabWindow)
        return
    w := _vocabWindow
    VocabCancelPendingAuto(w)
    w["captureRevision"]++
    w["preparedSource"] := ""
    w["generationRoute"] := ""
    VocabCancelCorrectionContinuation(w)
    if w["rows"].Length && !VocabRowsCurrent(w) {
        VocabEndCellEdit(w, false)
        w["rows"] := []
        w["resultEffective"] := ""
        w["correctedButton"].Visible := false
        w["exampleVariants"] := Map()
        w["rowEdits"] := Map()
        w["verified"] := false
        w["status"].Text := w["ask"] ? "Question changed. Generate expressions again." : "Source changed. Generate vocabulary again."
        VocabRenderRows()
    }
}

VocabRowsCurrent(w) {
    if !w["rows"].Length
        return false
    ; A row may contain just one exact sentence from the reviewed passage.
    return StrCompare(Trim(w["source"].Value), w["resultSource"], true) = 0
}

; Status is derived from the exact entry and configured destination already
; used by export. No new AnkiConnect calls or mutations on selection changes.
VocabRowStatuses(w) {
    statuses := []
    if !w["rows"].Length
        return statuses
    dest := ""
    try {
        state := VocabEnsureState()
        dest := VocabDestination(state,w.Get("resultLanguage",""))
    }
    for index, _ in w["rows"] {
        row := IsObject(dest) ? VocabFindQueueRow(state, VocabEffectiveEntry(w, index), dest) : ""
        statuses.Push(IsObject(row) ? row["status"] : "ready")
    }
    return statuses
}

VocabRowStatusLabel(status) {
    switch status {
        case "added": return "Added"
        case "pending": return "Pending"
        case "uncertain", "sending": return "Check Anki"
        default: return "Ready"
    }
}

VocabRefreshRowStatuses(w) {
    previous := w["rowStatuses"]
    w["rowStatuses"] := VocabRowStatuses(w)
    for index, status in w["rowStatuses"] {
        if index > previous.Length || previous[index] != status
            w["list"].Modify(index, "Col3", VocabRowStatusLabel(status))
    }
}

VocabRowCanAdd(w, index) {
    status := index <= w["rowStatuses"].Length ? w["rowStatuses"][index] : "ready"
    return status = "ready" || status = "pending"
}

VocabRenderRows() {
    global _vocabWindow
    w := _vocabWindow
    list := w["list"]
    VocabEndCellEdit(w, false)
    w["rowStatuses"] := VocabRowStatuses(w)
    list.Opt("-Redraw")
    try {
        list.Delete()
        for index, original in w["rows"] {
            entry := VocabEntryWithEdits(w, original, original)
            list.Add("", entry["expression"], entry["meaning"], VocabRowStatusLabel(w["rowStatuses"][index]))
        }
        if w["rows"].Length
            list.Modify(1, "Select Focus Vis")
    } finally list.Opt("+Redraw")
    VocabShowDetails()
}

VocabSelectedIndices(w) {
    selected := []
    index := 0
    while (index := w["list"].GetNext(index)) {
        if index <= w["rows"].Length
            selected.Push(index)
    }
    return selected
}

VocabListKeyDown(wParam, lParam, msg, hwnd) {
    global _vocabWindow
    if IsObject(_vocabWindow) && hwnd = _vocabWindow["cellEditor"].Hwnd
        && IsObject(_vocabWindow["cellEdit"]) && (wParam = 0xD || wParam = 0x1B) {
        VocabEndCellEdit(_vocabWindow, wParam = 0xD, true)
        return 0
    }
    ; Scope Ctrl+A to the result list, not the editor, translation, or other apps.
    if wParam != 0x41 || !IsObject(_vocabWindow) || hwnd != _vocabWindow["list"].Hwnd
        return
    if !GetKeyState("Ctrl") || GetKeyState("Alt") || GetKeyState("Shift") || GetKeyState("LWin") || GetKeyState("RWin")
        return
    VocabSelectAll()
    return 0
}

VocabSelectAll() {
    global _vocabWindow, _vocabBusy
    if _vocabBusy
        return
    w := _vocabWindow
    w["list"].Modify(0, "Select")
    VocabShowDetails()
}

VocabEffectiveEntry(w, index) {
    original := w["rows"][index]
    variant := w["exampleVariants"].Get(original, "")
    entry := IsObject(variant) && variant["useNew"] ? variant["generated"] : original
    return VocabEntryWithEdits(w, original, entry)
}

; Session-only edits are independent of cached AI rows and generated examples.
; Keep source ranges and the lexical expression used for new-example generation.
VocabEntryWithEdits(w, original, entry, edits := unset) {
    if !IsSet(edits)
        edits := w["rowEdits"].Get(original, "")
    if !IsObject(edits) || !edits.Count
        return entry
    edited := entry.Clone()
    for key, value in edits
        edited[key] := value
    return edited
}

VocabCellDoubleClick(w, control, lParam) {
    ; NMITEMACTIVATE starts with NMHDR (pointer-size dependent).
    headerSize := A_PtrSize = 8 ? 24 : 12
    row := NumGet(lParam, headerSize, "int") + 1
    column := NumGet(lParam, headerSize + 4, "int") + 1
    VocabStartCellEdit(w, row, column)
}

VocabStartCellEdit(w, row, column) {
    global _vocabBusy, _vocabModal
    if row < 1 || row > w["rows"].Length || column < 1 || column > 2
        || _vocabBusy || w.Get("pending", false) || IsRequestOrCaptureBusy()
        || IsObject(_vocabModal) || !VocabRowsCurrent(w)
        return false
    VocabEndCellEdit(w, true)
    status := w["rowStatuses"][row]
    if status = "uncertain" || status = "sending" {
        w["status"].Text := "Check Anki for this uncertain export before editing."
        return false
    }
    listHwnd := w["list"].Hwnd
    ; LVM_GETSUBITEMRECT: native client-pixel coordinates, including DPI/scroll.
    rect := Buffer(16, 0)
    NumPut("int", 2, rect, 0), NumPut("int", column - 1, rect, 4)
    if !SendMessage(0x1038, row - 1, rect.Ptr, listHwnd)
        return false
    left := NumGet(rect, 0, "int"), top := NumGet(rect, 4, "int")
    right := NumGet(rect, 8, "int"), bottom := NumGet(rect, 12, "int")
    if column = 1
        right := Min(right, SendMessage(0x101D, 0, 0, listHwnd))
    client := Buffer(16, 0)
    DllCall("GetClientRect", "ptr", listHwnd, "ptr", client.Ptr)
    left := Max(0, left), right := Min(right, NumGet(client, 8, "int"))
    if right <= left || top < 0 || bottom > NumGet(client, 12, "int")
        return false
    point := Buffer(8, 0)
    NumPut("int", left, "int", top, point)
    DllCall("MapWindowPoints", "ptr", listHwnd, "ptr", w["gui"].Hwnd, "ptr", point.Ptr, "uint", 1)
    original := w["rows"][row]
    key := column = 1 ? "expression" : "meaning"
    editor := w["cellEditor"]
    editor.Value := VocabEffectiveEntry(w, row)[key]
    SendMessage(0xC5, column = 1 ? 300 : 4000, 0, editor.Hwnd) ; EM_LIMITTEXT
    w["cellEdit"] := Map("row", row, "original", original, "key", key)
    DllCall("SetWindowPos", "ptr", editor.Hwnd, "ptr", 0, "int", NumGet(point, 0, "int"),
        "int", NumGet(point, 4, "int"), "int", right-left, "int", Max(bottom-top, 22), "uint", 0x10)
    editor.Visible := true
    editor.Focus()
    SendMessage(0xB1, 0, -1, editor.Hwnd)
    return true
}

VocabListScroll(wParam, lParam, msg, hwnd) {
    global _vocabWindow
    if IsObject(_vocabWindow) && hwnd = _vocabWindow["list"].Hwnd
        VocabEndCellEdit(_vocabWindow, true)
}

VocabEndCellEdit(w, commit, focusList := false) {
    editing := w["cellEdit"]
    if !IsObject(editing)
        return false
    ; Clear before hiding the editor: LoseFocus can reenter this callback.
    w["cellEdit"] := ""
    value := w["cellEditor"].Value
    w["cellEditor"].Visible := false
    row := editing["row"]
    if commit && row <= w["rows"].Length && w["rows"][row] == editing["original"] && VocabRowsCurrent(w)
        VocabApplyCellEdit(w, row, editing["key"], value)
    if focusList
        w["list"].Focus()
    return true
}

VocabApplyCellEdit(w, row, key, value, saver := VocabSaveState) {
    global _vocabBusy, _vocabModal
    if row < 1 || row > w["rows"].Length || (key != "expression" && key != "meaning")
        || _vocabBusy || w.Get("pending", false) || IsRequestOrCaptureBusy()
        || IsObject(_vocabModal) || !VocabRowsCurrent(w)
        return false
    value := Trim(value)
    current := VocabEffectiveEntry(w, row)
    if StrCompare(value, current[key], true) = 0
        return true
    if value = "" || StrLen(value) > (key = "expression" ? 300 : 4000)
        || InStr(value, Chr(10)) || InStr(value, Chr(13)) {
        w["status"].Text := "Enter a nonempty " (key = "expression" ? "word or phrase" : "meaning") ". Previous value kept."
        return false
    }
    if key = "expression" {
        for index, _ in w["rows"]
            if index != row && StrCompare(value, VocabEffectiveEntry(w, index)["expression"], false) = 0 {
                w["status"].Text := "That expression is already in the results. Previous value kept."
                return false
            }
    }
    original := w["rows"][row]
    previous := w["rowEdits"].Get(original, Map())
    edits := previous.Clone()
    if StrCompare(value, original[key], true) = 0 {
        if edits.Has(key)
            edits.Delete(key)
    } else
        edits[key] := value
    next := current.Clone()
    next[key] := value
    try {
        VocabValidateEntry(next)
        ; If this exact draft was already pending, replace that unsent queue
        ; snapshot atomically. Never mutate confirmed or uncertain receipts.
        VocabRetargetPending(VocabEnsureState(), current, next, saver, w.Get("resultLanguage",""))
    } catch as e {
        w["status"].Text := "Edit not saved: " e.Message
        return false
    }
    if edits.Count
        w["rowEdits"][original] := edits
    else if w["rowEdits"].Has(original)
        w["rowEdits"].Delete(original)
    w["list"].Modify(row, key = "expression" ? "Col1" : "Col2", value)
    VocabRefreshRowStatuses(w)
    VocabShowDetails()
    w["status"].Text := "Draft edited. Existing Anki notes unchanged."
    return true
}

VocabRetargetPending(state, current, next, saver, language := "") {
    dest := ""
    try dest := VocabDestination(state,language)
    if !IsObject(dest)
        return
    old := VocabFindQueueRow(state, current, dest)
    if !IsObject(old) || old["status"] = "added"
        return
    if old["status"] != "pending"
        throw Error("Check Anki for this uncertain export before editing.")
    VocabValidateLanguageConflict(state,next,dest)
    replacement := VocabFindQueueRow(state, next, dest)
    queue := state["queue"]
    updated := queue.Clone()
    for index, row in queue
        if row == old {
            if IsObject(replacement)
                updated.RemoveAt(index)
            else
                updated[index] := Map("entry", next, "destination", old["destination"], "status", "pending")
            break
        }
    state["queue"] := updated
    try saver.Call(state)
    catch as e {
        state["queue"] := queue
        throw e
    }
}

VocabToggleExample(*) {
    global _vocabWindow
    w := _vocabWindow
    VocabEndCellEdit(w, true)
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    selected := VocabSelectedIndices(w)
    if selected.Length != 1 || !VocabRowsCurrent(w)
        return
    original := w["rows"][selected[1]]
    variant := w["exampleVariants"].Get(original, "")
    if IsObject(variant) {
        variant["useNew"] := !variant["useNew"]
        VocabRefreshRowStatuses(w)
        VocabShowDetails()
    }
}

VocabShowDetails() {
    global _vocabWindow, _vocabBusy
    w := _vocabWindow
    indices := VocabSelectedIndices(w)
    busy := _vocabBusy || w.Get("pending", false)
    w["selectAll"].Enabled := w["rows"].Length > 0 && !_vocabBusy
    addable := 0, alreadyAdded := 0
    for _, index in indices {
        if VocabRowCanAdd(w, index)
            addable++
        else if w["rowStatuses"][index] = "added"
            alreadyAdded++
    }
    w["add"].Enabled := addable > 0 && !busy
    w["add"].Text := addable ? "+ Add " addable " to Anki"
        : (indices.Length ? (alreadyAdded = indices.Length ? "Added to Anki" : "Check Anki") : "+ Add selected")
    w["newExample"].Enabled := indices.Length = 1 && !busy && VocabRowsCurrent(w)
    w["toggleExample"].Enabled := false
    w["toggleExample"].Text := "Use original"
    if !indices.Length {
        w["exampleLabel"].Text := "Example in context"
        VocabSetPreview(w, Map("example", "", "translation", "", "ranges", []))
        return
    }
    entryIndex := indices[1]
    focused := w["list"].GetNext(0, "F")
    for _, candidate in indices {
        if candidate = focused
            entryIndex := candidate
    }
    original := w["rows"][entryIndex]
    variant := w["exampleVariants"].Get(original, "")
    entry := VocabEffectiveEntry(w, entryIndex)
    generated := IsObject(variant) && variant["useNew"]
    corrected := !w["ask"] && StrCompare(w["resultSource"], w["resultEffective"], true) != 0
    w["exampleLabel"].Text := (generated ? "New example (generated)" : (corrected ? "Corrected source example" : "Original example"))
        . (indices.Length > 1 ? " (" indices.Length " selected)" : "")
    if IsObject(variant) && indices.Length = 1 {
        w["toggleExample"].Enabled := !busy
        w["toggleExample"].Text := generated ? "Use original" : "Use new"
    }
    VocabSetPreview(w, entry)
}

VocabSetPreview(w, entry) {
    ; ListView selection, click and request state events can all request the
    ; same preview. Compare actual displayed text and span geometry, not row
    ; identity, so a changed alternative or highlight always redraws.
    text := entry["example"], translated := entry["translation"]
    ranges := VocabValidatedRanges(entry)
    rangeKey := ""
    for _, span in ranges
        rangeKey .= span["start"] ":" span["length"] ";"
    if !w.Has("previewText") || StrCompare(w["previewText"], text, true) != 0
        || w.Get("previewRanges", "") != rangeKey {
        control := w["example"]
        if !w["rich"] {
            control.Value := text
        } else {
            DllCall("SetWindowTextW", "ptr", control.Hwnd, "str", text)
            ; Reset the whole control, then bold verified source ranges using UTF-16 offsets.
            cf := Buffer(92, 0)
            NumPut("UInt", 92, cf, 0), NumPut("UInt", 1, cf, 4)
            SendMessage(0xB1, 0, -1, control.Hwnd)
            SendMessage(0x444, 1, cf.Ptr, control.Hwnd)
            NumPut("UInt", 1, cf, 8)
            for _, span in ranges {
                start := span["start"] - 1
                SendMessage(0xB1, start, start + span["length"], control.Hwnd)
                SendMessage(0x444, 1, cf.Ptr, control.Hwnd)
            }
            SendMessage(0xB1, 0, 0, control.Hwnd)
            control._aiThemeSpans := ranges
            UIThemeRichColors(control, ranges)
        }
        w["previewText"] := text
        w["previewRanges"] := rangeKey
    }
    if !w.Has("previewTranslation") || StrCompare(w["previewTranslation"], translated, true) != 0 {
        w["translation"].Value := translated
        w["previewTranslation"] := translated
    }
}

VocabGenerate(manual, forceRefresh := false) {
    global _vocabWindow, _vocabCache, _running, _vocabBusy
    if _running || _vocabBusy || IsObject(_vocabModal) {
        ShowBusyTooltip()
        return
    }
    w := _vocabWindow, state := VocabEnsureState()
    VocabCancelPendingAuto(w)
    VocabEndCellEdit(w, true)
    source := Trim(w["source"].Value)
    ask := w["ask"]
    if manual && ask
        return
    if source = "" || StrLen(source) > (ask ? 1800 : 4000) {
        w["status"].Text := ask ? "Enter a question or situation (up to 1,800 characters)." : "Enter the original text (up to 4,000 characters)."
        return
    }
    ; After OCR needs a text-only retry, Generate retains the explicit word
    ; across empty/error results. Clearing or replacing the field is explicit.
    if !ask && w.Get("imageRetry","")!="" {
        w["imageRetry"] := Trim(w["request"].Value)
        if w["imageRetry"]!=""
            manual := true
    }
    requested := manual ? Trim(w["request"].Value) : ""
    if manual && (requested = "" || StrLen(requested) > 300) {
        w["status"].Text := "Type a word or phrase to enrich in this text."
        return
    }
    route := w.Get("generationRoute","")
    if !IsObject(route) || StrCompare(route.Get("source",""),source,true)!=0 || route.Get("ask",!ask)!=ask || route.Get("state","")!=state {
        route := VocabStudyRoute(state,source,ask)
        route["source"] := source, route["ask"] := ask, route["state"] := state
        w["generationRoute"] := route
    }
    if route["target"]="" {
        detected := route.Get("detected","")
        w["status"].Text := detected!="" ? "Detected " detected " is not enabled. Enable it or choose a fixed language in Settings."
            : "Language uncertain or unsupported. Choose a fixed learning language in Settings."
        return
    }
    w["generationRoute"] := route
    mode := GetSetting("vocabulary_capture", "mode", GetSetting("settings", "default_mode"))
    job := Map("original", source, "requested", requested, "selected", w["selected"], "manual", manual, "force", forceRefresh,
        "ask", ask, "mode", mode, "target", route["target"], "translation", route["translation"], "focus",route["focus"], "config", GetConfigGeneration(), "revision", w["captureRevision"])
    if !ask && VocabAutoCorrectEnabled(state) {
        key := VocabJson([source, job["target"], job["translation"], mode, job["config"]])
        job["correctionKey"] := key
        prepared := w["preparedSource"]
        if !IsObject(prepared) || StrCompare(prepared["key"], key, true) != 0 {
            VocabStartCorrectionRequest(w, job)
            return
        }
        if prepared["review"] {
            VocabQueueCorrectionContinuation(w, job)
            VocabCheckGeneration()
            return
        }
        if prepared.Has("failure")
            prepared["manual"] := job["manual"]
        VocabMinePrepared(w, job, prepared["corrected"])
        return
    }
    VocabMinePrepared(w, job, source)
}

VocabJobCurrent(w, job) {
    return w["captureRevision"] = job["revision"] && w["ask"] = job["ask"]
        && StrCompare(Trim(w["source"].Value), job["original"], true) = 0
        && GetConfigGeneration() = job["config"]
}

VocabStartCorrectionRequest(w, job) {
    VocabStartRequest(w, job["mode"], VocabCorrectionPrompt(job["original"], job["target"]), job["original"], "Checking sentence for typos...",
        VocabCorrectionResult.Bind(w, job), , VocabCorrectionFailure.Bind(w,job))
}

VocabCorrectionResult(w, job, text, truncated) {
    w["pending"] := false
    w["cancel"].Enabled := false
    try {
        if !VocabJobCurrent(w, job) || !DllCall("IsWindowVisible", "ptr", w["gui"].Hwnd, "int") {
            w["status"].Text := "Input or settings changed. Generate again."
            return
        }
        if truncated
            throw Error("Provider output was truncated. Increase the mining token limit.")
        prepared := VocabParseCorrection(text, job["original"], job["target"])
        prepared["key"] := job["correctionKey"]
        ; Preserve a successful proofreading result independently of mining.
        ; Even a provider error during the second phase cannot discard it.
        w["preparedSource"] := prepared
        VocabQueueCorrectionContinuation(w, job)
    } catch as e
        VocabCorrectionFailure(w,job,e.Message)
    finally VocabShowDetails()
}

; Failed proofreading must not dead-end the captured sentence or send the
; rejected candidate. Keep a failure decision scoped to the same capture,
; source and AI config, just as successful correction decisions are scoped.
VocabCorrectionFailure(w,job,reason) {
    if IsObject(w.Get("correctionNext",""))
        return ; A structured callback already claimed this continuation.
    w["pending"] := false
    w["cancel"].Enabled := false
    if !VocabJobCurrent(w,job) || !DllCall("IsWindowVisible","ptr",w["gui"].Hwnd,"int") {
        w["status"].Text := "Input or settings changed. Generate again."
        return
    }
    reason := Trim(String(reason))
    if reason = ""
        reason := "The provider did not return usable proofreading."
    ; Bound a malformed provider diagnostic but keep normal messages intact.
    if StrLen(reason)>2000
        reason := SubStr(reason,1,2000) "..."
    w["preparedSource"] := Map("key",job["correctionKey"],"corrected",job["original"],"review",true,"failure",reason,"manual",job["manual"])
    VocabQueueCorrectionContinuation(w,job)
    VocabShowDetails()
}

VocabQueueCorrectionContinuation(w, job) {
    global _vocabBusy
    ; The API calls its result handler before FinalizeRequest. Claim the gap
    ; between stages so no hotkey or Chrome capture can replace this job.
    w["correctionNext"] := job
    _vocabBusy := true
    w["pending"] := true
    w["cancel"].Enabled := true
    w["status"].Text := w["preparedSource"].Has("failure") ? "Proofreading failed. Preparing safe recovery..." : "Sentence checked. Preparing vocabulary..."
    SetTimer(VocabCheckGeneration, 150)
}

VocabCancelCorrectionContinuation(w) {
    global _vocabBusy
    if !IsObject(w.Get("correctionNext", ""))
        return false
    w["correctionNext"] := ""
    _vocabBusy := false
    w["pending"] := false
    w["cancel"].Enabled := false
    return true
}

VocabContinueCorrection(w, job) {
    global _vocabBusy
    prepared := w["preparedSource"]
    if !VocabJobCurrent(w, job) || !DllCall("IsWindowVisible", "ptr", w["gui"].Hwnd, "int")
        || !VocabAutoCorrectEnabled(VocabEnsureState()) || !IsObject(prepared)
        || StrCompare(prepared["key"], job["correctionKey"], true) != 0 {
        VocabCancelCorrectionContinuation(w)
        w["status"].Text := "Input or settings changed. Generate again."
        VocabShowDetails()
        return
    }
    if prepared["review"] {
        try {
            if prepared.Has("failure")
                VocabReviewCorrectionFailure(w,job,prepared)
            else
                VocabReviewCorrection(w, job, prepared)
        }
        catch as e {
            VocabCancelCorrectionContinuation(w)
            w["status"].Text := "Unable to open review: " e.Message
            VocabShowDetails()
        }
        return
    }
    ; Keep the inter-stage admission guard until mining has claimed the request
    ; (or a cached result has been applied).
    w["correctionNext"] := ""
    try VocabMinePrepared(w, job, prepared["corrected"])
    finally {
        _vocabBusy := false
        VocabShowDetails()
    }
}

VocabReviewCorrection(w, job, prepared) {
    global _vocabModal
    g := Gui("+Owner" w["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture - Review sentence correction")
    g.SetFont("s10", "Segoe UI")
    g.AddText("w490", "Review the proposed correction. It may change meaning, facts, or sentence boundaries.")
    g.AddText("xm", "Original text")
    g.AddEdit("xm w490 h105 ReadOnly Wrap VScroll", job["original"])
    g.AddText("xm", "Proposed correction")
    g.AddEdit("xm w490 h105 ReadOnly Wrap VScroll", prepared["corrected"])
    accept := g.AddButton("xm w153", "Use corrected text")
    original := g.AddButton("x+8 w153", "Use original text")
    cancel := g.AddButton("x+8 w100 Default", "Cancel")
    accept.OnEvent("Click", (*) => VocabCorrectionReviewChoice(w, g, job, "corrected"))
    original.OnEvent("Click", (*) => VocabCorrectionReviewChoice(w, g, job, "original"))
    cancel.OnEvent("Click", (*) => VocabCorrectionReviewChoice(w, g, job, "cancel"))
    g.OnEvent("Close", (*) => VocabCorrectionReviewChoice(w, g, job, "cancel"))
    g.OnEvent("Escape", (*) => VocabCorrectionReviewChoice(w, g, job, "cancel"))
    _vocabModal := g
    w["gui"].Opt("+Disabled")
    w["status"].Text := "Review the proposed correction before enrichment."
    try {
        UIThemeApply(g)
        g.Show()
    } catch as e {
        VocabCloseModal(g)
        throw e
    }
}

VocabReviewCorrectionFailure(w,job,prepared) {
    global _vocabModal
    g := Gui("+Owner" w["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture - Proofreading unavailable")
    g.SetFont("s10","Segoe UI")
    g.AddText("w540", "The proposed correction was not accepted. Your original text is unchanged. Choose how to continue.")
    g.AddText("xm", "Why proofreading failed")
    g.AddEdit("xm w540 h85 ReadOnly Wrap VScroll", prepared["failure"])
    g.AddText("xm", "Original text")
    g.AddEdit("xm w540 h110 ReadOnly Wrap VScroll",job["original"])
    original := g.AddButton("xm w140", "Use original text")
    edit := g.AddButton("x+8 w120", "Edit original")
    retry := g.AddButton("x+8 w146", "Retry proofreading")
    cancel := g.AddButton("x+8 w100 Default", "Cancel")
    original.OnEvent("Click", (*) => VocabCorrectionReviewChoice(w,g,job,"original"))
    edit.OnEvent("Click", (*) => VocabCorrectionReviewChoice(w,g,job,"edit"))
    retry.OnEvent("Click", (*) => VocabCorrectionReviewChoice(w,g,job,"retry"))
    cancel.OnEvent("Click", (*) => VocabCorrectionReviewChoice(w,g,job,"cancel"))
    g.OnEvent("Close", (*) => VocabCorrectionReviewChoice(w,g,job,"cancel"))
    g.OnEvent("Escape", (*) => VocabCorrectionReviewChoice(w,g,job,"cancel"))
    _vocabModal := g
    w["gui"].Opt("+Disabled")
    w["status"].Text := "Proofreading failed. Use original, edit, or retry."
    try {
        UIThemeApply(g, [original])
        g.Show()
        cancel.Focus()
    } catch as e {
        VocabCloseModal(g)
        throw e
    }
}

VocabCorrectionReviewChoice(w, g, job, choice) {
    global _vocabBusy
    VocabCloseModal(g)
    if choice = "cancel" || choice = "edit" || !VocabJobCurrent(w, job) {
        VocabCancelCorrectionContinuation(w)
        w["status"].Text := choice="edit" ? "Edit the original text, then Generate or Add expression." : "Correction review cancelled. Previous results kept."
        if choice="edit"
            w["source"].Focus()
        VocabShowDetails()
        return
    }
    prepared := w["preparedSource"]
    if !IsObject(prepared) || StrCompare(prepared["key"],job["correctionKey"],true)!=0 {
        VocabCancelCorrectionContinuation(w)
        return
    }
    if choice="retry" && prepared.Has("failure") {
        ; Hold the existing inter-stage guard until a new explicit proofreading
        ; request has claimed it (including a synchronous preparation failure).
        w["preparedSource"] := "", w["correctionNext"] := ""
        try VocabStartCorrectionRequest(w,job)
        finally {
            if !IsObject(w.Get("correctionNext",""))
                _vocabBusy := false
        }
        return
    }
    if prepared.Has("failure") && choice!="original" {
        VocabCancelCorrectionContinuation(w)
        w["status"].Text := "Rejected correction cannot be used. Generate to review original or retry."
        return
    }
    if choice = "original"
        prepared["corrected"] := job["original"]
    if prepared.Has("failure")
        prepared["manual"] := job["manual"]
    prepared["review"] := false
    VocabContinueCorrection(w, job)
}

VocabCurrentProofreadingFailure(w) {
    prepared := w["preparedSource"]
    if w["ask"] || !IsObject(prepared) || !prepared.Has("failure")
        return ""
    state := VocabEnsureState()
    if !VocabAutoCorrectEnabled(state)
        return ""
    mode := GetSetting("vocabulary_capture","mode",GetSetting("settings","default_mode"))
    route := w.Get("generationRoute","")
    if !IsObject(route)
        return ""
    key := VocabJson([Trim(w["source"].Value),route["target"],route["translation"],mode,GetConfigGeneration()])
    return StrCompare(prepared["key"],key,true)=0 ? prepared : ""
}

VocabStatusDetails(w) {
    global _vocabModal
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    VocabCancelPendingAuto(w)
    VocabEndCellEdit(w,true)
    prepared := VocabCurrentProofreadingFailure(w)
    message := w["status"].Text
    if IsObject(prepared) {
        message .= "`n`nProofreading failed: " prepared["failure"]
        if !prepared["review"]
            message .= "`nThe original text was selected for this capture. Generate and Add expression reuse that decision without paying for proofreading again."
    }
    g := Gui("+Owner" w["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture - Status details")
    g.SetFont("s10","Segoe UI")
    g.AddEdit("w520 h160 ReadOnly Wrap VScroll",message)
    if IsObject(prepared) {
        retry := g.AddButton("xm w155", "Retry proofreading")
        retry.OnEvent("Click", (*) => VocabRetryProofreadingFromDetails(w,g,prepared))
        close := g.AddButton("x+8 w100 Default", "Close")
    } else
        close := g.AddButton("xm w100 Default", "Close")
    close.OnEvent("Click", (*) => VocabCloseModal(g))
    g.OnEvent("Close", (*) => VocabCloseModal(g))
    g.OnEvent("Escape", (*) => VocabCloseModal(g))
    _vocabModal := g
    w["gui"].Opt("+Disabled")
    try {
        UIThemeApply(g)
        g.Show()
        close.Focus()
    } catch as e {
        VocabCloseModal(g)
        throw e
    }
}

VocabRetryProofreadingFromDetails(w,g,prepared) {
    global _vocabCaptureDispatch
    priorCritical := A_IsCritical
    Critical("On")
    _vocabCaptureDispatch := true
    try {
        VocabCloseModal(g)
        if VocabCurrentProofreadingFailure(w)!=prepared || IsRequestOrCaptureBusy() {
            w["status"].Text := "Input or settings changed. Generate again."
            return
        }
        w["preparedSource"] := ""
        VocabGenerate(prepared.Get("manual",false),true)
    } finally {
        _vocabCaptureDispatch := false
        Critical(priorCritical)
    }
}

VocabViewCorrected(*) {
    global _vocabWindow, _vocabModal
    w := _vocabWindow
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal) || !VocabRowsCurrent(w)
        || StrCompare(w["resultEffective"], w["resultSource"], true) = 0
        return
    g := Gui("+Owner" w["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture - Corrected study text")
    g.SetFont("s10", "Segoe UI")
    g.AddText("w490", "These are the corrected words used for mining. The original capture has not changed.")
    g.AddEdit("xm w490 h200 ReadOnly Wrap VScroll", w["resultEffective"])
    close := g.AddButton("xm w100 Default", "Close")
    close.OnEvent("Click", (*) => VocabCloseModal(g))
    g.OnEvent("Close", (*) => VocabCloseModal(g))
    g.OnEvent("Escape", (*) => VocabCloseModal(g))
    _vocabModal := g
    w["gui"].Opt("+Disabled")
    UIThemeApply(g)
    g.Show()
}

VocabMinePrepared(w, job, effective) {
    global _vocabCache
    source := job["original"], ask := job["ask"], manual := job["manual"], requested := job["requested"]
    ; Do not send an anchor that is no longer present in the corrected source.
    selected := !ask && job["selected"] != "" && InStr(effective, job["selected"], true) ? job["selected"] : ""
    key := VocabCacheKey(effective, selected, requested, job["target"], job["translation"], job["mode"], job["config"], ask, job.Get("focus",""))
    rejected := 0
    cached := job["force"] ? "" : VocabCacheGet(_vocabCache, key, &rejected)
    if IsObject(cached) {
        w["pending"] := false
        w["cancel"].Enabled := false
        VocabAcceptRows(w, cached, manual, source, true, ask, rejected, effective,job["target"])
        return
    }
    prompt := ask ? VocabAskPrompt(effective, job["target"], job["translation"], job.Get("focus","")) : VocabPrompt(effective, job["target"], job["translation"], requested, selected, job.Get("focus",""))
    status := ask ? (job["force"] ? "Regenerating expressions..." : "Generating expressions...")
        : (job["force"] ? "Regenerating vocabulary..." : "Generating vocabulary...")
    if IsObject(VocabCurrentProofreadingFailure(w))
        status := "Proofreading skipped. Mining original text..."
    VocabStartRequest(w, job["mode"], prompt, source, status, VocabResult.Bind(w, source, requested, key, manual, ask, effective, job["revision"],job["target"]), , VocabMiningFailure.Bind(w,job))
}

VocabMiningFailure(w,job,reason) {
    ; Reuse the independently approved/rejected proofreading decision on
    ; later mining attempts. Show the real provider error in Status details.
    w["pending"] := false
    w["cancel"].Enabled := false
    if VocabJobCurrent(w,job)
        w["status"].Text := "Unable to generate: " reason
    else
        w["status"].Text := "Input or settings changed. Generate again."
    VocabShowDetails()
}

VocabGenerateExample(*) {
    global _vocabWindow, _vocabModal
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    w := _vocabWindow
    VocabEndCellEdit(w, true)
    selected := VocabSelectedIndices(w)
    if selected.Length != 1 || !VocabRowsCurrent(w)
        return
    original := w["rows"][selected[1]]
    variant := w["exampleVariants"].Get(original, "")
    previous := IsObject(variant) ? variant["generated"]["example"] : ""
    source := Trim(w["source"].Value)
    state := VocabEnsureState()
    mode := GetSetting("vocabulary_capture", "mode", GetSetting("settings", "default_mode"))
    lexical := original.Clone()
    lexical["meaning"] := VocabEffectiveEntry(w, selected[1])["meaning"]
    study := VocabStudy(state), language := w.Get("resultLanguage",VocabStudyFixed(study))
    if language="" || !study["pairs"].Has(language)
        return
    prompt := VocabNewExamplePrompt(lexical, w["resultEffective"], language, study["pairs"][language], previous,VocabFocusInstructions(study))
    VocabStartRequest(w, mode, prompt, source, "Generating new example...", VocabNewExampleResult.Bind(w, original, source, w["ask"], previous, lexical))
}

VocabNewExampleResult(w, original, source, ask, previous, lexical, text, truncated) {
    w["pending"] := false
    w["cancel"].Enabled := false
    try {
        ; The response belongs to the exact original row object, even if the
        ; learner changed selection. An edited/replaced source has no such row.
        found := false
        for _, row in w["rows"]
            if row == original {
                found := true
                break
            }
        if !found || w["ask"] != ask || StrCompare(Trim(w["source"].Value), source, true) != 0
            return
        if truncated
            throw Error("Provider output was truncated. Increase the mining token limit.")
        generated := VocabParseNewExample(text, lexical, previous)
        generated["meaning"] := original["meaning"]
        w["exampleVariants"][original] := Map("generated", generated, "useNew", true)
        w["status"].Text := "New example ready for " original["expression"] "."
    } catch as e {
        w["status"].Text := "No usable example: " e.Message
    } finally {
        VocabRefreshRowStatuses(w)
        VocabShowDetails()
    }
}

VocabStartRequest(w, mode, prompt, source, status, callback, imagePayload := unset, failureHandler := unset) {
    global _running, _activeRequestContext, _requestMetrics, _activeWin
    _running := true
    _activeWin := w["gui"].Hwnd
    _requestMetrics := ""
    w["status"].Text := status
    w["pending"] := true
    w["cancel"].Enabled := true
    try {
        VocabShowDetails()
        CallAPI(mode, "vocabulary_capture", prompt, "", "", source, source, Map("hwnd", _activeWin),
            callback, VocabRequestCancelled.Bind(w), imagePayload?, failureHandler?)
    } catch as e {
        if IsSet(failureHandler)
            failureHandler.Call("Unable to start AI request: " e.Message)
        else {
            w["status"].Text := "Unable to generate: " e.Message
            w["pending"] := false
        }
    } finally {
        if !IsObject(_activeRequestContext) {
            FinalizeRequest("aborted")
            if IsObject(w.Get("correctionNext","")) {
                ; A structured preparation failure claimed recovery before a
                ; transport context existed. Do not overwrite or cancel it.
                SetTimer(VocabCheckGeneration,150)
            } else {
                w["cancel"].Enabled := false
                if w.Get("pending", false) {
                    w["pending"] := false
                    w["status"].Text := "Generation could not start. Check AI settings."
                }
            }
            VocabShowDetails()
        } else if w.Get("pending", false) {
            SetTimer(VocabCheckGeneration, 150)
        }
    }
}

VocabCheckGeneration() {
    global _running, _vocabWindow
    if _running
        return
    SetTimer(VocabCheckGeneration, 0)
    if IsObject(_vocabWindow) && IsObject(_vocabWindow.Get("correctionNext", "")) {
        VocabContinueCorrection(_vocabWindow, _vocabWindow["correctionNext"])
        return
    }
    if IsObject(_vocabWindow) && _vocabWindow.Get("pending", false) {
        _vocabWindow["pending"] := false
        _vocabWindow["cancel"].Enabled := false
        _vocabWindow["status"].Text := "Generation ended without results. Try again."
        VocabShowDetails()
    }
}

VocabResult(w, source, requested, key, manual, ask, effective, revision, language, text, truncated) {
    global _vocabCache
    w["pending"] := false
    w["cancel"].Enabled := false
    try {
        if truncated
            throw Error("Provider output was truncated. Increase the mining token limit.")
        entries := VocabParseReply(text, effective, ask, &rejected)
        if manual
            entries := VocabClosestEntries(entries, requested)
        VocabCachePut(_vocabCache, key, entries, rejected)
        if w["captureRevision"] = revision
            VocabAcceptRows(w, entries, manual, source, false, ask, rejected, effective,language)
    } catch as e {
        w["status"].Text := "No usable response: " e.Message
    } finally VocabShowDetails()
}

VocabAcceptRows(w, entries, manual, source, cached := false, ask := false, rejected := 0, effective := unset, language := "") {
    if !IsSet(effective)
        effective := source
    if w["ask"] != ask || StrCompare(Trim(w["source"].Value), source, true) != 0 {
        w["status"].Text := "Input changed; result cached. Generate for the current text."
        return
    }
    if language=""
        language := VocabStudyRoute(VocabEnsureState(),source,ask)["target"]
    if language="" {
        w["status"].Text := "Choose a learning language in Settings."
        return
    }
    if manual && entries.Length
        w["imageRetry"] := ""
    if manual {
        ; Merge into the existing results for the same source; replace matching row.
        merged := []
        for _, entry in entries
            merged.Push(entry)
        for _, old in (VocabRowsCurrent(w) && w.Get("resultLanguage",language)=language && StrCompare(w["resultEffective"], effective, true) = 0 ? w["rows"] : []) {
            exists := false
            oldExpression := VocabEntryWithEdits(w, old, old)["expression"]
            for _, entry in entries {
                if StrCompare(oldExpression, entry["expression"], false) = 0
                    exists := true
            }
            if !exists
                merged.Push(old)
        }
        w["rows"] := merged
        retainedVariants := Map()
        for _, entry in merged
            if w["exampleVariants"].Has(entry)
                retainedVariants[entry] := w["exampleVariants"][entry]
        w["exampleVariants"] := retainedVariants
    } else {
        w["rows"] := entries.Clone()
        w["exampleVariants"] := Map()
    }
    retainedEdits := Map()
    for _, entry in w["rows"]
        if w["rowEdits"].Has(entry)
            retainedEdits[entry] := w["rowEdits"][entry]
    w["rowEdits"] := retainedEdits
    w["resultSource"] := source
    w["resultEffective"] := effective
    w["resultLanguage"] := language
    corrected := !ask && StrCompare(source, effective, true) != 0
    w["correctedButton"].Visible := corrected
    detail := rejected ? rejected " invalid entr" (rejected = 1 ? "y" : "ies") " skipped; regenerate for more." : "Double-click a word or meaning to edit."
    w["status"].Text := entries.Length " result(s)" (cached ? " · reused from cache" : "") " · " detail
    if corrected
        w["status"].Text := "Corrected source - " w["status"].Text
    else if IsObject(VocabCurrentProofreadingFailure(w))
        w["status"].Text := entries.Length " result(s) · original (proofreading skipped)" (cached ? " · cached" : "") (rejected ? " · " rejected " skipped" : "")
    VocabRenderRows()
}

VocabEscape(g) {
    global _activeRequestContext, _vocabWindow
    if IsObject(_vocabWindow["cellEdit"]) {
        VocabEndCellEdit(_vocabWindow, false, true)
        return
    }
    if IsObject(_vocabWindow.Get("correctionNext", "")) || (CanCancelActiveRequest() && _activeRequestContext.Get("promptName", "") = "vocabulary_capture")
        VocabCancel()
    else
        VocabHideWindow(_vocabWindow)
}

VocabRequestCancelled(w) {
    w["imageRetry"] := ""
    w["pending"] := false
    w["cancel"].Enabled := false
    w["status"].Text := "Request cancelled. Previous results kept."
    VocabShowDetails()
}

VocabCancel() {
    global _activeRequestContext, _vocabWindow
    if IsObject(_vocabWindow) && VocabCancelCorrectionContinuation(_vocabWindow) {
        _vocabWindow["imageRetry"] := ""
        _vocabWindow["status"].Text := "Request cancelled. Previous results kept."
        VocabShowDetails()
        return
    }
    if IsObject(_activeRequestContext) && _activeRequestContext.Get("promptName", "") = "vocabulary_capture"
        CancelActiveRequest()
}

VocabAddSelected(*) {
    VocabAddSelectedWith(VocabAnki)
}

VocabAddSelectedWith(caller) {
    global _vocabWindow, _vocabBusy
    if _vocabBusy || IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    w := _vocabWindow
    VocabEndCellEdit(w, true)
    selected := VocabSelectedIndices(w)
    if !selected.Length
        return
    _vocabBusy := true
    VocabShowDetails()
    added := 0, skipped := 0, rejected := 0, uncertain := 0, pending := 0, conflicts := 0
    batch := [], details := "", conflictDetail := ""
    try {
        state := VocabEnsureState(), dest := VocabDestination(state,w.Get("resultLanguage",""))
        ; Snapshot exactly the highlighted entries from the reviewed source.
        if !VocabRowsCurrent(w)
            throw Error(w["ask"] ? "Question changed. Generate expressions again." : "Source changed. Generate vocabulary again.")
        originalQueue := state["queue"].Clone(), queueChanged := false
        try {
            for _, index in selected {
                entry := VocabEffectiveEntry(w, index)
                try VocabValidateLanguageConflict(state,entry,dest)
                catch VocabLanguageConflictError as e {
                    conflicts++
                    conflictDetail := e.Message
                    continue
                }
                row := VocabFindQueueRow(state, entry, dest)
                if !IsObject(row) {
                    if state["queue"].Length >= 500
                        throw Error("Export list is full. Clear completed entries.")
                    row := Map("entry", entry, "destination", dest, "status", "pending")
                    state["queue"].Push(row)
                    queueChanged := true
                } else if row["status"]="pending" {
                    replacement := VocabRetagPending(state,row,dest)
                    if replacement!=row
                        queueChanged := true
                    row := replacement
                }
                if row["status"] = "added"
                    skipped++
                else if row["status"] != "pending"
                    uncertain++
                else
                    batch.Push(row)
            }
            ; Persist every new/retagged pending row once before the first Anki mutation.
            if queueChanged
                VocabSaveState(state)
        } catch as e {
            state["queue"] := originalQueue
            throw e
        }
        for index, row in batch {
            w["status"].Text := "Adding " index "/" batch.Length " to Anki..."
            try {
                if VocabExportEntry(state, row, caller)
                    added++
            } catch VocabExportRejected as e {
                ; Explicit per-note duplicate/invalid preflight: continue with
                ; other selected rows, keeping the rejected item in the export list.
                rejected++
                details := e.Message
            } catch as e {
                ; Transport, persistence or uncertain outcome: stop this batch.
                ; Remaining selected entries are already durably queued.
                details := e.Message
                if row["status"] = "uncertain"
                    uncertain++
                else
                    pending++
                pending += batch.Length - index
                break
            }
        }
        w["status"].Text := (added ? Chr(0x2713) " " : "") added " added"
            . (skipped ? ", " skipped " already added" : "")
            . (rejected ? ", " rejected " rejected" : "")
            . (conflicts ? ", " conflicts " language conflict" (conflicts=1?"":"s") : "")
            . (uncertain ? ", " uncertain " uncertain" : "")
            . (pending ? ", " pending " pending" : "")
            . ((rejected || uncertain || pending) ? " - see Export list" : " to Anki.")
        if details != "" && (pending || uncertain)
            w["status"].Text .= ": " SubStr(details, 1, 120)
        if conflicts
            w["status"].Text .= " " SubStr(conflictDetail,1,160)
    } catch as e {
        w["status"].Text := "Not confirmed added: " e.Message
        MsgBox(e.Message, "Vocabulary Capture")
    } finally {
        _vocabBusy := false
        VocabRefreshRowStatuses(w)
        VocabShowDetails()
    }
}

VocabAddAutoGenerateOption(g, state) {
    option := g.AddCheckBox("xm w480 Checked" (VocabAutoGenerateEnabled(state) ? 1 : 0), "Auto-generate on capture (sends text to AI without review)")
    g.AddText("xm w480", "Verified selections and Subtitle Mine only. Unverified or pasted text and Ask && Mine stay manual.")
    return option
}

VocabAddAutoCorrectOption(g, state) {
    option := g.AddCheckBox("xm w480 Checked" (VocabAutoCorrectEnabled(state) ? 1 : 0), "Auto-fix sentence typos before enrichment")
    g.AddText("xm w480", "Uses the same AI provider. Original text stays unchanged; ambiguous corrections require review.")
    return option
}

VocabSettings(*) {
    global _vocabWindow, _vocabBusy, _vocabModal
    if IsRequestOrCaptureBusy() || _vocabBusy || IsObject(_vocabModal)
        return
    VocabCancelPendingAuto(_vocabWindow)
    VocabEndCellEdit(_vocabWindow, true)
    state := VocabEnsureState()
    g := Gui("+Owner" _vocabWindow["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture · Settings")
    g.SetFont("s10", "Segoe UI")
    savedTheme := UIThemeNormalize(state.Get("appearance", "system"))
    g.AddText("xm", "Appearance")
    appearance := UIThemeDropDown(g, "x+12 yp-4 w180", ["System", "Light", "Dark"])
    VocabChoose(appearance, ["System", "Light", "Dark"], savedTheme = "dark" ? "Dark" : (savedTheme = "light" ? "Light" : "System"))
    appearance.OnEvent("Change", (*) => UIThemeSetMode(appearance.Text))
    study := VocabStudyDraft(state)
    languages := g.AddButton("xm w232", "Language pairs...")
    profiles := g.AddButton("x+8 w232", "Learning profiles...")
    studySummary := g.AddText("xm w480 h40", "")
    g.AddText("xm w480", "AI provider: " GetSetting("vocabulary_capture", "mode", GetSetting("settings", "default_mode")) " (shared AI Tools settings)")
    autoGenerate := VocabAddAutoGenerateOption(g, state)
    autoCorrect := VocabAddAutoCorrectOption(g, state)
    ; Managed in the existing settings; action applies immediately and does
    ; not modify the language, provider settings, deck or export queue.
    VocabChromeSettingsControls(g)
    g.AddText("xm w180", "Anki destination language")
    mappingLanguage := UIThemeDropDown(g, "x+8 yp-4 w292", [])
    g.AddText("xm w180", "Anki deck")
    deck := UIThemeDropDown(g, "x+8 yp-4 w292", [])
    g.AddText("xm w180", "Existing Anki note type")
    model := UIThemeDropDown(g, "x+8 yp-4 w292", [])
    fields := []
    for _, label in ["Word or phrase", "Meaning", "Example sentence", "Sentence translation"] {
        g.AddText("xm w180", label)
        fields.Push(UIThemeDropDown(g, "x+8 yp-4 w292", []))
    }
    notice := g.AddText("xm w480 h40", "Connect to Anki Desktop to load decks and fields.")
    refresh := g.AddButton("xm w135", "Refresh from Anki")
    save := g.AddButton("x+8 w120 Default", "Save")
    close := g.AddButton("x+8 w100", "Cancel")
    data := Map("gui", g, "studyDraft",study,"mappingLanguage",mappingLanguage,"studySummary",studySummary,"mappingTarget",VocabStudyFixed(study),"mappingWarnings",Map(),"autoGenerate", autoGenerate, "autoCorrectSource", autoCorrect, "appearance", appearance, "deck", deck, "model", model, "fields", fields, "notice", notice, "loaded", false)
    VocabSettingsSummary(data)
    VocabChoose(mappingLanguage,VocabMapKeys(study["pairs"]),data["mappingTarget"])
    languages.OnEvent("Click", (*) => VocabLanguageSettings(data))
    profiles.OnEvent("Click", (*) => VocabFocusSettings(data))
    mappingLanguage.OnEvent("Change", (*) => VocabSwitchMappingLanguage(data))
    refresh.OnEvent("Click", (*) => VocabRefreshStudyDestinations(data))
    model.OnEvent("Change", (*) => VocabLoadModelFields(data, VocabStudyDestinationDraft(data["studyDraft"],data["mappingTarget"])))
    save.OnEvent("Click", (*) => VocabSaveSettings(data, state))
    close.OnEvent("Click", (*) => VocabCancelSettings(g, savedTheme))
    g.OnEvent("Close", (*) => VocabCancelSettings(g, savedTheme))
    g.OnEvent("Escape", (*) => VocabCancelSettings(g, savedTheme))
    _vocabModal := g
    _vocabWindow["gui"].Opt("+Disabled")
    UIThemeApply(g, [save])
    g.Show()
    VocabLoadDestinations(data, VocabStudyDestinationDraft(study,data["mappingTarget"]))
}

VocabChoose(control, values, desired) {
    control.Delete()
    if values.Length
        control.Add(values)
    for i, val in values {
        if StrCompare(val, desired, true) = 0 {
            control.Choose(i)
            return
        }
    }
    control.Choose(0)
}

VocabLoadDestinations(data, state) {
    try {
        decks := VocabAnki("deckNames"), models := VocabAnki("modelNames")
        if !(decks is Array) || !(models is Array)
            throw Error("Anki returned an invalid catalog.")
        data["decks"] := decks, data["models"] := models, data["fieldCatalog"] := Map()
        data["loaded"] := true
        VocabShowMapping(data,state)
    } catch as e {
        data["loaded"] := false
        data["notice"].Text := "Anki not available. Language settings can still be saved."
    }
}

VocabLoadModelFields(data, state) {
    try {
        model := data["model"].Text
        catalog := data.Get("fieldCatalog",Map())
        fields := model="" ? [] : catalog.Has(model) ? catalog[model] : VocabAnki("modelFieldNames", Map("modelName", model))
        if !(fields is Array)
            throw Error("Invalid model fields.")
        if model!=""
            catalog[model] := fields
        data["fieldCatalog"] := catalog
        for i, control in data["fields"] {
            desired := model = state["model"] ? state["fields"][i] : ""
            VocabChoose(control, fields, desired)
        }
        data["notice"].Text := fields.Length >= 4 ? "Choose four distinct fields. Other fields stay empty." : "Select a note type with at least four fields."
    } catch {
        for _, control in data["fields"]
            control.Delete()
        data["notice"].Text := "Unable to load model fields."
    }
}

VocabCancelSettings(g, savedTheme) {
    UIThemeSetMode(savedTheme)
    return VocabCloseModal(g)
}

VocabSaveSettings(data, state) {
    global _vocabWindow, _vocabState
    try {
        updated := state.Clone()
        if data.Has("studyDraft") {
            VocabSaveMappingDraft(data)
            study := VocabStudyValidate(data["studyDraft"])
            updated["study"] := study
            updated["legacyLanguage"] := state.Get("legacyLanguage",state["target"])
            target := VocabStudyFixed(study), translation := study["pairs"][target]
            for key, value in VocabStudyDestinationDraft(study,target)
                updated[key] := value
        } else {
            ; Compatibility with existing single-pair settings fixtures.
            target := Trim(data["target"].Value), translation := Trim(data["translation"].Value)
            if !VocabLanguageName(target) || !VocabLanguageName(translation)
                throw Error("Enter both languages (up to 80 characters).")
            if data["loaded"] && (data["deck"].Text != "" || data["model"].Text != "") {
                fields := []
                for _, control in data["fields"]
                    fields.Push(control.Text)
                dest := Map("deck", data["deck"].Text, "model", data["model"].Text, "fields", fields)
                VocabValidateMapping(dest)
                for key, value in dest
                    updated[key] := value
            }
        }
        updated["target"] := target, updated["translation"] := translation
        updated["autoGenerate"] := data["autoGenerate"].Value = 1
        updated["autoCorrectSource"] := data["autoCorrectSource"].Value = 1
        updated["appearance"] := UIThemeNormalize(data.Has("appearance") ? data["appearance"].Text : state.Get("appearance", "system"))
        VocabSaveState(updated)
        _vocabState := updated
        UIThemeSetMode(updated["appearance"])
        if StrCompare(VocabJson(VocabStudy(updated)),VocabJson(VocabStudy(state)),true)!=0
            || (!_vocabWindow["ask"] && VocabAutoCorrectEnabled(updated) != VocabAutoCorrectEnabled(state)) {
            _vocabWindow["captureRevision"]++
            _vocabWindow["preparedSource"] := ""
            _vocabWindow["resultEffective"] := ""
            _vocabWindow["resultLanguage"] := ""
            _vocabWindow["generationRoute"] := ""
            _vocabWindow["status"].Text := "Settings changed. Generate from the current text."
            _vocabWindow["correctedButton"].Visible := false
            _vocabWindow["rows"] := []
            _vocabWindow["exampleVariants"] := Map()
            _vocabWindow["rowEdits"] := Map()
            VocabRenderRows()
        }
        VocabCloseModal(data["gui"])
        if data.Has("mappingWarnings") && data["mappingWarnings"].Count
            _vocabWindow["status"].Text := "Settings saved. Incomplete or unavailable Anki mappings kept unchanged."
    } catch as e
        data["notice"].Text := e.Message
}

VocabCloseModal(g) {
    global _vocabModal, _vocabWindow
    _vocabModal := ""
    _vocabWindow["gui"].Opt("-Disabled")
    g.Destroy()
    VocabRefreshRowStatuses(_vocabWindow)
    VocabShowDetails()
    return 1
}

VocabQueue(*) {
    global _vocabWindow, _vocabBusy, _vocabModal
    if IsRequestOrCaptureBusy() || _vocabBusy || IsObject(_vocabModal)
        return
    VocabCancelPendingAuto(_vocabWindow)
    VocabEndCellEdit(_vocabWindow, true)
    state := VocabEnsureState()
    g := Gui("+Owner" _vocabWindow["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture · Export list")
    g.SetFont("s10", "Segoe UI")
    list := g.AddListView("w660 h320 -Multi", ["Word / phrase", "Deck", "Status"])
    list.ModifyCol(1, 260), list.ModifyCol(2, 230), list.ModifyCol(3, 140)
    status := g.AddText("xm w660 h40", "Removing a list entry never deletes notes from Anki.")
    retry := g.AddButton("xm w120", "Export pending")
    remove := g.AddButton("x+8 w120", "Remove entry")
    clear := g.AddButton("x+8 w120", "Clear list")
    close := g.AddButton("x+8 w90", "Close")
    refresh := (*) => VocabRenderQueue(list, state)
    refresh.Call()
    retry.OnEvent("Click", (*) => VocabRetryQueue(state, list, status))
    remove.OnEvent("Click", (*) => VocabRemoveQueue(state, list, status, false))
    clear.OnEvent("Click", (*) => VocabRemoveQueue(state, list, status, true))
    close.OnEvent("Click", (*) => VocabCloseModal(g))
    g.OnEvent("Close", (*) => VocabCloseModal(g))
    g.OnEvent("Escape", (*) => VocabCloseModal(g))
    _vocabModal := g
    _vocabWindow["gui"].Opt("+Disabled")
    UIThemeApply(g)
    g.Show()
}

VocabRenderQueue(list, state) {
    list.Opt("-Redraw")
    try {
        list.Delete()
        for _, row in state["queue"]
            list.Add("", row["entry"]["expression"], row["destination"]["deck"], row["status"])
    } finally list.Opt("+Redraw")
}

VocabRetryQueue(state, list, status) {
    global _vocabBusy
    if _vocabBusy || IsRequestOrCaptureBusy()
        return
    _vocabBusy := true
    count := 0, rejected := 0, attempted := 0
    try {
        for _, row in state["queue"] {
            if row["status"] != "pending"
                continue
            attempted++
            try {
                if VocabExportEntry(state, row)
                    count++
            } catch VocabExportRejected {
                rejected++
            }
            if attempted >= 20
                break
        }
        status.Text := count " pending entries exported, " rejected " rejected." (attempted >= 20 ? " Click again for remaining entries." : "")
    } catch as e
        status.Text := count " exported; stopped: " e.Message
    finally {
        _vocabBusy := false
        VocabRenderQueue(list, state)
    }
}

VocabRemoveQueue(state, list, status, all) {
    global _vocabBusy
    if _vocabBusy
        return
    index := list.GetNext()
    if !all && !index
        return
    if MsgBox(all ? "Clear the entire local export list? Cards already in Anki will remain." : "Remove this local entry? Cards already in Anki will remain.", "Vocabulary Capture", "YesNo Icon!") != "Yes"
        return
    old := state["queue"].Clone()
    if all
        state["queue"] := []
    else
        state["queue"].RemoveAt(index)
    try {
        VocabSaveState(state)
        VocabRenderQueue(list, state)
        status.Text := "Local list updated. Anki notes unchanged."
    } catch as e {
        state["queue"] := old
        status.Text := e.Message
    }
}
