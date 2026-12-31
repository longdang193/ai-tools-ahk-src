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

root := A_Temp "\vocab-correction-" A_TickCount "-" DllCall("GetCurrentProcessId","uint")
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
checks := 0, pid := 0, exitCode := 0
try {
    Run('node "' A_ScriptDir '\vocabulary-capture-mock.js" "' portFile '"', , "Hide", &pid)
    start := A_TickCount
    while !FileExist(portFile) {
        if A_TickCount - start > 10000
            throw Error("Mock server failed to start.")
        Sleep(25)
    }
    endpoint := "http://127.0.0.1:" Trim(FileRead(portFile))
    FileAppend("[settings]`ndefault_mode=mode_mock`ndefault_api_key=test-only-key`nconfirm_before_send=false`nmax_retries=0`n[mode_mock]`nmodel=fixture`nendpoint=" endpoint "/v1/chat/completions`n", SETTINGS_FILE, "UTF-8-RAW")
    _vocabState := VocabNewState()
    Check("default correction off", VocabAutoCorrectEnabled(_vocabState), false)
    _vocabState.Delete("autoCorrectSource")
    _vocabState["deck"] := "Scratch", _vocabState["model"] := "Scratch Type"
    _vocabState["fields"] := ["Word", "Meaning", "Example", "Translation"]
    VocabSaveState(_vocabState)
    _vocabState := VocabLoadState()
    Check("old state correction off", VocabAutoCorrectEnabled(_vocabState), false)
    _vocabState["autoCorrectSource"] := "1"
    VocabSaveState(_vocabState)
    _vocabState := VocabLoadState()
    Check("malformed correction opt-in is off", VocabAutoCorrectEnabled(_vocabState), false)

    raw := "Das war nur 1 ihrer speziellen Freunde."
    fixed := "Das war nur einer ihrer speziellen Freunde."
    Check("narrow contextual number correction automatically safe", Parse(raw,fixed)["review"], false)
    CheckRejected("incomplete partitive cannot auto-expand", "1 ihrer", "einer ihrer")

    Check("exact text safe", Parse(raw,raw)["review"], false)
    Check("horizontal whitespace safe", Parse("Das  ist gut.", "Das ist gut.")["review"], false)
    Check("lexical changes require review", Parse("Das war nur einer ihrer speziellem Freunde.",fixed)["review"], true)
    Check("potentially meaning-changing tiny edit requires review", Parse("Das ist gut.", "Das ist Mut.")["review"], true)
    CheckRejected("changed factual number", "Sie hat 12 Freunde.", "Sie hat 13 Freunde.")
    CheckRejected("deleting contextual one is rejected", raw, "Das war nur ihrer speziellen Freunde.")
    CheckRejected("changing contextual one to two is rejected", raw, "Das war nur zwei ihrer speziellen Freunde.")
    CheckRejected("lost negation", "Das ist nicht richtig.", "Das ist richtig.")
    Check("negation is rejected even inside the edit budget", VocabCorrectionPreservesContent("Das ist nicht richtig, und wir müssen diese lange Aussage sorgfältig überprüfen.", "Das ist richtig, und wir müssen diese lange Aussage sorgfältig überprüfen.","German"), false)
    Check("sentence removal is rejected independently of negation", VocabCorrectionPreservesContent("Ja. Das war nur einer ihrer speziellen Freunde.",fixed,"German"), false)
    Check("typographic apostrophe keeps contraction polarity", VocabCorrectionPreservesContent("I don't think so.", "I don’t think so.", "English"), true)
    Check("German compound negation remains protected", VocabCorrectionPreservesContent("Das ist keinesfalls der richtige Zug.", "Das ist der richtige Zug.", "German"), false)
    CheckRejected("lost short sentence", "Nein. Das war nur einer ihrer speziellen Freunde.", fixed)
    CheckRejected("changed decimal", "Es kostet 3.14 Euro.", "Es kostet 3.15 Euro.")
    CheckRejected("lost paragraph separator", "Das ist gut.`nDas ist richtig.", "Das ist gut. Das ist richtig.")
    CheckRejected("wholesale short rewrite", "Hallo.", "Tschüss.")
    Check("tiny typo in short text may be reviewed", Parse("Gutn!", "Guten!")["review"], true)

    VocabShow(Map("sentence",raw,"selected","speziellen","verified",true), false, true, false)
    w := _vocabWindow
    VocabGenerate(false)
    WaitSettled()
    Check("off mines exact original", Stats()["lastMine"]["source"], raw)
    Check("off no proofreading request", Stats()["corrections"], 0)

    SavePreference(true)
    Check("settings persisted", VocabAutoCorrectEnabled(VocabLoadState()), true)
    Check("destination retained", VocabLoadState()["deck"], "Scratch")
    Check("toggle clears old results", w["rows"].Length, 0)
    VocabAnkiRequest(endpoint,"testSetMineMode",Map("mode","invalid"))
    VocabGenerate(false)
    WaitSettled()
    Check("proofreading before failed mining", Stats()["corrections"], 1)
    Check("mining used corrected text", Stats()["lastMine"]["source"], fixed)
    Check("failed mining did not replace original", w["source"].Value, raw)
    Check("failed mining no rows", w["rows"].Length, 0)
    VocabAnkiRequest(endpoint,"testSetMineMode",Map("mode",""))
    VocabGenerate(false)
    WaitSettled()
    Check("retry does not repeat paid proofreading", Stats()["corrections"], 1)
    Check("corrected result visible", w["rows"][1]["example"], fixed)
    Check("original retained", w["source"].Value, raw)
    Check("view corrected control available", w["correctedButton"].Visible, true)
    Check("current exact capture validates corrected suggestions", VocabRowsCurrent(w), true)
    w["request"].Value := "speziell"
    VocabGenerate(true)
    WaitSettled()
    Check("manual enrichment reuses correction", Stats()["corrections"], 1)
    Check("manual enrichment uses corrected text", Stats()["lastMine"]["source"], fixed)
    VocabGenerate(false,true)
    WaitSettled()
    Check("regenerate reuses correction", Stats()["corrections"], 1)
    VocabAddSelectedWith((action, params) => VocabAnkiRequest(endpoint,action,params))
    Check("explicit export uses corrected example", InStr(Stats()["fields"]["Example"],"einer ihrer") > 0, true)
    Check("export preserves original editor", w["source"].Value, raw)

    ambiguous := "Das war nur einer ihrer speziellem Freunde."
    VocabShow(Map("sentence",ambiguous,"selected","Freunde","verified",true), false, true, false)
    before := Stats()["ai"]
    VocabGenerate(false)
    WaitSettled(true)
    Check("ambiguous stops before enrichment", Stats()["ai"], before+1)
    Check("review is visible", IsObject(_vocabModal), true)
    VocabCorrectionReviewChoice(w,_vocabModal,w["correctionNext"],"cancel")
    Check("cancel review starts no mining", Stats()["ai"], before+1)
    Check("cancel keeps original", w["source"].Value, ambiguous)
    VocabGenerate(false)
    WaitSettled(true)
    Check("retry review has no second proofreading", Stats()["ai"], before+1)
    VocabCorrectionReviewChoice(w,_vocabModal,w["correctionNext"],"corrected")
    WaitSettled()
    Check("approved correction enriches corrected sentence", Stats()["lastMine"]["source"], fixed)
    Check("approved correction uses cached result or actual corrected row", w["rows"][1]["example"], fixed)
    Check("ambiguous review preserves original", w["source"].Value, ambiguous)

    VocabShow(Map("sentence",ambiguous,"selected","Freunde","verified",true), false, true, false)
    VocabGenerate(false)
    WaitSettled(true)
    VocabCorrectionReviewChoice(w,_vocabModal,w["correctionNext"],"original")
    WaitSettled()
    Check("use original rejects proposed correction", Stats()["lastMine"]["source"], ambiguous)
    Check("use original hides corrected control", w["correctedButton"].Visible, false)

    VocabShow(Map("sentence","Sie hat 12 Freunde.","selected","Freunde","verified",true), false, true, false)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode","wrong_number"))
    before := Stats()["ai"]
    VocabGenerate(false)
    WaitSettled()
    Check("changed number never reaches mining", Stats()["ai"], before+1)
    Check("invalid correction no results", w["rows"].Length, 0)
    Check("invalid correction explains rejection", InStr(w["status"].Text,"changed numbers") > 0, true)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode",""))
    VocabShow(Map("sentence",raw,"selected","Freunde","verified",true), false, true, false)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode","delayed"))
    before := Stats()["ai"]
    VocabGenerate(false)
    Sleep(200)
    w["source"].Value := "Ein anderes Beispiel."
    VocabInvalidateSource()
    WaitSettled()
    Check("edited source cancels continuation", Stats()["ai"], before+1)
    Check("edited source does not retain stale correction", IsObject(w["preparedSource"]), false)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode",""))
    _vocabState["autoGenerate"] := true
    before := Stats()["corrections"]
    VocabShow(Map("sentence",raw,"selected","speziellen","verified",false), false, true, false)
    Sleep(200)
    Check("unverified capture never auto-proofs", Stats()["corrections"], before)
    VocabShow(Map("sentence",raw,"selected","speziellen","verified",true), false, true, false)
    deadline := A_TickCount+5000
    while IsObject(w.Get("autoCapture","")) {
        if A_TickCount>deadline
            throw Error("Smart Mine did not consume capture")
        Sleep(20)
    }
    WaitSettled()
    Check("verified Smart Mine proofs once", Stats()["corrections"], before+1)
    Check("verified Smart Mine corrected source", w["rows"][1]["example"], fixed)
    Check("verified Smart Mine preserves original", w["source"].Value, raw)
    _vocabState["autoGenerate"] := false
    VocabShow(Map("sentence","How do I confirm the train direction?"), true, true, false)
    before := Stats()["corrections"]
    VocabGenerate(false)
    WaitSettled()
    Check("Ask remains separate", Stats()["corrections"], before)
    Check("Ask generates expressions", w["rows"].Length, 3)
    SavePreference(false)
    Check("turning off persists", VocabAutoCorrectEnabled(VocabLoadState()), false)
    FileAppend("PASS " checks " native sentence correction checks (mock provider).", "*")
} catch as e {
    FileAppend("FAIL: " e.Message " (" e.Line ") " e.Stack, "**")
    exitCode := 1
} finally {
    if IsObject(_vocabModal)
        try _vocabModal.Destroy()
    if IsObject(_vocabWindow) {
        try VocabCancelPendingAuto(_vocabWindow)
        try VocabCancelCorrectionContinuation(_vocabWindow)
        try _vocabWindow["gui"].Destroy()
    }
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
Parse(original, corrected) {
    return VocabParseCorrection(VocabJson(Map("corrected_sentence",corrected)),original,"German")
}
CheckRejected(name, original, corrected) {
    rejected := false
    try Parse(original,corrected)
    catch
        rejected := true
    Check(name,rejected,true)
}
Stats() {
    global endpoint
    return VocabAnkiRequest(endpoint,"testStats")
}
WaitSettled(review := false) {
    global _running, _vocabBusy, _vocabModal, _vocabWindow
    start := A_TickCount
    loop {
        if review && IsObject(_vocabModal)
            return
        if !review && !_running && !_vocabBusy && !_vocabWindow.Get("pending",false)
            return
        if A_TickCount-start > 10000
            throw Error("Request/review timed out: " _vocabWindow["status"].Text)
        Sleep(20)
    }
}
SavePreference(enabled) {
    global _vocabState, _vocabWindow, _vocabModal
    state := _vocabState
    g := Gui("+Owner" _vocabWindow["gui"].Hwnd, "Disposable settings test")
    target := g.AddEdit("xm w480",state["target"])
    translation := g.AddEdit("xm w480",state["translation"])
    option := VocabAddAutoCorrectOption(g,state)
    Check("checkbox reflects persisted value", option.Value, VocabAutoCorrectEnabled(state))
    option.Value := enabled
    data := Map("gui",g,"target",target,"translation",translation,"autoGenerate",VocabAddAutoGenerateOption(g,state),
        "autoCorrectSource",option,"notice",g.AddText("xm w480",""),"loaded",false)
    _vocabModal := g
    _vocabWindow["gui"].Opt("+Disabled")
    VocabSaveSettings(data,state)
    Check("settings saved and closed", IsObject(_vocabModal), false)
}
