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

; Synthetic bounded queue and native preview. No settings, network or Anki.
; Manual timing fixture: compare medians with the previous revision on the
; same computer. No wall-clock thresholds are enforced in CI.
try {
    state := VocabNewState()
    dest := Map("deck", "Scratch", "model", "Fixture", "fields", ["Word", "Meaning", "Example", "Translation"])
    repeatText := "Although doubts remained initially, the decision later proved right. "
    longText := ""
    Loop 7
        longText .= repeatText
    Loop 500 {
        entry := Map("expression", "term " A_Index, "meaning", "meaning " A_Index, "example", "Example " A_Index ". " longText, "translation", longText, "ranges", [])
        state["queue"].Push(Map("entry", entry, "destination", dest, "status", "added"))
    }
    queries := []
    Loop 12 {
        ; Alternate last-page identity match and not-found variant.
        original := state["queue"][500 - A_Index + 1]["entry"]
        query := original.Clone()
        if Mod(A_Index, 2) = 0
            query["example"] .= " new"
        queries.Push(query)
    }
    queryTimes := []
    Loop 5 {
        found := 0
        start := QpcMs()
        for _, query in queries
            found += IsObject(VocabFindQueueRow(state, query, dest))
        queryTimes.Push(QpcMs() - start)
        if found != 6
            throw Error("Queue fixture identity mismatch.")
    }
    w := VocabBuildWindow()
    _vocabWindow := w
    sentence := "Obwohl ich anfangs Zweifel hatte, stellte sich die Entscheidung nach vielen langen Gesprächen im Nachhinein als richtig heraus."
    w["source"].Value := sentence
    w["rows"] := [Map("expression", "sich herausstellen", "meaning", "to turn out", "example", sentence, "translation", "Although I initially had doubts, the decision turned out to be correct after many long discussions.", "ranges", VocabResolveSpans(sentence, [Map("text", "stellte"), Map("text", "sich"), Map("text", "heraus")]))]
    VocabRenderRows()
    previewTimes := []
    Loop 5 {
        start := QpcMs()
        Loop 500
            VocabShowDetails()
        previewTimes.Push(QpcMs() - start)
    }
    FileAppend("Queue 12 lookups / 500 rows (5 runs): " JoinArray(queryTimes, ", ") " ms`n", "*")
    FileAppend("Native preview 500 identical refreshes (5 runs): " JoinArray(previewTimes, ", ") " ms`n", "*")
    w["gui"].Destroy()
} catch Error as err {
    FileAppend(err.Message "`n" err.Stack "`n", "**")
    ExitApp 1
}
ExitApp 0

QpcMs() {
    static freq := 0
    if !freq
        DllCall("QueryPerformanceFrequency", "Int64*", &freq)
    DllCall("QueryPerformanceCounter", "Int64*", &tick := 0)
    return 1000.0 * tick / freq
}
