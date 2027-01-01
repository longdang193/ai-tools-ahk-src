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

root := A_Temp "\vocab-loopback-" A_TickCount "-" DllCall("GetCurrentProcessId", "uint")
DirCreate(root)
SETTINGS_FILE := root "\settings.ini"
DEBUG_LOG_FILE := root "\debug.log"
portFile := root "\port.txt"
DEFAULT_MAX_TOKENS := 1000
DEFAULT_TEMPERATURE := 0.7
DEFAULT_TOP_P := 1
DEFAULT_API_TIMEOUT := 5
DEFAULT_CONNECT_TIMEOUT := 1
DEFAULT_SEND_TIMEOUT := 1
HTTP_RESOLVE_TIMEOUT := 1000
WAIT_TOOLTIP_UPDATE_INTERVAL := 500
TOOLTIP_CLEAR_DELAY := 1000
MSGBOX_ERROR := 16
MIN_TEXT_LENGTH := 1
MAX_TEXT_LENGTH := 16000
checks := 0
pid := 0
exitCode := 0
try {
    Run('node "' A_ScriptDir '\vocabulary-capture-mock.js" "' portFile '"', , "Hide", &pid)
    start := A_TickCount
    while !FileExist(portFile) {
        if A_TickCount - start > 5000
            throw Error("Mock server failed to start.")
        Sleep(25)
    }
    endpoint := "http://127.0.0.1:" Trim(FileRead(portFile))
    FileAppend("[settings]`ndefault_mode=mode_mock`ndefault_api_key=test-only-key`nconfirm_before_send=true`nmax_retries=0`n[mode_mock]`nmodel=fixture`nendpoint=" endpoint "/v1/chat/completions`n", SETTINGS_FILE, "UTF-8-RAW")
    _vocabState := VocabNewState()
    _vocabState["deck"] := "Scratch", _vocabState["model"] := "Scratch Type"
    _vocabState["fields"] := ["Word", "Meaning", "Example", "Translation"]
    sentence := "Obwohl ich anfangs Zweifel hatte, stellte sich die Entscheidung im Nachhinein als richtig heraus."
    w := VocabBuildWindow()
    _vocabWindow := w
    w["source"].Value := sentence
    w["selected"] := "Zweifel"

    ; Run actual async shared provider path, structured response callback and reusable native result list.
    VocabGenerate(false)
    WaitResult()
    Check("native suggestions", w["list"].GetCount(), 2)
    Check("source selection retained", w["source"].Value, sentence)
    Check("mock provider called once", VocabAnkiRequest(endpoint, "testStats")["ai"], 1)
    VocabGenerate(false)
    Check("cached result avoids second request", VocabAnkiRequest(endpoint, "testStats")["ai"], 1)

    ; New example is scoped to the one selected row; the original row and
    ; original sentence remain untouched. Revert/choose can switch any time.
    Check("new example enabled for single row", w["newExample"].Enabled, true)
    PostMessage(0xF5, 0, 0, w["newExample"].Hwnd)
    Sleep(100)
    WaitResult()
    Check("one explicit example request", VocabAnkiRequest(endpoint, "testStats")["examples"], 1)
    Check("original example unchanged", w["rows"][1]["example"], sentence)
    Check("second row retains original", VocabEffectiveEntry(w, 2)["example"], sentence)
    Check("new example selected", VocabEffectiveEntry(w, 1)["example"], "Ich hatte Zweifel an dem Plan.")
    Check("meaning unchanged", VocabEffectiveEntry(w, 1)["meaning"], w["rows"][1]["meaning"])
    Check("original captured input untouched", w["source"].Value, sentence)
    PostMessage(0xF5, 0, 0, w["toggleExample"].Hwnd)
    Sleep(100)
    Check("use original reinstates exact source", VocabEffectiveEntry(w, 1)["example"], sentence)
    PostMessage(0xF5, 0, 0, w["toggleExample"].Hwnd)
    Sleep(100)
    Check("use new reselects generated alternative", VocabEffectiveEntry(w, 1)["example"], "Ich hatte Zweifel an dem Plan.")
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", "wrong_expression"))
    PostMessage(0xF5, 0, 0, w["newExample"].Hwnd)
    Sleep(100)
    WaitResult()
    Check("invalid new example keeps chosen variant", VocabEffectiveEntry(w, 1)["example"], "Ich hatte Zweifel an dem Plan.")
    Check("invalid example shows useful error", InStr(w["status"].Text, "No usable example") > 0, true)
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", "delayed"))
    VocabGenerateExample()
    Check("new example request can be cancelled", CanCancelActiveRequest(), true)
    PostMessage(0xF5, 0, 0, w["cancel"].Hwnd)
    Sleep(150)
    WaitResult()
    Check("cancelled alternative retains chosen variant", VocabEffectiveEntry(w, 1)["example"], "Ich hatte Zweifel an dem Plan.")
    Check("cancelled alternative retains row count", w["rows"].Length, 2)
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", ""))

    ; The real add-entry handler uses the real WinHTTP API adapter, but a disposable endpoint.
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("exactly one note write", stats["adds"], 1)
    Check("chosen replacement emphasis exported", stats["fields"]["Example"], 'Ich <b data-vocab-capture="1">hatte</b> <b data-vocab-capture="1">Zweifel</b> an dem Plan.')
    Check("queue durably marked added", VocabLoadState()["queue"][1]["status"], "added")
    Check("native row shows confirmed addition", w["list"].GetText(1, 3), "Added")
    Check("successful add feedback remains visible", InStr(w["status"].Text, "1 added to Anki") > 0, true)
    Check("added row cannot be added again", w["add"].Enabled, false)
    Check("added button is explicit confirmation", w["add"].Text, "Added to Anki")
    Check("added row remains selected for preview", VocabSelectedIndices(w).Length, 1)
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    Check("repeat manual click deduplicated", VocabAnkiRequest(endpoint, "testStats")["adds"], 1)

    VocabToggleExample()
    Check("status follows original rather than other exported example", w["list"].GetText(1, 3), "Ready")
    Check("different selected example remains actionable", w["add"].Enabled, true)
    Check("reverting does not modify previously exported queue entry", VocabLoadState()["queue"][1]["entry"]["example"], "Ich hatte Zweifel an dem Plan.")
    VocabToggleExample()
    Check("return to exported variant restores added state", w["list"].GetText(1, 3), "Added")
    Check("return to exported variant disables duplicate button", w["add"].Enabled, false)
    ; Recompute from the durable queue, not the current selection or prior GUI label.
    _vocabState := VocabLoadState()
    VocabRenderRows()
    Check("fresh state reload retains confirmed row", w["list"].GetText(1, 3), "Added")
    originalDeck := _vocabState["deck"]
    _vocabState["deck"] := "Different destination"
    VocabRefreshRowStatuses(w)
    VocabShowDetails()
    Check("different destination is not falsely marked added", w["list"].GetText(1, 3), "Ready")
    _vocabState["deck"] := originalDeck
    VocabRefreshRowStatuses(w)
    VocabShowDetails()
    Check("original destination restores added state", w["list"].GetText(1, 3), "Added")
    aiBeforeManual := VocabAnkiRequest(endpoint, "testStats")["ai"]
    w["request"].Value := "Zweifel"
    VocabGenerate(true)
    WaitResult()
    Check("manual exact expression listed first", w["rows"][1]["expression"], "Zweifel")
    Check("manual result integrated with initial results", w["list"].GetCount(), 3)
    Check("manual enrichment adds exactly one request", VocabAnkiRequest(endpoint, "testStats")["ai"], aiBeforeManual + 1)

    ; Exact user screenshot sentence, with one initial result replayed from cache.
    dense := "Mit seinem selbst gebauten Gefährt zog er auf dem Dorffest sofort alle Blicke auf sich"
    w["source"].Value := dense
    w["selected"] := "Gefährt"
    VocabInvalidateSource()
    Check("new sentence clears stale rows", w["list"].GetCount(), 0)
    VocabGenerate(false)
    WaitResult()
    Check("singleton reproduction", w["list"].GetCount(), 1)
    Check("first dense provider call", VocabAnkiRequest(endpoint, "testStats")["dense"], 1)
    VocabGenerate(false)
    Check("normal Generate reuses singleton", VocabAnkiRequest(endpoint, "testStats")["dense"], 1)
    Check("native regenerate button exists", w["regenerate"].Text, "Regenerate")
    ; Click the actual native button (BM_CLICK); no foreground window or user input required.
    PostMessage(0xF5, 0, 0, w["regenerate"].Hwnd)
    Sleep(150)
    WaitResult()
    Check("Regenerate bypasses cache", VocabAnkiRequest(endpoint, "testStats")["dense"], 2)
    Check("four distinct useful entries", w["list"].GetCount(), 4)
    Check("source unchanged by regeneration", w["source"].Value, dense)
    Check("noun preserved alongside idiom", w["rows"][2]["expression"], "das Gefährt")
    Check("participial phrase preserved", w["rows"][3]["expression"], "selbst gebaut")
    Check("festival noun preserved", w["rows"][4]["expression"], "das Dorffest")
    Check("split idiom bolded", InStr(VocabExampleHtml(w["rows"][1]), '<b data-vocab-capture="1">zog</b>') > 0, true)
    VocabGenerate(false)
    Check("new results cached", w["list"].GetCount(), 4)
    Check("cache reuse makes no request", VocabAnkiRequest(endpoint, "testStats")["dense"], 2)
    VocabGenerate(false, true)
    WaitResult()
    Check("fresh failure actually attempted", VocabAnkiRequest(endpoint, "testStats")["dense"], 3)
    Check("truncated regeneration retains previous results", w["list"].GetCount(), 4)
    VocabGenerate(false)
    Check("failure did not overwrite valid cache", w["list"].GetCount(), 4)
    Check("post-failure cache hit", VocabAnkiRequest(endpoint, "testStats")["dense"], 3)

    ; Select non-contiguous rows 2, 3 and 4; row 3 is explicitly rejected.
    w["list"].Modify(0, "-Select")
    w["list"].Modify(2, "Select Focus")
    w["list"].Modify(3, "Select")
    w["list"].Modify(4, "Select")
    VocabShowDetails()
    Check("multiple rows actually selected", VocabSelectedIndices(w).Length, 3)
    Check("new example disabled for multiple selection", w["newExample"].Enabled, false)
    Check("button identifies selection count", w["add"].Text, "+ Add 3 to Anki")
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("only two accepted selected entries exported", stats["adds"], 3)
    Check("selected noun 2 exported", stats["words"][2], "das Gefährt")
    Check("continue after rejected row 3", stats["words"][3], "das Dorffest")
    Check("unselected idiom not exported", InStr(VocabJson(stats["words"]), "alle Blicke") = 0, true)
    Check("batch rejection reported", InStr(w["status"].Text, "1 rejected") > 0, true)
    Check("rejected row retained pending", VocabLoadState()["queue"][3]["status"], "pending")
    Check("unselected row remains ready", w["list"].GetText(1, 3), "Ready")
    Check("first successful selected row added", w["list"].GetText(2, 3), "Added")
    Check("explicit rejection remains pending and retryable", w["list"].GetText(3, 3), "Pending")
    Check("last successful selected row added", w["list"].GetText(4, 3), "Added")
    Check("mixed selection only counts retryable row", w["add"].Text, "+ Add 1 to Anki")
    PostMessage(0xF5, 0, 0, w["selectAll"].Hwnd)
    Sleep(100)
    Check("native Select all button selects four", VocabSelectedIndices(w).Length, 4)
    Check("button counts only actionable rows after Select all", w["add"].Text, "+ Add 2 to Anki")
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("select all adds only previously unadded accepted entry", stats["adds"], 4)
    Check("unselected idiom now explicitly selected", stats["words"][4], "alle Blicke auf sich ziehen")
    Check("already-added count reported", InStr(w["status"].Text, "2 already added") > 0, true)
    VocabGenerate(false)
    Check("cached regeneration retains exact added receipt", w["list"].GetText(1, 3), "Added")
    Check("cached regeneration retains pending rejection", w["list"].GetText(3, 3), "Pending")
    Check("cache refresh disables adding selected confirmed result", w["add"].Enabled, false)

    ; Persist every selected row before a possibly ambiguous add. Stop after the uncertain write.
    batchSource := "Der Fluss ist tief und das Ufer steil."
    w["source"].Value := batchSource
    batchRows := []
    for _, pair in [["der Fluss", "Fluss"], ["tief", "tief"], ["das Ufer", "Ufer"]] {
        batchRows.Push(Map("expression", pair[1], "meaning", pair[1], "example", batchSource, "translation", "The river is deep and the bank steep.",
            "ranges", VocabResolveSpans(batchSource, [Map("text", pair[2])])))
    }
    VocabAcceptRows(w, batchRows, false, batchSource)
    VocabSelectAll()
    VocabAnkiRequest(endpoint, "testSetFail", Map("word", "tief"))
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("one added before failure", stats["adds"], 5)
    Check("last selected not attempted after failure", InStr(VocabJson(stats["words"]), "das Ufer") = 0, true)
    queue := VocabLoadState()["queue"]
    Check("first row retained added", queue[6]["status"], "added")
    Check("failed write retained uncertain", queue[7]["status"], "uncertain")
    Check("remaining selected persisted pending", queue[8]["status"], "pending")
    Check("summary reports uncertainty", InStr(w["status"].Text, "1 uncertain") > 0, true)
    Check("confirmed row is marked added after partial batch", w["list"].GetText(1, 3), "Added")
    Check("ambiguous write is not falsely marked added", w["list"].GetText(2, 3), "Check Anki")
    Check("unattempted row remains pending", w["list"].GetText(3, 3), "Pending")
    w["list"].Modify(0, "-Select")
    w["list"].Modify(2, "Select Focus")
    VocabShowDetails()
    Check("uncertain row cannot be retried accidentally", w["add"].Enabled, false)
    Check("uncertain action explicitly says check Anki", w["add"].Text, "Check Anki")
    w["list"].Modify(3, "Select")
    VocabShowDetails()
    Check("pending row remains retryable", w["add"].Enabled, true)
    Check("only pending row counted", w["add"].Text, "+ Add 1 to Anki")

    ; A delayed provider response is cancelled through the actual native button.
    w["source"].Value := "Cancel fixture is intentionally delayed."
    VocabInvalidateSource()
    VocabGenerate(false)
    Check("provider request active", CanCancelActiveRequest(), true)
    PostMessage(0xF5, 0, 0, w["cancel"].Hwnd)
    Sleep(150)
    WaitResult()
    Check("cancel button releases request guard", _running, false)
    Check("cancel no longer active", CanCancelActiveRequest(), false)
    Check("cancel status shown in popup", InStr(w["status"].Text, "Request cancelled") > 0, true)
    Check("cancel tooltip cleared", _waitTooltipActive, false)
    Check("no late cancelled results", w["list"].GetCount(), 0)

    w["source"].Value := "A different sentence."
    VocabInvalidateSource()
    Check("changed source clears stale rows", w["list"].GetCount(), 0)
    Check("same GUI remains allocated", w["gui"].Hwnd, _vocabWindow["gui"].Hwnd)

    ; Switch the real reusable window to question-based generation, with no captured sentence.
    PostMessage(0xF5, 0, 0, w["modeButton"].Hwnd)
    Sleep(200)
    Check("native mode switch", w["ask"], true)
    Check("Ask starts without captured text", w["source"].Value, "")
    Check("Ask hides source enrichment", w["enrich"].Visible, false)
    Check("Ask input label", w["sourceLabel"].Text, "Question or situation")
    question := "How do I confirm the train direction?"
    w["source"].Value := question
    VocabGenerate(false)
    WaitResult()
    Check("three generated phrases", w["list"].GetCount(), 3)
    Check("specific generated example", w["rows"][2]["example"], "F" Chr(228) "hrt dieser Zug nach Berlin?")
    Check("question unchanged", w["source"].Value, question)
    Check("Ask provider called", VocabAnkiRequest(endpoint, "testStats")["ask"], 1)
    VocabGenerate(false)
    Check("Ask cache reuse", VocabAnkiRequest(endpoint, "testStats")["ask"], 1)
    VocabGenerate(false, true)
    WaitResult()
    Check("Ask Regenerate calls provider", VocabAnkiRequest(endpoint, "testStats")["ask"], 2)
    w["list"].Modify(0, "-Select")
    w["list"].Modify(2, "Select Focus")
    VocabShowDetails()
    PostMessage(0xF5, 0, 0, w["newExample"].Hwnd)
    Sleep(100)
    WaitResult()
    Check("Ask new example selected", VocabEffectiveEntry(w, 2)["example"], "F" Chr(228) "hrt dieser Zug nach München?")
    Check("Ask original still available", w["rows"][2]["example"], "F" Chr(228) "hrt dieser Zug nach Berlin?")
    Check("Ask question unchanged after new example", w["source"].Value, question)
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("only selected Ask expression exported", stats["adds"], 6)
    Check("Ask uses generated example and exact highlight", stats["fields"]["Example"], '<b data-vocab-capture="1">F' Chr(228) 'hrt dieser Zug nach</b> München?')
    Check("Ask four-field mapping", stats["fields"].Count, 4)
    Check("Ask queued generated example", VocabLoadState()["queue"][9]["entry"]["example"], "F" Chr(228) "hrt dieser Zug nach München?")
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", "delayed"))
    VocabGenerateExample()
    Check("Ask replacement pending", CanCancelActiveRequest(), true)
    w["source"].Value := "Changed while alternative pending"
    VocabInvalidateSource()
    WaitResult()
    Check("late alternative cannot restore stale rows", w["rows"].Length, 0)
    Check("late alternative cannot enable export", w["add"].Enabled, false)
    Check("prior Ask queue unaffected by stale alternative", VocabLoadState()["queue"][9]["entry"]["example"], "F" Chr(228) "hrt dieser Zug nach München?")
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", ""))
    w["source"].Value := "Cancel fixture in Ask mode"
    VocabInvalidateSource()
    Check("edited question removes results", w["list"].GetCount(), 0)
    VocabGenerate(false)
    Check("Ask request active", CanCancelActiveRequest(), true)
    w["source"].Value := "A new question"
    VocabInvalidateSource()
    WaitResult()
    Check("late Ask reply cannot repopulate stale results", w["list"].GetCount(), 0)
    Check("stale Ask reply cannot enable export", w["add"].Enabled, false)
    ; Exercise the same button handler without depending on desktop focus.
    VocabSwitchMode()
    Check("return to sentence mining", w["ask"], false)
    Check("sentence draft restored", w["source"].Value, "A different sentence.")
    Check("manual expression restored in mining UI", w["enrich"].Visible, true)
    ; Exercise the same button handler without depending on desktop focus.
    VocabSwitchMode()
    Check("question draft restored", w["source"].Value, "A new question")
    ; The learner's exact annotation case. An existing "es" is first added to
    ; the disposable Anki endpoint, then another sense is rejected as duplicate.
    VocabSwitchMode()
    source := "Es ist kalt."
    w["source"].Value := source
    VocabInvalidateSource()
    rows := [Map("expression", "es", "meaning", "it", "example", source, "translation", "It is cold.",
        "ranges", [Map("start", 1, "length", 2)])]
    VocabAcceptRows(w, rows, false, source)
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    Check("first es already exported", VocabAnkiRequest(endpoint, "testStats")["words"][7], "es")
    otherSource := "Es gibt viele Varianten."
    w["source"].Value := otherSource
    VocabInvalidateSource()
    other := Map("expression", "es", "meaning", "dummy subject", "example", otherSource, "translation", "There are many variants.",
        "ranges", [Map("start", 1, "length", 2)])
    extra := Map("expression", "Varianten", "meaning", "variants", "example", otherSource, "translation", "There are many variants.",
        "ranges", [Map("start", 14, "length", 9)])
    rows := [other, extra]
    VocabAcceptRows(w, rows, false, otherSource)
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    Check("original es duplicate rejected", VocabAnkiRequest(endpoint, "testStats")["adds"], 7)
    Check("duplicate remains pending", w["list"].GetText(1, 3), "Pending")
    ; Native list notifications and keyboard messages exercise the same
    ; handler even on a locked desktop, with no global synthetic input.
    w["gui"].Show("Hide w710 h730")
    NotifyCellDoubleClick(w, 1, 1)
    Check("native notification starts expression editor", IsObject(w["cellEdit"]), true)
    Check("editor starts with exact expression", w["cellEditor"].Value, "es")
    w["cellEditor"].Value := "es (cancelled)"
    PostMessage(0x100, 0x1B, 0, w["cellEditor"].Hwnd)
    Sleep(75)
    Check("Escape cancels native cell editor", IsObject(w["cellEdit"]), false)
    Check("Escape preserves original cell", w["list"].GetText(1, 1), "es")
    NotifyCellDoubleClick(w, 1, 3)
    Check("status cell cannot be edited", IsObject(w["cellEdit"]), false)
    NotifyCellDoubleClick(w, 1, 2)
    Check("native subitem notification opens meaning", w["cellEditor"].Value, "dummy subject")
    w["cellEditor"].Value := "native edit"
    PostMessage(0x100, 0xD, 0, w["cellEditor"].Hwnd)
    Sleep(75)
    Check("Enter commits native cell editor", IsObject(w["cellEdit"]), false)
    Check("Enter writes meaning cell", w["list"].GetText(1, 2), "native edit")
    Check("restore meaning for fixture", VocabApplyCellEdit(w, 1, "meaning", "dummy subject"), true)
    oldCount := _vocabState["queue"].Length
    Check("blank edit rejected", VocabApplyCellEdit(w, 1, "expression", "  "), false)
    Check("duplicate result expression rejected", VocabApplyCellEdit(w, 1, "expression", "varianten"), false)
    Check("failed pending persistence preserves edit", VocabApplyCellEdit(w, 1, "expression", "es (note)", (*) => ThrowFixtureSave()), false)
    Check("pending persistence failure preserves old word", w["list"].GetText(1, 1), "es")
    Check("editable expression succeeds", VocabApplyCellEdit(w, 1, "expression", "es (note)"), true)
    Check("edited meaning succeeds", VocabApplyCellEdit(w, 1, "meaning", "impersonal subject"), true)
    Check("word cell changes", w["list"].GetText(1, 1), "es (note)")
    Check("meaning cell changes", w["list"].GetText(1, 2), "impersonal subject")
    Check("model result remains untouched", other["expression"], "es")
    Check("cache row remains untouched", other["meaning"], "dummy subject")
    Check("retargeted pending queue has no stale duplicate", _vocabState["queue"].Length, oldCount)
    Check("retargeted queue persists edited word", VocabLoadState()["queue"][oldCount]["entry"]["expression"], "es (note)")
    VocabAcceptRows(w, rows, false, otherSource, true)
    Check("same cached row retains annotation", w["list"].GetText(1, 1), "es (note)")
    Check("same cached row retains meaning", w["list"].GetText(1, 2), "impersonal subject")
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("edited word preflight permits distinct note", stats["adds"], 8)
    Check("exact annotated expression exported", stats["fields"]["Word"], "es (note)")
    Check("edited meaning exported", stats["fields"]["Meaning"], "impersonal subject")
    Check("verified source highlight unchanged", stats["fields"]["Example"], '<b data-vocab-capture="1">Es</b> gibt viele Varianten.')
    Check("translation unchanged", stats["fields"]["Translation"], "There are many variants.")
    Check("edited receipt marked added", w["list"].GetText(1, 3), "Added")
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    Check("edited receipt prevents repeat add", VocabAnkiRequest(endpoint, "testStats")["adds"], 8)
    Check("editing added row creates independent draft", VocabApplyCellEdit(w, 1, "expression", "es (another note)"), true)
    Check("previous added receipt unchanged", VocabLoadState()["queue"][oldCount]["entry"]["expression"], "es (note)")
    Check("new draft is ready", w["list"].GetText(1, 3), "Ready")
    Check("reverting to exact added expression", VocabApplyCellEdit(w, 1, "expression", "es (note)"), true)
    Check("reverted receipt restores Added", w["list"].GetText(1, 3), "Added")
    VocabAcceptRows(w, [other.Clone()], true, otherSource)
    Check("manual enrichment keeps distinct annotated draft", w["list"].GetCount(), 3)
    Check("manual enrichment keeps new plain word", w["list"].GetText(1, 1), "es")
    Check("manual enrichment retains prior annotated word", w["list"].GetText(2, 1), "es (note)")
    Check("annotated receipt remains Added after merge", w["list"].GetText(2, 3), "Added")
    w["source"].Value := "Different text."
    VocabInvalidateSource()
    Check("new source discards session edits", w["rowEdits"].Count, 0)
    ; A relabeled lexical expression still generates a natural example for
    ; the original term, then exports/preview the edited word and meaning.
    w["source"].Value := sentence
    w["selected"] := "Zweifel"
    VocabGenerate(false)
    WaitResult()
    Check("annotation before new example", VocabApplyCellEdit(w, 1, "expression", "Zweifel haben (note)"), true)
    Check("meaning before new example", VocabApplyCellEdit(w, 1, "meaning", "be unsure"), true)
    VocabGenerateExample()
    WaitResult()
    Check("edited expression still generates natural example", VocabEffectiveEntry(w, 1)["example"], "Ich hatte Zweifel an dem Plan.")
    Check("generated variant retains edited expression", VocabEffectiveEntry(w, 1)["expression"], "Zweifel haben (note)")
    Check("generated variant retains edited meaning", VocabEffectiveEntry(w, 1)["meaning"], "be unsure")
    VocabToggleExample()
    Check("original variant retains edited expression", VocabEffectiveEntry(w, 1)["expression"], "Zweifel haben (note)")
    Check("original example exact", VocabEffectiveEntry(w, 1)["example"], sentence)
    Check("reverting meaning works across variants", VocabApplyCellEdit(w, 1, "meaning", "to have doubts"), true)
    VocabToggleExample()
    Check("generated variant reverted meaning", VocabEffectiveEntry(w, 1)["meaning"], "to have doubts")
    Check("generated variant emphasis still valid", VocabExampleHtml(VocabEffectiveEntry(w, 1)), 'Ich <b data-vocab-capture="1">hatte</b> <b data-vocab-capture="1">Zweifel</b> an dem Plan.')
    Check("editing and example generation do not add notes", VocabAnkiRequest(endpoint, "testStats")["adds"], 8)
    ; Exercise the screenshot phrase through the native New Example button
    ; and actual shared WinHTTP provider path. No new retry or export is needed.
    modalSource := "Ich würde sagen, ungefähr zwei Stunden sollten reichen."
    w["source"].Value := modalSource
    VocabInvalidateSource()
    w["selected"] := "sollten reichen"
    VocabGenerate(false)
    WaitResult()
    Check("modal source has exact phrase", w["rows"][1]["expression"], "sollten reichen")
    Check("modal original sentence unchanged", w["rows"][1]["example"], modalSource)
    before := VocabAnkiRequest(endpoint, "testStats")
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", "empty_spans"))
    PostMessage(0xF5, 0, 0, w["newExample"].Hwnd)
    Sleep(100)
    WaitResult()
    Check("empty metadata recovered via New example", VocabEffectiveEntry(w, 1)["example"], "Zwei Decken sollten reichen.")
    Check("exact phrase recovered and bolded", VocabExampleHtml(VocabEffectiveEntry(w, 1)),
        'Zwei Decken <b data-vocab-capture="1">sollten reichen</b>.')
    Check("new example success feedback", InStr(w["status"].Text, "New example ready") > 0, true)
    Check("recovery requires exactly one request", VocabAnkiRequest(endpoint, "testStats")["examples"], before["examples"] + 1)
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", "ambiguous_empty"))
    PostMessage(0xF5, 0, 0, w["newExample"].Hwnd)
    Sleep(100)
    WaitResult()
    Check("ambiguous response retains chosen example", VocabEffectiveEntry(w, 1)["example"], "Zwei Decken sollten reichen.")
    Check("ambiguous response retains warning", InStr(w["status"].Text, "No usable example") > 0, true)
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", "split"))
    PostMessage(0xF5, 0, 0, w["newExample"].Hwnd)
    Sleep(100)
    WaitResult()
    Check("valid separated phrase accepted", VocabExampleHtml(VocabEffectiveEntry(w, 1)),
        'Für den Ausflug <b data-vocab-capture="1">sollten</b> zwei Flaschen Wasser <b data-vocab-capture="1">reichen</b>.')
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", "bad_split"))
    PostMessage(0xF5, 0, 0, w["newExample"].Hwnd)
    Sleep(100)
    WaitResult()
    Check("invalid separated phrase retains warning", InStr(w["status"].Text, "No usable example") > 0, true)
    Check("invalid separated phrase retains prior variant", VocabEffectiveEntry(w, 1)["example"], "Für den Ausflug sollten zwei Flaschen Wasser reichen.")
    Check("no silent retries for rejected or recovered examples", VocabAnkiRequest(endpoint, "testStats")["examples"], before["examples"] + 4)
    Check("no note writes while generating alternatives", VocabAnkiRequest(endpoint, "testStats")["adds"], before["adds"])
    Check("original modal source remains exact", w["rows"][1]["example"], modalSource)
    ; The exact screenshot passage exercises the real request and callback,
    ; cache, result identity, manual merge, and selected export end-to-end.
    firstSentence := "Ich denke, die Leute sollten besser informiert werden."
    secondSentence := "Sie sollten wissen, wie eine Blutspende abläuft und warum sie wichtig ist."
    passage := firstSentence " " secondSentence
    w["source"].Value := passage
    w["selected"] := ""
    VocabInvalidateSource()
    before := VocabAnkiRequest(endpoint, "testStats")
    VocabGenerate(false)
    WaitResult()
    Check("passage provider called once", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+1)
    Check("passage accepts both original sentences", w["list"].GetCount(), 2)
    Check("entire original passage stays visible", w["source"].Value, passage)
    Check("source identity uses passage rather than first row", VocabRowsCurrent(w), true)
    Check("new example remains available for source excerpt", w["newExample"].Enabled, true)
    w["list"].Modify(0, "-Select")
    w["list"].Modify(2, "Select Focus")
    VocabShowDetails()
    Check("preview uses the actual containing sentence", w["previewText"], secondSentence)
    Check("preview translation matches second sentence", w["translation"].Value, "They should know how blood donation works and why it matters.")
    VocabGenerate(false)
    Check("passage cache avoids additional request", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+1)
    Check("cached entry keeps exact original sentence", w["rows"][2]["example"], secondSentence)
    w["request"].Value := "der Ablauf"
    VocabGenerate(true)
    WaitResult()
    Check("manual enrichment costs only one request", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+2)
    Check("manual enrichment retains both constituent rows", w["list"].GetCount(), 3)
    Check("manual result in second sentence kept", w["rows"][1]["example"], secondSentence)
    Check("old first sentence not discarded", w["rows"][2]["example"], firstSentence)
    Check("old second sentence not discarded", w["rows"][3]["example"], secondSentence)
    w["list"].Modify(0, "-Select")
    w["list"].Modify(2, "Select")
    w["list"].Modify(3, "Select Focus")
    VocabShowDetails()
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("selected notes from both sentences exported", stats["adds"], before["adds"]+2)
    Check("first sentence export confirmed", w["list"].GetText(2, 3), "Added")
    Check("second sentence export confirmed", w["list"].GetText(3, 3), "Added")
    Check("second sentence exported exactly with local emphasis", stats["fields"]["Example"],
        'Sie sollten wissen, wie eine <b data-vocab-capture="1">Blutspende</b> abläuft und warum sie wichtig ist.')
    Check("export translation matches chosen sentence", stats["fields"]["Translation"], "They should know how blood donation works and why it matters.")
    queue := VocabLoadState()["queue"]
    Check("first constituent saved exactly", queue[queue.Length-1]["entry"]["example"], firstSentence)
    Check("second constituent saved exactly", queue[queue.Length]["entry"]["example"], secondSentence)
    w["source"].Value := secondSentence
    Check("edited passage invalidates rows even if it equals a row example", VocabRowsCurrent(w), false)
    VocabInvalidateSource()
    Check("changed passage clears prior rows", w["list"].GetCount(), 0)
    Check("changed passage disables export", w["add"].Enabled, false)
    ; Semicolon-separated clauses follow the same native and cache workflow,
    ; preserving the literal clause text and translation without new punctuation.
    semiSource := "Wir warten auf den Zug; der Fahrplan hat sich geändert."
    w["source"].Value := semiSource
    w["selected"] := ""
    VocabInvalidateSource()
    before := VocabAnkiRequest(endpoint, "testStats")
    VocabGenerate(false)
    WaitResult()
    Check("semicolon response costs one request", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+1)
    Check("semicolon source yields two native results", w["list"].GetCount(), 2)
    Check("whole semicolon source stays visible", w["source"].Value, semiSource)
    Check("semicolon rows are current", VocabRowsCurrent(w), true)
    Check("left clause exactly quoted without separator", w["rows"][1]["example"], "Wir warten auf den Zug")
    Check("right clause exactly quoted with original period", w["rows"][2]["example"], "der Fahrplan hat sich geändert.")
    Check("left preview keeps both verified spans", VocabExampleHtml(w["rows"][1]),
        'Wir <b data-vocab-capture="1">warten</b> <b data-vocab-capture="1">auf den Zug</b>')
    VocabGenerate(false)
    Check("semicolon cache avoids extra requests", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+1)
    VocabSelectAll()
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("both semicolon rows exported", stats["adds"], before["adds"]+2)
    Check("right clause highlight exported", stats["fields"]["Example"],
        'der <b data-vocab-capture="1">Fahrplan</b> hat sich geändert.')
    Check("right clause translation exported", stats["fields"]["Translation"], "The timetable has changed.")
    queue := VocabLoadState()["queue"]
    Check("left exact clause persisted", queue[queue.Length-1]["entry"]["example"], "Wir warten auf den Zug")
    Check("right exact clause persisted", queue[queue.Length]["entry"]["example"], "der Fahrplan hat sich geändert.")
    w["source"].Value := w["rows"][2]["example"]
    Check("edited semicolon source is stale even if exactly a row example", VocabRowsCurrent(w), false)
    VocabInvalidateSource()
    Check("editing source invalidates semicolon results", w["list"].GetCount(), 0)
    Check("editing source disables stale export", w["add"].Enabled, false)
    w["source"].Value := semiSource
    VocabGenerate(false)
    Check("return to exact original source reuses semicolon cache", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+1)
    Check("cached left clause receipt remains confirmed", w["list"].GetText(1, 3), "Added")
    Check("cached right clause receipt remains confirmed", w["list"].GetText(2, 3), "Added")
    Check("cache reuse never adds notes", VocabAnkiRequest(endpoint, "testStats")["adds"], before["adds"]+2)
    ; Actual Windows GUI and provider callback, but entirely loopback.
    colonSource := "Was ich auch interessant finde: Beim Haustausch lernt man ein Land ganz anders kennen. Man lebt eher wie die Menschen vor Ort."
    w["source"].Value := colonSource
    w["selected"] := ""
    VocabInvalidateSource()
    before := VocabAnkiRequest(endpoint, "testStats")
    VocabGenerate(false)
    WaitResult()
    Check("colon response costs one request", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+1)
    Check("colon reply yields two valid native results", w["list"].GetCount(), 2)
    Check("partial response warning visible", InStr(w["status"].Text, "1 invalid entry skipped") > 0, true)
    Check("whole colon source stays visible", w["source"].Value, colonSource)
    Check("colon rows remain current", VocabRowsCurrent(w), true)
    Check("verbatim colon excerpt accepted", w["rows"][1]["example"], "Beim Haustausch lernt man ein Land ganz anders kennen.")
    Check("source highlight stays within excerpt", VocabExampleHtml(w["rows"][1]),
        'Beim <b data-vocab-capture="1">Haustausch</b> lernt man ein Land ganz anders kennen.')
    VocabGenerate(false)
    Check("partial cache avoids extra request", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+1)
    Check("partial cache retains rejection warning", InStr(w["status"].Text, "1 invalid entry skipped") > 0, true)
    VocabAnkiRequest(endpoint, "testSetExampleMode", Map("mode", "colon_all_invalid"))
    VocabGenerate(false, true)
    WaitResult()
    Check("all-invalid regeneration keeps valid previous rows", w["list"].GetCount(), 2)
    Check("all-invalid regeneration shows useful error", InStr(w["status"].Text, "No usable response: The AI changed the source sentence") > 0, true)
    Check("regeneration actually requested", VocabAnkiRequest(endpoint, "testStats")["ai"], before["ai"]+2)
    VocabSelectAll()
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint, "testStats")
    Check("only valid colon entries exported", stats["adds"], before["adds"]+2)
    queue := VocabLoadState()["queue"]
    Check("exact colon example persisted", queue[queue.Length-1]["entry"]["example"], "Beim Haustausch lernt man ein Land ganz anders kennen.")
    Check("second colon example persisted", queue[queue.Length]["entry"]["example"], "Man lebt eher wie die Menschen vor Ort.")
    w["gui"].Destroy()
    CheckStudyExportRouting(w,endpoint)
    FileAppend("PASS " checks " loopback vocabulary workflow checks`n", "*")
} catch as e {
    FileAppend("FAIL: " e.Message "`n" e.Stack "`n", "**")
    exitCode := 1
} finally {
    if pid
        try ProcessClose(pid)
    for _, path in [SETTINGS_FILE, DEBUG_LOG_FILE, portFile, VocabStatePath()] {
        if FileExist(path)
            try FileDelete(path)
    }
    try DirDelete(root)
}
ExitApp(exitCode)

