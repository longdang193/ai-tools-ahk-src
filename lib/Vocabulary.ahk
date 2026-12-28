; Vocabulary.ahk - reusable native AHK window.
global _vocabMenuHandler := VocabFromMenu
global _vocabAskMenuHandler := VocabAskFromMenu
global _vocabWindow := ""
global _vocabCache := Map()
global _vocabState := ""
global _vocabBusy := false
global _vocabModal := ""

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
            _vocabWindow["gui"].Show()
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

VocabShow(source, ask := false, autoGenerate := true) {
    global _vocabWindow
    state := VocabEnsureState()
    if !IsObject(_vocabWindow)
        _vocabWindow := VocabBuildWindow()
    w := _vocabWindow
    if w["ask"] != ask
        w["drafts"][w["ask"] ? "ask" : "mine"] := w["source"].Value
    w["ask"] := ask
    w["heading"].Text := ask ? "Ask && Mine" : "Mine vocabulary"
    w["modeButton"].Text := ask ? "Mine sentence" : "Ask && Mine"
    w["sourceLabel"].Text := ask ? "Question or situation" : "Original sentence"
    w["request"].Visible := !ask
    w["enrich"].Visible := !ask
    w["source"].Value := source.Get("sentence", w["drafts"].Get(ask ? "ask" : "mine", ""))
    w["resultSource"] := ""
    w["selected"] := source.Get("selected", "")
    w["verified"] := source.Get("verified", false)
    w["request"].Value := ""
    w["rows"] := []
    w["exampleVariants"] := Map()
    w["language"].Text := state["target"] "  →  " state["translation"]
    w["status"].Text := ask ? "Describe a situation or ask how to say something. Generate when ready."
        : (source.Get("blocked", false) ? "Protected or oversized selection. Paste a sentence manually."
        : (w["verified"] ? "Sentence recovered. Ready to mine." : "Check or enter the full original sentence before generating."))
    VocabRenderRows()
    w["gui"].Show("w710 h625")
    if ask
        w["source"].Focus()
    if !ask && autoGenerate && w["verified"] && !ParseBooleanValue(GetSetting("settings", "confirm_before_send", true), true)
        VocabGenerate(false)
}

VocabSwitchMode(*) {
    global _vocabWindow
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    VocabShow(Map(), !_vocabWindow["ask"], false)
}

