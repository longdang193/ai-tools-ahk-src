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
    exact := "In so 1 Situation, in der Du wieder Luft kriegen willst, stell es auf 4, dann geht's dir schnell wieder gut."
    exactFixed := StrReplace(exact,"so 1 Situation","so einer Situation")
    Check("exact article repair accepted for review",Parse(exact,exactFixed)["review"],true)
    Check("exact candidate preserves setting 4",Parse(exact,exactFixed)["corrected"],exactFixed)
    Check("so einem article requires review",Parse("In so 1 Fall geht das.","In so einem Fall geht das.")["review"],true)
    Check("so eine article requires review",Parse("So 1 Idee ist gut.","So eine Idee ist gut.")["review"],true)
    CheckRejected("no arbitrary 1 article conversion", "Stell es auf 1 Gerät.", "Stell es auf ein Gerät.")
    Check("a factual 1 cannot migrate into a contextual article",VocabCorrectionPreservesContent("Stell es auf 1. So gut wird die Lage.","Stell es auf. So ein Gut wird die Lage.","German"),false)
    Check("a contextual article cannot migrate into a factual 1",VocabCorrectionPreservesContent("So ein Gut. Stell es auf.","So gut. Stell es auf 1.","German"),false)
    CheckRejected("not a standalone so", "Sowieso 1 Situation.", "Sowieso eine Situation.")
    CheckRejected("do not delete contextual one",exact,StrReplace(exact,"so 1 ","so "))
    CheckRejected("changed setting 4 blocked",exact,StrReplace(exactFixed,"auf 4","auf 5"))
    CheckRejected("spelled-out setting not implicitly normalized",exact,StrReplace(exactFixed,"auf 4","auf vier"))
    CheckRejected("decimal remains factual", "So 1,5 Liter brauchen wir.","So einen Liter brauchen wir.")
    CheckRejected("multiple numbers are not article-normed", "So 12 Freunde hat er.","So einen Freund hat er.")
    CheckRejected("lost subordinate clause", "Wir fahren morgen nach Berlin, so sagt er, und treffen Freunde am Abend am Bahnhof.", "Wir fahren morgen nach Berlin und treffen Freunde am Abend am Bahnhof.")
    Check("punctuation-only comma correction reviewed",Parse("Das ist, gut.","Das ist gut.")["review"],true)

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
    WaitModal("Vocabulary Capture - Proofreading unavailable")
    Check("changed number never reaches mining before recovery", Stats()["ai"], before+1)
    Check("invalid correction no results", w["rows"].Length, 0)
    Check("invalid correction explains rejection", InStr(ModalText(_vocabModal),"changed numbers") > 0, true)
    Check("rejected correction cannot be approved", HasButton(_vocabModal,"Use corrected text"), false)
    ClickButton(_vocabModal,"Use original text"),WaitSettled()
    Check("explicit original recovery mines unchanged facts",Stats()["lastMine"]["source"],"Sie hat 12 Freunde.")
    Check("recovered result shown",w["rows"][1]["example"],"Sie hat 12 Freunde.")
    Check("recovery disclosure in status",InStr(w["status"].Text,"proofreading skipped")>0,true)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode",""))

    ; Exact user sentence uses the manually requested expression, not a
    ; regenerated or invented replacement, and all factual numbers stay intact.
    VocabShow(Map("sentence",exact,"selected","kriegen","prefill",true,"verified",true),false,true,false)
    before:=Stats()["ai"], correctionsBefore:=Stats()["corrections"]
    Check("exact expression prefilled",w["request"].Value,"kriegen")
    VocabGenerate(true),WaitModal("Vocabulary Capture - Review sentence correction")
    Check("review before exact sentence mining",Stats()["ai"],before+1)
    Check("candidate shown with exact setting preserved",InStr(ModalText(_vocabModal),exactFixed)>0,true)
    ClickButton(_vocabModal,"Use corrected text"),WaitSettled()
    Check("exact proposal mined after review",Stats()["lastMine"]["source"],exactFixed)
    Check("manual expression retained",Stats()["lastMine"]["requested"],"kriegen")
    Check("manual entry returned",w["rows"][1]["expression"],"kriegen")
    Check("exact original still editable",w["source"].Value,exact)
    VocabGenerate(true,true),WaitSettled()
    Check("approved article correction not repeated",Stats()["corrections"],correctionsBefore+1)

    VocabShow(Map("sentence",exact,"selected","kriegen","prefill",true,"verified",true),false,true,false)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode","wrong_setting_number"))
    before:=Stats()["ai"], correctionsBefore:=Stats()["corrections"]
    VocabGenerate(true),WaitModal("Vocabulary Capture - Proofreading unavailable")
    Check("setting change blocked before mine",Stats()["ai"],before+1)
    Check("unsafe setting correction not shown as acceptable",HasButton(_vocabModal,"Use corrected text"),false)
    Check("all safe recovery actions shown",HasButton(_vocabModal,"Use original text") && HasButton(_vocabModal,"Edit original") && HasButton(_vocabModal,"Retry proofreading"),true)
    ClickButton(_vocabModal,"Use original text"),WaitSettled()
    Check("fallback uses exact original including 4",Stats()["lastMine"]["source"],exact)
    Check("fallback manual expression retained",Stats()["lastMine"]["requested"],"kriegen")
    Check("fallback example unchanged",w["rows"][1]["example"],exact)
    VocabGenerate(true,true),WaitSettled()
    Check("original decision reused even on regeneration",Stats()["corrections"],correctionsBefore+1)

    ; Full underlying error is accessible in a selectable native multiline
    ; control. The status details button is kept beside the existing status
    ; line at compact, normal, and large window widths.
    for dims in [[640,585],[710,730],[900,820]] {
        VocabApplyLayout(w,dims[1],dims[2])
        w["statusDetails"].GetPos(&bx,&by,&bw,&bh)
        w["status"].GetPos(&sx,&sy,&sw,&sh)
        w["list"].GetPos(,&ly)
        Check("status details fits " dims[1],bx+bw<=dims[1] && by+bh<=ly && bx>=sx+sw,true)
    }
    ; Native GDI measures the chosen font at common DPI scales independently
    ; of this runner's actual monitor, without changing user display settings.
    for dpi in [96,120,144,192] {
        labelRect:=FontMeasurement("Details...",dpi,72,false)
        Check("details label fits scaled button " dpi,labelRect[1]<=Round(72*dpi/96),true)
        reasonRect:=FontMeasurement("The AI proposed changed numbers, negation, or missing sentence boundaries. Edit the original or turn off auto-fix.",dpi,520,true)
        Check("normal full error fits scaled detail editor " dpi,reasonRect[2]<=Round(148*dpi/96),true)
    }
    w["status"].Text:="A deliberately long diagnostic status: The AI proposed changed numbers, negation, or missing sentence boundaries. Edit the original or turn off auto-fix. This last phrase must remain accessible."
    ClickControl(w["statusDetails"]),WaitModal("Vocabulary Capture - Status details")
    Check("details exposes complete status",InStr(ModalText(_vocabModal),"This last phrase must remain accessible.")>0,true)
    Check("details retains original proofreading failure",InStr(ModalText(_vocabModal),"The AI proposed changed numbers.")>0,true)
    Check("details is selectable read-only wrapping",ModalHasReadOnlyEdit(_vocabModal),true)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode",""))
    ClickButton(_vocabModal,"Retry proofreading"),WaitModal("Vocabulary Capture - Review sentence correction")
    Check("explicit details retry performs exactly one proofreading",Stats()["corrections"],correctionsBefore+2)
    ClickButton(_vocabModal,"Use corrected text"),WaitSettled()
    Check("explicit retry repairs original and keeps 4",Stats()["lastMine"]["source"],exactFixed)

    ; Transport failures and malformed provider content never launch a second
    ; request until the user picks a recovery action. A cancelled review is
    ; reusable without repeating the paid proofreading request.
    for mode in ["http_error","invalid_json","invalid_structure","bad_inner","truncated"] {
        VocabShow(Map("sentence",exact,"selected","kriegen","prefill",true,"verified",true),false,true,false)
        VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode",mode))
        before:=Stats()["ai"], correctionsBefore:=Stats()["corrections"]
        VocabGenerate(true,true),WaitModal("Vocabulary Capture - Proofreading unavailable")
        Check("provider failure stops until choice " mode,Stats()["ai"],before+1)
        Check("provider failure has visible explanation " mode,StrLen(w["preparedSource"]["failure"])>0,true)
        if mode="http_error"
            Check("HTTP status preserved",InStr(ModalText(_vocabModal),"503")>0,true)
        ClickButton(_vocabModal,"Cancel"),WaitSettled()
        Check("cancel failure sends no mine " mode,Stats()["ai"],before+1)
        VocabGenerate(true,true),WaitModal("Vocabulary Capture - Proofreading unavailable")
        Check("reopen failure not reproofed " mode,Stats()["corrections"],correctionsBefore+1)
        ClickButton(_vocabModal,"Use original text"),WaitSettled()
        Check("original recovery after provider failure " mode,Stats()["lastMine"]["source"],exact)
    }
    VocabAnkiRequest(endpoint,"testSetMineMode",Map("mode","http_error"))
    correctionsBefore:=Stats()["corrections"]
    VocabGenerate(true,true),WaitSettled()
    Check("mining failure status retained",InStr(w["status"].Text,"503")>0,true)
    Check("mining failure retained original decision",w["preparedSource"]["corrected"],exact)
    VocabAnkiRequest(endpoint,"testSetMineMode",Map("mode",""))
    VocabGenerate(true,true),WaitSettled()
    Check("retry mining does not repeat failed proofreading",Stats()["corrections"],correctionsBefore)
    Check("retry mining recovers exact source",w["rows"][1]["example"],exact)

    ; Direct retry in recovery uses original job intent and no new capture.
    VocabShow(Map("sentence",exact,"selected","kriegen","prefill",true,"verified",true),false,true,false)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode","wrong_setting_number"))
    before:=Stats()["ai"]
    VocabGenerate(true,true),WaitModal("Vocabulary Capture - Proofreading unavailable")
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode",""))
    ClickButton(_vocabModal,"Retry proofreading"),WaitModal("Vocabulary Capture - Review sentence correction")
    Check("direct retry only performs one extra correction",Stats()["ai"],before+2)
    ClickButton(_vocabModal,"Use corrected text"),WaitSettled()
    Check("direct retry retains requested expression",Stats()["lastMine"]["requested"],"kriegen")

    ; Editing does not auto-submit, and the changed text invalidates recovery.
    VocabShow(Map("sentence",exact,"selected","kriegen","prefill",true,"verified",true),false,true,false)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode","wrong_setting_number"))
    before:=Stats()["ai"]
    VocabGenerate(true,true),WaitModal("Vocabulary Capture - Proofreading unavailable")
    ClickButton(_vocabModal,"Edit original"),WaitSettled()
    Check("edit recovery does not submit",Stats()["ai"],before+1)
    w["source"].Value:=exactFixed,VocabInvalidateSource()
    Check("manual edit discards stale failure",IsObject(w["preparedSource"]),false)
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode",""))
    VocabGenerate(true,true),WaitSettled()
    Check("edited source mined exactly",Stats()["lastMine"]["source"],exactFixed)

    ; Configuration failure is recovered without an unrelated MsgBox or
    ; request to the server. Source changes during late failures are ignored.
    VocabShow(Map("sentence",exact,"selected","kriegen","prefill",true,"verified",true),false,true,false)
    IniWrite("default_api_key",SETTINGS_FILE,"settings","default_api_key"),ReloadSettingsCache()
    before:=Stats()["ai"]
    VocabGenerate(true,true),WaitModal("Vocabulary Capture - Proofreading unavailable")
    Check("missing key causes no AI call",Stats()["ai"],before)
    Check("missing key precise reason",InStr(ModalText(_vocabModal),"API key")>0,true)
    ClickButton(_vocabModal,"Cancel"),WaitSettled()
    IniWrite("test-only-key",SETTINGS_FILE,"settings","default_api_key"),ReloadSettingsCache()
    VocabAnkiRequest(endpoint,"testSetCorrectionMode",Map("mode","delayed_http_error"))
    before:=Stats()["ai"]
    VocabGenerate(true,true),Sleep(150)
    w["source"].Value:="Ein anderer Text.",VocabInvalidateSource()
    WaitSettled()
    Check("late failed request does not reopen stale review",IsObject(_vocabModal),false)
    Check("late failure no stale prepared source",IsObject(w["preparedSource"]),false)
    Check("late failure no mining",Stats()["ai"],before+1)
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