NotifyCellDoubleClick(w, row, column) {
    ; Feed the real native ListView targeted click messages (not a synthetic
    ; callback). The control emits NM_DBLCLK with the hit-tested subitem.
    ; No global mouse injection or foreground access is required.
    list := w["list"].Hwnd
    rect := Buffer(16, 0)
    NumPut("int", 2, rect, 0), NumPut("int", column - 1, rect, 4)
    if !SendMessage(0x1038, row - 1, rect.Ptr, list)
        throw Error("No native result cell bounds.")
    x := NumGet(rect, 0, "int") + 10
    y := (NumGet(rect, 4, "int") + NumGet(rect, 12, "int")) // 2
    pos := (y << 16) | x
    PostMessage(0x201, 1, pos, list)
    PostMessage(0x202, 0, pos, list)
    PostMessage(0x203, 1, pos, list)
    PostMessage(0x202, 0, pos, list)
    Sleep(150)
}

ThrowFixtureSave() {
    throw Error("Intentional fixture persistence failure")
}

Check(name, actual, expected) {
    global checks
    if actual != expected
        throw Error(name ": expected " expected ", got " actual)
    checks++
}

WaitResult() {
    global _running, _vocabWindow
    start := A_TickCount
    while _running {
        if A_TickCount - start > 8000
            throw Error("Mock provider request timed out.")
        Sleep(25)
    }
    if _vocabWindow.Get("pending", false)
        throw Error("Structured provider failed: " _vocabWindow["status"].Text)
}