VocabBuildWindow() {
    g := Gui("+AlwaysOnTop +ToolWindow", "AI Tools · Vocabulary Capture")
    g.BackColor := "F5F6F9"
    g.SetFont("s10", "Segoe UI")
    g.SetFont("s16 Bold")
    heading := g.AddText("x18 y14 w277 h30", "Mine vocabulary")
    g.SetFont("s10 Norm")
    language := g.AddText("x18 y48 w490 h22", "")
    modeButton := g.AddButton("x340 y16 w158 h32", "Ask && Mine")
    settings := g.AddButton("x506 y16 w88 h32", "Settings")
    exports := g.AddButton("x600 y16 w92 h32", "Export list")
    sourceLabel := g.AddText("x18 y76 w650", "Original sentence")
    source := g.AddEdit("x18 y98 w674 h95 WantTab Wrap", "")
    generate := g.AddButton("x18 y202 w132 h33 Default", "Generate")
    regenerate := g.AddButton("x158 y202 w116 h33", "Regenerate")
    request := g.AddEdit("x282 y204 w254 h30", "")
    enrich := g.AddButton("x544 y202 w148 h33", "+ Add expression")
    status := g.AddText("x18 y244 w674 h23", "")
    list := g.AddListView("x18 y274 w674 h166", ["Word / phrase", "Meaning"])
    list.ModifyCol(1, 240), list.ModifyCol(2, 405)
    exampleLabel := g.AddText("x18 y449 w365", "Example in context")
    newExample := g.AddButton("x388 y442 w140 h27 Disabled", "New example")
    toggleExample := g.AddButton("x534 y442 w158 h27 Disabled", "Use original")
    module := DllCall("LoadLibrary", "str", "Msftedit.dll", "ptr")
    if module {
        example := g.AddCustom("x18 y471 w674 h65 ClassRICHEDIT50W +0x800 +0x4 +0x200000 +0x100000")
        ; ES_READONLY + ES_MULTILINE; formatting sent only to our own control.
    } else {
        example := g.AddEdit("x18 y471 w674 h65 ReadOnly", "")
    }
    translation := g.AddEdit("x18 y541 w674 h39 ReadOnly Wrap", "")
    add := g.AddButton("x18 y586 w158 h32 Disabled", "+ Add selected")
    selectAll := g.AddButton("x184 y586 w100 h32 Disabled", "Select all")
    cancel := g.AddButton("x508 y586 w88 h32 Disabled", "Cancel AI")
    close := g.AddButton("x604 y586 w88 h32", "Close")
    w := Map("gui", g, "source", source, "language", language, "request", request, "status", status,
        "list", list, "example", example, "exampleLabel", exampleLabel, "newExample", newExample, "toggleExample", toggleExample, "exampleVariants", Map(), "rich", !!module, "translation", translation, "add", add, "selectAll", selectAll, "cancel", cancel,
        "generate", generate, "regenerate", regenerate, "enrich", enrich, "rows", [], "selected", "", "verified", false,
        "ask", false, "resultSource", "", "drafts", Map(), "heading", heading, "modeButton", modeButton, "sourceLabel", sourceLabel)
    modeButton.OnEvent("Click", VocabSwitchMode)
    source.OnEvent("Change", (*) => VocabInvalidateSource())
    generate.OnEvent("Click", (*) => VocabGenerate(false))
    regenerate.OnEvent("Click", (*) => VocabGenerate(false, true))
    enrich.OnEvent("Click", (*) => VocabGenerate(true))
    newExample.OnEvent("Click", VocabGenerateExample)
    toggleExample.OnEvent("Click", VocabToggleExample)
    add.OnEvent("Click", VocabAddSelected)
    selectAll.OnEvent("Click", (*) => VocabSelectAll())
    list.OnEvent("ItemSelect", (*) => VocabShowDetails())
    list.OnEvent("Click", (*) => VocabShowDetails())
    settings.OnEvent("Click", VocabSettings)
    exports.OnEvent("Click", VocabQueue)
    cancel.OnEvent("Click", (*) => VocabCancel())
    close.OnEvent("Click", (*) => g.Hide())
    g.OnEvent("Close", (*) => (g.Hide(), 1))
    g.OnEvent("Escape", (*) => VocabEscape(g))
    return w
}

VocabInvalidateSource() {
    global _vocabWindow
    if !IsObject(_vocabWindow)
        return
    w := _vocabWindow
    if w["rows"].Length && !VocabRowsCurrent(w) {
        w["rows"] := []
        w["exampleVariants"] := Map()
        w["verified"] := false
        w["status"].Text := w["ask"] ? "Question changed. Generate expressions again." : "Source changed. Generate vocabulary again."
        VocabRenderRows()
    }
}

VocabRowsCurrent(w) {
    if !w["rows"].Length
        return false
    if w["ask"]
        return StrCompare(Trim(w["source"].Value), w["resultSource"], true) = 0
    return StrCompare(Trim(w["source"].Value), w["rows"][1]["example"], true) = 0
}