WaitModal(title) {
    global _running,_vocabModal,_vocabWindow
    start:=A_TickCount
    loop {
        if !_running && IsObject(_vocabModal) && WinGetTitle("ahk_id " _vocabModal.Hwnd)=title
            return
        if A_TickCount-start>10000
            throw Error("Modal timed out: " title " - " _vocabWindow["status"].Text)
        Sleep(20)
    }
}
HasButton(g,label) {
    for control in g {
        if control.Type="Button" && control.Text=label
            return true
    }
    return false
}
ClickButton(g,label) {
    for control in g {
        if control.Type="Button" && control.Text=label {
            ClickControl(control)
            return
        }
    }
    throw Error("Missing native button: " label)
}
ClickControl(control) => PostMessage(0xF5,0,0,control.Hwnd)
ModalText(g) {
    text:=""
    for control in g {
        if control.Type="Edit" || control.Type="Text"
            text .= control.Text "`n"
    }
    return text
}
ModalHasReadOnlyEdit(g) {
    for control in g {
        if control.Type="Edit" {
            style:=WinGetStyle("ahk_id " control.Hwnd)
            if (style&0x800) && (style&0x4) && (style&0x200000) && !(style&0x100000)
                return true
        }
    }
    return false
}


FontMeasurement(text,dpi,logicalWidth,wrap) {
    ; Segoe UI 10pt is the window's actual font. Use a memory DC to test
    ; common 100%, 125%, 150%, and 200% render metrics without global changes.
    dc:=DllCall("CreateCompatibleDC","ptr",0,"ptr")
    font:=DllCall("CreateFontW","int",-Round(10*dpi/72),"int",0,"int",0,"int",0,"int",400,"uint",0,"uint",0,"uint",0,"uint",1,"uint",0,"uint",0,"uint",0,"uint",0,"str","Segoe UI","ptr")
    old:=DllCall("SelectObject","ptr",dc,"ptr",font,"ptr"), rect:=Buffer(16,0)
    NumPut("int",Round(logicalWidth*dpi/96),rect,8)
    try {
        DllCall("DrawTextW","ptr",dc,"str",text,"int",-1,"ptr",rect,"uint",wrap?0x410:0x420)
        return [NumGet(rect,8,"int"),NumGet(rect,12,"int")]
    } finally {
        DllCall("SelectObject","ptr",dc,"ptr",old)
        DllCall("DeleteObject","ptr",font)
        DllCall("DeleteDC","ptr",dc)
    }
}
