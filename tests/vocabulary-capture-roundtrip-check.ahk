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
    w["rows"] := []
    for _, pair in [["der Fluss", "Fluss"], ["tief", "tief"], ["das Ufer", "Ufer"]] {
        w["rows"].Push(Map("expression", pair[1], "meaning", pair[1], "example", batchSource, "translation", "The river is deep and the bank steep.",
            "ranges", VocabResolveSpans(batchSource, [Map("text", pair[2])])))
    }
    VocabRenderRows()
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
    w["gui"].Destroy()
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