VocabRenderRows() {
    global _vocabWindow
    w := _vocabWindow
    list := w["list"]
    list.Opt("-Redraw")
    try {
        list.Delete()
        for _, entry in w["rows"]
            list.Add("", entry["expression"], entry["meaning"])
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
    return IsObject(variant) && variant["useNew"] ? variant["generated"] : original
}

VocabToggleExample(*) {
    global _vocabWindow
    w := _vocabWindow
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    selected := VocabSelectedIndices(w)
    if selected.Length != 1 || !VocabRowsCurrent(w)
        return
    original := w["rows"][selected[1]]
    variant := w["exampleVariants"].Get(original, "")
    if IsObject(variant) {
        variant["useNew"] := !variant["useNew"]
        VocabShowDetails()
    }
}

VocabShowDetails() {
    global _vocabWindow, _vocabBusy
    w := _vocabWindow
    indices := VocabSelectedIndices(w)
    busy := _vocabBusy || w.Get("pending", false)
    w["selectAll"].Enabled := w["rows"].Length > 0 && !_vocabBusy
    w["add"].Enabled := indices.Length > 0 && !busy
    w["add"].Text := indices.Length ? "+ Add " indices.Length " to Anki" : "+ Add selected"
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
    w["exampleLabel"].Text := (generated ? "New example (generated)" : "Original example")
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
    source := Trim(w["source"].Value)
    ask := w["ask"]
    if manual && ask
        return
    if source = "" || StrLen(source) > (ask ? 1800 : 4000) {
        w["status"].Text := ask ? "Enter a question or situation (up to 1,800 characters)." : "Enter the original sentence (up to 4,000 characters)."
        return
    }
    requested := manual ? Trim(w["request"].Value) : ""
    if manual && (requested = "" || StrLen(requested) > 300) {
        w["status"].Text := "Type a word or phrase to enrich in this sentence."
        return
    }
    ; A captured anchor is only valid if it remains in the reviewed source.
    selected := !ask && InStr(source, w["selected"], true) ? w["selected"] : ""
    mode := GetSetting("vocabulary_capture", "mode", GetSetting("settings", "default_mode"))
    key := VocabCacheKey(source, selected, requested, state["target"], state["translation"], mode, GetConfigGeneration(), ask)
    ; Regenerate deliberately bypasses a warm cache; leave its prior result intact
    ; until a new response is successfully validated and accepted.
    cached := forceRefresh ? "" : VocabCacheGet(_vocabCache, key)
    if IsObject(cached) {
        VocabAcceptRows(w, cached, manual, source, true, ask)
        return
    }
    prompt := ask ? VocabAskPrompt(source, state["target"], state["translation"]) : VocabPrompt(source, state["target"], state["translation"], requested, selected)
    status := ask ? (forceRefresh ? "Regenerating expressions..." : "Generating expressions...")
        : (forceRefresh ? "Regenerating vocabulary..." : "Generating vocabulary...")
    VocabStartRequest(w, mode, prompt, source, status, VocabResult.Bind(w, source, requested, key, manual, ask))
}

VocabGenerateExample(*) {
    global _vocabWindow, _vocabModal
    if IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return
    w := _vocabWindow
    selected := VocabSelectedIndices(w)
    if selected.Length != 1 || !VocabRowsCurrent(w)
        return
    original := w["rows"][selected[1]]
    variant := w["exampleVariants"].Get(original, "")
    previous := IsObject(variant) ? variant["generated"]["example"] : ""
    source := Trim(w["source"].Value)
    state := VocabEnsureState()
    mode := GetSetting("vocabulary_capture", "mode", GetSetting("settings", "default_mode"))
    prompt := VocabNewExamplePrompt(original, source, state["target"], state["translation"], previous)
    VocabStartRequest(w, mode, prompt, source, "Generating new example...", VocabNewExampleResult.Bind(w, original, source, w["ask"], previous))
}

VocabNewExampleResult(w, original, source, ask, previous, text, truncated) {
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
        generated := VocabParseNewExample(text, original, previous)
        w["exampleVariants"][original] := Map("generated", generated, "useNew", true)
        w["status"].Text := "New example ready for " original["expression"] "."
    } catch as e {
        w["status"].Text := "No usable example: " e.Message
    } finally VocabShowDetails()
}