CheckStudyExportRouting(w,endpoint) {
    global _vocabState
    ; A General-profile pending entry can be explicitly added with the selected
    ; Medicine profile. An unrelated cross-language conflict must not block it.
    _vocabState := VocabNewState()
    _vocabState["deck"] := "Scratch", _vocabState["model"] := "Scratch Type"
    _vocabState["fields"] := ["Word","Meaning","Example","Translation"]
    study := VocabStudyDraft(_vocabState), study["pairs"]["English"] := "English"
    study["destinations"]["English"] := Map("deck","English deck","model","Scratch Type","fields",["Word","Meaning","Example","Translation"])
    _vocabState["study"] := study
    source := "Das Heilmittel wirkt, aber das Gift ist gefährlich."
    valid := Map("expression","Heilmittel","meaning","remedy","example",source,"translation","The remedy works, but the poison is dangerous.",
        "ranges",VocabResolveSpans(source,[Map("text","Heilmittel")]))
    conflict := Map("expression","Gift","meaning","poison","example",source,"translation",valid["translation"],
        "ranges",VocabResolveSpans(source,[Map("text","Gift")]))
    enSrc := "He gave her a Gift."
    english := Map("expression","Gift","meaning","present","example",enSrc,"translation","He gave her a present.",
        "ranges",VocabResolveSpans(enSrc,[Map("text","Gift")]))
    pendingRow := Map("entry",valid,"destination",VocabDestination(_vocabState,"German"),"status","pending")
    oldRow := Map("entry",english,"destination",VocabDestination(_vocabState,"English"),"status","added","noteId",123)
    _vocabState["queue"] := [oldRow,pendingRow]
    VocabSaveState(_vocabState)
    study["active"] := "Medicine & Nursing"
    VocabSaveState(_vocabState)
    Check("changing active profile does not silently retag pending export",VocabLoadState()["queue"][2]["destination"]["tags"].Length,1)
    VocabShow(Map("sentence",source),false,false,false)
    VocabAcceptRows(w,[conflict,valid],false,source,false,false,0,source,"German")
    VocabSelectAll()
    before := VocabAnkiRequest(endpoint,"testStats")["adds"]
    VocabAddSelectedWith(VocabAnkiRequest.Bind(endpoint))
    stats := VocabAnkiRequest(endpoint,"testStats")
    Check("conflicting Gift does not block valid Heilmittel",stats["adds"],before+1)
    Check("only valid row exported",stats["fields"]["Word"],"Heilmittel")
    Check("pending note sent with selected profile tags",VocabJson(stats["tags"]),VocabJson(["vocab-mining","medicine","nursing"]))
    saved := VocabLoadState()
    Check("retagged pending receipt was updated atomically without duplicate queue row",saved["queue"].Length,2)
    Check("retagged receipt is marked added",saved["queue"][2]["status"],"added")
    Check("retagged receipt uses current profile tags",VocabJson(saved["queue"][2]["destination"]["tags"]),VocabJson(stats["tags"]))
    Check("prior General snapshot remains untouched in memory until replacement",pendingRow["destination"]["tags"].Length,1)
    Check("previous conflicting language receipt unchanged",saved["queue"][1]["destination"]["language"],"English")
    Check("local language conflict reported",InStr(w["status"].Text,"language conflict")>0,true)
    Check("already-added result never retagged",VocabRetagPending(saved,saved["queue"][2],pendingRow["destination"])=saved["queue"][2],true)
    uncertain := saved["queue"][2].Clone(), uncertain["status"] := "uncertain"
    Check("uncertain result never retagged",VocabRetagPending(saved,uncertain,pendingRow["destination"])=uncertain,true)
}