VocabStartRequest(w, mode, prompt, source, status, callback) {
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
            callback, VocabRequestCancelled.Bind(w))
    } catch as e {
        w["status"].Text := "Unable to generate: " e.Message
        w["pending"] := false
    } finally {
        if !IsObject(_activeRequestContext) {
            FinalizeRequest("aborted")
            w["cancel"].Enabled := false
            if w.Get("pending", false) {
                w["pending"] := false
                w["status"].Text := "Generation could not start. Check AI settings."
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
    if IsObject(_vocabWindow) && _vocabWindow.Get("pending", false) {
        _vocabWindow["pending"] := false
        _vocabWindow["cancel"].Enabled := false
        _vocabWindow["status"].Text := "Generation ended without results. Try again."
        VocabShowDetails()
    }
}

VocabResult(w, source, requested, key, manual, ask, text, truncated) {
    global _vocabCache
    w["pending"] := false
    w["cancel"].Enabled := false
    try {
        if truncated
            throw Error("Provider output was truncated. Increase the mining token limit.")
        entries := VocabParseReply(text, source, ask)
        if manual
            entries := VocabClosestEntries(entries, requested)
        VocabCachePut(_vocabCache, key, entries)
        VocabAcceptRows(w, entries, manual, source, false, ask)
    } catch as e {
        w["status"].Text := "No usable response: " e.Message
    } finally VocabShowDetails()
}

VocabAcceptRows(w, entries, manual, source, cached := false, ask := false) {
    if w["ask"] != ask || StrCompare(Trim(w["source"].Value), source, true) != 0 {
        w["status"].Text := "Input changed; result cached. Generate for the current text."
        return
    }
    if manual {
        ; Merge into the existing results for the same source; replace matching row.
        merged := []
        for _, entry in entries
            merged.Push(entry)
        for _, old in w["rows"] {
            if StrCompare(old["example"], source, true) != 0
                continue
            exists := false
            for _, entry in entries {
                if StrLower(old["expression"]) = StrLower(entry["expression"])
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
    w["resultSource"] := source
    w["status"].Text := entries.Length " result(s)" (cached ? " · reused from cache" : "")
    VocabRenderRows()
}

VocabEscape(g) {
    global _activeRequestContext
    if CanCancelActiveRequest() && _activeRequestContext.Get("promptName", "") = "vocabulary_capture"
        VocabCancel()
    else
        g.Hide()
}

VocabRequestCancelled(w) {
    w["pending"] := false
    w["cancel"].Enabled := false
    w["status"].Text := "Request cancelled. Previous results kept."
    VocabShowDetails()
}

VocabCancel() {
    global _activeRequestContext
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
    w := _vocabWindow, selected := VocabSelectedIndices(w)
    if !selected.Length
        return
    _vocabBusy := true
    VocabShowDetails()
    added := 0, skipped := 0, rejected := 0, uncertain := 0, pending := 0
    batch := [], details := ""
    try {
        state := VocabEnsureState(), dest := VocabDestination(state)
        source := Trim(w["source"].Value)
        ; Snapshot exactly the highlighted entries, not the entire list.
        if w["ask"] {
            if !VocabRowsCurrent(w)
                throw Error("Question changed. Generate expressions again.")
        } else {
            for _, index in selected {
                if StrCompare(source, w["rows"][index]["example"], true) != 0
                    throw Error("Source changed. Generate vocabulary again.")
            }
        }
        originalQueue := state["queue"].Clone()
        try {
            for _, index in selected {
                entry := VocabEffectiveEntry(w, index)
                row := VocabFindQueueRow(state, entry, dest)
                if !IsObject(row) {
                    if state["queue"].Length >= 500
                        throw Error("Export list is full. Clear completed entries.")
                    row := Map("entry", entry, "destination", dest, "status", "pending")
                    state["queue"].Push(row)
                }
                if row["status"] = "added"
                    skipped++
                else if row["status"] != "pending"
                    uncertain++
                else
                    batch.Push(row)
            }
            ; Persist every new pending row once before the first Anki mutation.
            if originalQueue.Length != state["queue"].Length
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
        w["status"].Text := added " added"
            . (skipped ? ", " skipped " already added" : "")
            . (rejected ? ", " rejected " rejected" : "")
            . (uncertain ? ", " uncertain " uncertain" : "")
            . (pending ? ", " pending " pending" : "")
            . ((rejected || uncertain || pending) ? " - see Export list" : " to Anki.")
        if details != "" && (pending || uncertain)
            w["status"].Text .= ": " SubStr(details, 1, 120)
    } catch as e {
        w["status"].Text := "Not confirmed added: " e.Message
        MsgBox(e.Message, "Vocabulary Capture")
    } finally {
        _vocabBusy := false
        VocabShowDetails()
    }
}

VocabSettings(*) {
    global _vocabWindow, _vocabBusy, _vocabModal
    if IsRequestOrCaptureBusy() || _vocabBusy || IsObject(_vocabModal)
        return
    state := VocabEnsureState()
    g := Gui("+Owner" _vocabWindow["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture · Settings")
    g.SetFont("s10", "Segoe UI")
    g.AddText("w480", "Languages")
    g.AddText("xm", "Target language")
    target := g.AddEdit("xm w480", state["target"])
    g.AddText("xm", "Translation language")
    translation := g.AddEdit("xm w480", state["translation"])
    g.AddText("xm w480", "AI provider: " GetSetting("vocabulary_capture", "mode", GetSetting("settings", "default_mode")) " (shared AI Tools settings)")
    g.AddText("xm", "Anki deck")
    deck := g.AddDropDownList("xm w480", [])
    g.AddText("xm", "Existing Anki note type")
    model := g.AddDropDownList("xm w480", [])
    fields := []
    for _, label in ["Word or phrase", "Meaning", "Example sentence", "Sentence translation"] {
        g.AddText("xm", label)
        fields.Push(g.AddDropDownList("xm w480", []))
    }
    notice := g.AddText("xm w480 h40", "Connect to Anki Desktop to load decks and fields.")
    refresh := g.AddButton("xm w135", "Refresh from Anki")
    save := g.AddButton("x+8 w120 Default", "Save")
    close := g.AddButton("x+8 w100", "Cancel")
    data := Map("gui", g, "target", target, "translation", translation, "deck", deck, "model", model, "fields", fields, "notice", notice, "loaded", false)
    refresh.OnEvent("Click", (*) => VocabLoadDestinations(data, state))
    model.OnEvent("Change", (*) => VocabLoadModelFields(data, state))
    save.OnEvent("Click", (*) => VocabSaveSettings(data, state))
    close.OnEvent("Click", (*) => VocabCloseModal(g))
    g.OnEvent("Close", (*) => VocabCloseModal(g))
    g.OnEvent("Escape", (*) => VocabCloseModal(g))
    _vocabModal := g
    _vocabWindow["gui"].Opt("+Disabled")
    g.Show()
    VocabLoadDestinations(data, state)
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
        VocabChoose(data["deck"], decks, state["deck"])
        VocabChoose(data["model"], models, state["model"])
        data["loaded"] := true
        VocabLoadModelFields(data, state)
    } catch as e {
        data["loaded"] := false
        data["notice"].Text := "Anki not available. Language settings can still be saved."
    }
}

VocabLoadModelFields(data, state) {
    try {
        model := data["model"].Text
        fields := model != "" ? VocabAnki("modelFieldNames", Map("modelName", model)) : []
        if !(fields is Array)
            throw Error("Invalid model fields.")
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

VocabSaveSettings(data, state) {
    global _vocabWindow, _vocabState
    try {
        target := Trim(data["target"].Value), translation := Trim(data["translation"].Value)
        if target = "" || translation = "" || StrLen(target) > 80 || StrLen(translation) > 80 || InStr(target, Chr(10)) || InStr(translation, Chr(10))
            throw Error("Enter both languages (up to 80 characters).")
        updated := state.Clone()
        updated["target"] := target, updated["translation"] := translation
        if data["loaded"] && (data["deck"].Text != "" || data["model"].Text != "") {
            fields := []
            for _, control in data["fields"]
                fields.Push(control.Text)
            dest := Map("deck", data["deck"].Text, "model", data["model"].Text, "fields", fields)
            VocabValidateMapping(dest)
            for key, value in dest
                updated[key] := value
        }
        VocabSaveState(updated)
        _vocabState := updated
        _vocabWindow["language"].Text := target "  →  " translation
        if StrCompare(target, state["target"], true) != 0 || StrCompare(translation, state["translation"], true) != 0 {
            _vocabWindow["rows"] := []
            _vocabWindow["exampleVariants"] := Map()
            VocabRenderRows()
        }
        VocabCloseModal(data["gui"])
    } catch as e
        data["notice"].Text := e.Message
}

VocabCloseModal(g) {
    global _vocabModal, _vocabWindow
    _vocabModal := ""
    _vocabWindow["gui"].Opt("-Disabled")
    g.Destroy()
    return 1
}

VocabQueue(*) {
    global _vocabWindow, _vocabBusy, _vocabModal
    if IsRequestOrCaptureBusy() || _vocabBusy || IsObject(_vocabModal)
        return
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
