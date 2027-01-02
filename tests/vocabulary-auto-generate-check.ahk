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

; Native controls, real VocabShow/WM_COPYDATA handlers and real asynchronous
; CallAPI path. Dedicated loopback endpoint and local state, no production
; registry, settings, browser, Anki, credentials or provider requests.
root := A_Temp "\vocab-auto-" A_TickCount "-" DllCall("GetCurrentProcessId", "uint")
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
        if A_TickCount - start > 5000
            throw Error("Mock server failed to start.")
        Sleep(25)
    }
    endpoint := "http://127.0.0.1:" Trim(FileRead(portFile))
    FileAppend("[settings]`ndefault_mode=mode_mock`ndefault_api_key=test-only-key`nconfirm_before_send=false`nmax_retries=0`n[mode_mock]`nmodel=fixture`nendpoint=" endpoint "/v1/chat/completions`n", SETTINGS_FILE, "UTF-8-RAW")
    sentence := "Obwohl ich anfangs Zweifel hatte, stellte sich die Entscheidung im Nachhinein als richtig heraus."
    source := Map("sentence", sentence, "selected", "Zweifel", "verified", true)

    ; Existing state files and malformed preferences must never implicitly opt in.
    _vocabState := VocabNewState()
    Check("new state defaults to manual", VocabAutoGenerateEnabled(_vocabState), false)
    _vocabState.Delete("autoGenerate")
    _vocabState["deck"] := "Scratch", _vocabState["model"] := "Scratch Type"
    _vocabState["fields"] := ["Word", "Meaning", "Example", "Translation"]
    VocabSaveState(_vocabState)
    _vocabState := VocabLoadState()
    Check("old state defaults to manual", VocabAutoGenerateEnabled(_vocabState), false)
    Check("old destination retained", _vocabState["deck"], "Scratch")
    _vocabState["autoGenerate"] := "1"
    VocabSaveState(_vocabState)
    _vocabState := VocabLoadState()
    Check("malformed string never opts in", VocabAutoGenerateEnabled(_vocabState), false)

    VocabShow(source, false, true, false)
    w := _vocabWindow
    Sleep(100)
    Check("global review disabled alone does not generate", Stats()["ai"], 0)
    Check("manual mode result list starts empty", w["rows"].Length, 0)
    _vocabChromeBridge := Gui("+ToolWindow", "Disposable Vocabulary Auto Test Receiver")
    Check("manual bridge capture accepted", CaptureChrome("Zweifel"), 1)
    Critical("Off")
    Sleep(100)
    Check("manual bridge mode no AI", Stats()["ai"], 0)
    Check("manual bridge anchor prefilled", w["request"].Value, "Zweifel")

    ; The actual checkbox and settings-save path persist the preference without
    ; triggering a request for the already visible capture. No Anki discovery.
    SavePreference(true)
    Check("saved preference reloads as true", VocabAutoGenerateEnabled(VocabLoadState()), true)
    Check("settings save preserves destination", VocabLoadState()["deck"], "Scratch")
    Sleep(100)
    Check("saving settings does not generate existing capture", Stats()["ai"], 0)
    IniWrite("true", SETTINGS_FILE, "settings", "confirm_before_send")
    ActivateConfigSnapshot(BuildConfigSnapshot(SETTINGS_FILE, false))
    Check("global review enabled", ParseBooleanValue(GetSetting("settings", "confirm_before_send", false), false), true)

    VocabShow(source, false, true, false)
    WaitAuto()
    Check("opt-in verified capture generates once", Stats()["ai"], 1)
    Check("auto generation populates native results", w["list"].GetCount(), 2)
    Check("exact source unchanged", w["source"].Value, sentence)
    Check("selected expression is context anchor", Stats()["lastMine"]["selected"], "Zweifel")
    Check("auto generation mines whole source, not Add expression", Stats()["lastMine"]["requested"], "")
    VocabShowWindow(w, false)
    Sleep(100)
    Check("merely showing same window does not request", Stats()["ai"], 1)
    VocabShow(source, false, true, false)
    WaitAuto()
    Check("same captured source reuses cache", Stats()["ai"], 1)
    Check("same capture restores cached rows", w["rows"].Length, 2)

    Check("bridge capture accepted", CaptureChrome("Entscheidung"), 1)
    ; Direct invocation retains Critical until we release it, just as the real
    ; message handler returns before scheduled work can run.
    Check("bridge acknowledges before provider startup", _running, false)
    Check("bridge queues one deferred action", IsObject(w.Get("autoCapture", "")), true)
    Critical("Off")
    WaitAuto()
    Check("bridge opt-in generates exactly once", Stats()["ai"], 2)
    Check("bridge auto request uses captured expression", Stats()["lastMine"]["selected"], "Entscheidung")
    Check("bridge retains Add expression prefill", w["request"].Value, "Entscheidung")
    Check("bridge sends original exact sentence", Stats()["lastMine"]["source"], sentence)
    Check("invalid bridge range rejected", CaptureChrome("Entscheidung", true), 0)
    Critical("Off")
    Sleep(100)
    Check("invalid bridge no request", Stats()["ai"], 2)
    _vocabCaptureDispatch := true
    Check("bridge refuses a capture during auto dispatch admission", CaptureChrome("Zweifel"), 2)
    Critical("Off")
    _vocabCaptureDispatch := false

    ; Replace a queued capture before timers can run; only the newest is sent.
    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    VocabShow(Map("sentence", sentence, "selected", "Nachhinein", "verified", true), false, true, false)
    Critical("Off")
    WaitAuto()
    Check("only newest queued capture generated", Stats()["ai"], 3)
    Check("newest capture is the provider context", Stats()["lastMine"]["selected"], "Nachhinein")

    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    VocabHideWindow(w)
    Critical("Off")
    Sleep(100)
    Check("hide cancels queued generation", Stats()["ai"], 3)
    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    w["source"].Value := "An unrelated draft."
    VocabInvalidateSource()
    Critical("Off")
    Sleep(100)
    Check("editing cancels auto-generation", Stats()["ai"], 3)
    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    ; Even a programmatic edit without a Change event is caught at dispatch.
    w["source"].Value := "Another draft."
    Critical("Off")
    WaitAuto()
    Check("changed input at dispatch never auto-sent", Stats()["ai"], 3)

    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "anfangs", "verified", true), false, true, false)
    VocabGenerate(false)
    Critical("Off")
    WaitAuto()
    Sleep(100)
    Check("manual Generate consumes pending auto-generation", Stats()["ai"], 4)

    Critical("On")
    VocabShow(Map("sentence", sentence, "selected", "stellte", "verified", true), false, true, false)
    _captureActive := true
    Critical("Off")
    WaitAuto()
    _captureActive := false
    Sleep(100)
    Check("busy capture skips auto-generation without retry", Stats()["ai"], 4)

    for _, blocked in [Map("sentence", sentence, "selected", "Zweifel", "verified", false),
        Map("sentence", sentence, "selected", "Zweifel", "verified", true, "blocked", true),
        Map("sentence", "   ", "selected", " ", "verified", true),
        Map("sentence", sentence, "selected", "not in source", "verified", true),
        Map("sentence", sentence, "selected", "Zweifel", "prefill", true),
        Map("sentence", sentence Format("{:04001}", 0), "selected", "Zweifel", "verified", true),
        Map()] {
        VocabShow(blocked, false, true, false)
        Sleep(50)
        Check("unverified, invalid, empty or blocked capture stays manual", Stats()["ai"], 4)
    }
    VocabShow(Map("sentence", sentence, "selected", "Zweifel", "verified", true), true, true, false)
    Sleep(100)
    Check("Ask and Mine stays manual", Stats()["ai"], 4)
    VocabShow(Map(), false, false, false)
    Sleep(100)
    Check("mode switch/draft restoration stays manual", Stats()["ai"], 4)
    VocabShow(Map("sentence", sentence, "selected", "stellte", "verified", true), false, false, false)
    Sleep(100)
    Check("restoring a source is not a new capture", Stats()["ai"], 4)

    SavePreference(false)
    Check("disabled preference persists", VocabAutoGenerateEnabled(VocabLoadState()), false)
    Check("bridge accepted after disabling", CaptureChrome("stellte"), 1)
    Critical("Off")
    Sleep(100)
    Check("disabled mode returns to manual generation", Stats()["ai"], 4)
    Check("disabled bridge preserves selected expression", w["request"].Value, "stellte")
    VocabGenerate(false)
    WaitAuto()
    Check("manual Generate still works after disabling", Stats()["ai"], 5)
    ; Settings-only editors, actual controls, and real loopback routing.
    CheckStudySettings(w,sentence)
    FileAppend("PASS " checks " native auto-generation and study profile checks (mock provider).", "*")
} catch as e {
    FileAppend("FAIL: " e.Message " (" e.Line ") " e.Stack, "**")
    exitCode := 1
} finally {
    if IsObject(_vocabWindow) {
        try VocabCancelPendingAuto(_vocabWindow)
        try _vocabWindow["gui"].Destroy()
    }
    if IsObject(_vocabChromeBridge)
        try _vocabChromeBridge.Destroy()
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

Stats() {
    global endpoint
    return VocabAnkiRequest(endpoint, "testStats")
}

WaitAuto() {
    global _running, _vocabWindow
    start := A_TickCount
    while IsObject(_vocabWindow.Get("autoCapture", "")) || _running {
        if A_TickCount - start > 8000
            throw Error("Mock provider request timed out.")
        Sleep(20)
    }
    if _vocabWindow.Get("pending", false)
        throw Error("Structured provider failed: " _vocabWindow["status"].Text)
}

CaptureChrome(expression, invalid := false) {
    global sentence, _vocabChromeBridge
    start := InStr(sentence, expression, true) - 1
    data := VocabJson(Map("type", "mine", "sentence", sentence, "expression", expression,
        "start", start, "end", start + StrLen(expression) + (invalid ? 1 : 0)))
    payload := Buffer(StrPut(data, "UTF-16") * 2, 0)
    StrPut(data, payload, "UTF-16")
    copy := Buffer(3 * A_PtrSize, 0)
    NumPut("UPtr", 0x56434D31, copy, 0)
    NumPut("UInt", payload.Size, copy, A_PtrSize)
    NumPut("Ptr", payload.Ptr, copy, 2*A_PtrSize)
    return VocabChromeCopyData(0, copy.Ptr, 0x4A, _vocabChromeBridge.Hwnd)
}

SavePreference(enabled) {
    global _vocabState, _vocabWindow, _vocabModal
    state := _vocabState
    g := Gui("+Owner" _vocabWindow["gui"].Hwnd, "Disposable settings test")
    target := g.AddEdit("xm w480", state["target"])
    translation := g.AddEdit("xm w480", state["translation"])
    option := VocabAddAutoGenerateOption(g, state)
    Check("checkbox reflects saved value", option.Value, VocabAutoGenerateEnabled(state))
    option.Value := enabled
    data := Map("gui", g, "target", target, "translation", translation,
        "autoGenerate", option, "autoCorrectSource", VocabAddAutoCorrectOption(g, state), "notice", g.AddText("xm w480", ""), "loaded", false)
    _vocabModal := g
    _vocabWindow["gui"].Opt("+Disabled")
    VocabSaveSettings(data, state)
    Check("settings saved and closed", IsObject(_vocabModal), false)
}

CheckStudySettings(w,german) {
    global _vocabState, _vocabModal
    english := "The weary traveler bade his companions farewell and set forth ere dawn."
    Check("existing installation migrates to fixed pair",VocabStudy(_vocabState)["mode"],"German")
    Check("pinned model loaded",IsObject(VocabLanguageModel()),true)
    normalized := Trim(RegExReplace(StrLower(VocabNfc(german)),"[^\p{L}\p{M}]+"," "))
    Check("German normalization is exact",normalized,"obwohl ich anfangs zweifel hatte stellte sich die entscheidung im nachhinein als richtig heraus")
    Check("whole German passage score",VocabModelClassify(VocabLanguageModel(),normalized,8),"de")
    Check("German detected offline",VocabDetectLanguageChecked(german),"German")
    Check("English detected offline",VocabDetectLanguage(english),"English")
    Check("isolated homograph abstains",VocabDetectLanguage("Gift"),"")
    Check("Japanese script identified",VocabDetectLanguage("私は日本語を勉強しています。"),"Japanese")
    Check("Korean script identified",VocabDetectLanguage("오늘 날씨가 정말 좋습니다."),"Korean")
    mixed := ""
    Loop 15
        mixed .= german " "
    mixed .= english " " english
    Check("late English suffix past 1024 characters abstains",VocabDetectLanguage(mixed),"")
    Check("oversized input abstains",VocabDetectLanguage(mixed mixed mixed),"")
    CheckMixedSentences()
    CheckCorroboratedTechnicalLanguage()
    before := Stats()["ai"]
    Check("capture language label hidden",w["language"].Visible,false)
    VocabSettings()
    parent := _vocabModal
    StudyButton(parent,"Language pairs...")
    StudyWaitModal("Vocabulary Capture · Language pairs")
    child := _vocabModal
    edits := StudyControls(child,"Edit")
    edits[1].Value := "English", edits[2].Value := "English"
    StudyButton(child,"Add / update pair")
    Sleep(100)
    ddls := StudyControls(child,"DDL")
    ddls[1].Choose(1) ; Automatic
    StudyButton(child,"Done")
    StudyWaitModal("Vocabulary Capture · Settings")
    StudyButton(parent,"Learning profiles...")
    StudyWaitModal("Vocabulary Capture · Learning profiles")
    child := _vocabModal
    StudyButton(child,"New profile")
    Sleep(100)
    edits := StudyControls(child,"Edit")
    edits[1].Value := "Clinical vocabulary", edits[2].Value := "Prioritize precise contextual meanings.", edits[3].Value := "clinical clinical"
    StudyButton(child,"Save && use")
    StudyWaitModal("Vocabulary Capture · Settings")
    StudyButton(parent,"Save")
    start := A_TickCount
    while IsObject(_vocabModal) {
        if A_TickCount-start>3000
            throw Error("Study Settings did not save.")
        Sleep(25)
    }
    _vocabState := VocabLoadState(), study := VocabStudy(_vocabState)
    Check("two pairs persisted",study["pairs"].Count,2)
    Check("English-English persisted",study["pairs"]["English"],"English")
    Check("automatic persisted",study["mode"],"Automatic")
    Check("custom profile persisted",study["active"],"Clinical vocabulary")
    Check("profile prompt persisted",study["profiles"][study["active"]]["prompt"],"Prioritize precise contextual meanings.")
    Check("profile tags deduplicated",VocabStudyTags(study["profiles"][study["active"]]).Length,2)
    Check("settings save makes no AI calls",Stats()["ai"],before)
    Check("settings change invalidates previous results",w["rows"].Length,0)
    Check("existing German mapping migrated",VocabDestination(_vocabState,"German")["deck"],"Scratch")
    hasEnglish := true
    try VocabDestination(_vocabState,"English")
    catch
        hasEnglish := false
    Check("new target never inherits old deck silently",hasEnglish,false)
    study["destinations"]["English"] := Map("deck","English deck","model","English type","fields",["Word","Meaning","Example","Translation"])
    testDest := VocabDestination(_vocabState,"English")
    Check("per-language destination",testDest["deck"],"English deck")
    Check("copied queue destination includes learning language",testDest["language"],"English")
    Check("Ask uses configured default rather than question language",VocabStudyRoute(_vocabState,english,true)["target"],"German")
    Check("image initially uses configured default",VocabStudyRoute(_vocabState,"",false,true)["target"],"German")
    Check("same-language definition guidance",InStr(VocabAskPrompt("How do I say it?","English","English",VocabFocusInstructions(study)),"same-language paraphrase")>0,true)
    Check("focus participates in cache key",VocabCacheKey(german,"","","German","English","fixture",1,false,"")!=VocabCacheKey(german,"","","German","English","fixture",1,false,VocabFocusInstructions(study)),true)
    VocabShow(Map("sentence",german,"selected","Zweifel","verified",true),false,false,false)
    VocabGenerate(false), WaitAuto()
    Check("changed profile does not reuse general cache",Stats()["ai"],before+1)
    Check("focus included in actual request",InStr(Stats()["lastPrompt"],"Prioritize precise contextual meanings.")>0,true)
    Check("German result language",w["resultLanguage"],"German")
    VocabShow(Map("sentence",english,"selected","traveler","verified",true),false,false,false)
    VocabGenerate(false), WaitAuto()
    Check("English automatically routed",w["resultLanguage"],"English")
    Check("English-English guidance on wire",InStr(Stats()["lastPrompt"],"same-language paraphrase")>0,true)
    Check("exact English source retained",w["rows"][1]["example"],english)
    Check("one extra AI request for new source",Stats()["ai"],before+2)
    VocabGenerate(false), WaitAuto()
    Check("same profile/source reuses cache",Stats()["ai"],before+2)
    ; Exact Settings screenshot regression: English wins with high coverage,
    ; but the prior uniform 0.30 score margin rejected its technical wording.
    technical := "Deleted or incomplete Anki mappings no longer block language Settings."
    VocabShow(Map("sentence",technical,"selected","mappings","verified",false),false,false,false)
    Check("manual technical capture does not send before Generate",Stats()["ai"],before+2)
    VocabGenerate(false), WaitAuto()
    Check("corroborated technical capture produces one request",Stats()["ai"],before+3)
    Check("technical screenshot text sent verbatim",Stats()["lastMine"]["source"],technical)
    Check("technical screenshot routes to English",w["resultLanguage"],"English")
    Check("technical screenshot uses English-English prompt",InStr(Stats()["lastPrompt"],"Use English for expression and example, and English for meaning and translation")>0,true)
    Check("technical screenshot keeps exact original example",w["rows"][1]["example"],technical)
    VocabGenerate(false), WaitAuto()
    afterTechnical := Stats()["ai"]
    Check("technical capture cache unchanged",afterTechnical,before+3)
    _vocabState["autoGenerate"] := true
    VocabShow(Map("sentence","Gift","selected","Gift","verified",true),false,true,false)
    WaitAuto()
    Check("ambiguous verified capture never auto-sends",Stats()["ai"],afterTechnical)
    Check("language uncertainty visible",InStr(w["status"].Text,"Language uncertain")>0,true)
    ; A verified subtitle may join sentence punctuation directly to the
    ; following English one-letter pronoun. Route detection must abstain
    ; before any auto-generation request and never rewrite captured text.
    mixedNoSpace := "Ich habe das Buch gestern gelesen.I am very tired."
    VocabShow(Map("sentence",mixedNoSpace,"selected","Buch","verified",true),false,true,false)
    WaitAuto()
    Check("one-letter mixed boundary never auto-sends",Stats()["ai"],afterTechnical)
    Check("one-letter mixed boundary retains exact original",w["source"].Value,mixedNoSpace)
    Check("one-letter mixed boundary requests fixed choice",InStr(w["status"].Text,"Language uncertain")>0,true)
    ; Weak foreign constituents previously escaped the strict sentence veto,
    ; then the relaxed half scores enabled an unsolicited request.
    for mixedTechnical, expression in Map("The selected model returns structured data in the requested language. Vielen Dank.","model",
        "Der Server hat während der Installation einen Fehler gemeldet. The server is unavailable.","Server") {
        capture := Map("sentence",mixedTechnical,"selected",expression,"verified",true)
        Check("mixed technical capture qualifies for auto-generate",VocabCanAutoGenerateSource(capture)>0,true)
        VocabShow(capture,false,true,false)
        WaitAuto()
        Check("relaxed mixed technical capture never auto-sends",Stats()["ai"],afterTechnical)
        Check("relaxed mixed capture retains exact original",w["source"].Value,mixedTechnical)
        Check("relaxed mixed capture requests fixed choice",InStr(w["status"].Text,"Language uncertain")>0,true)
    }
    study["pairs"].Delete("English")
    VocabShow(Map("sentence",english,"selected","traveler","verified",true),false,true,false)
    WaitAuto()
    Check("single enabled pair still abstains for disabled English",Stats()["ai"],afterTechnical)
    Check("confidently disabled language status distinguishes uncertainty",InStr(w["status"].Text,"Detected English is not enabled")>0,true)
    Check("corroborated text identifying disabled English also abstains",VocabStudyRoute(_vocabState,technical)["target"],"")
    Check("disabled technical route preserves detected language",VocabStudyRoute(_vocabState,technical)["detected"],"English")
    study["mode"] := "German"
    Check("explicit fixed override available",VocabStudyRoute(_vocabState,english)["target"],"German")
    _vocabState["autoGenerate"] := false
    CheckStaleMappingSettings(w)
}

CheckCorroboratedTechnicalLanguage() {
    ; Preserve high-confidence original behavior, add a corroborated path only
    ; for longer high-coverage texts, and keep unsupported profiles competing.
    profiles := VocabLanguageModel()
    technical := "Deleted or incomplete Anki mappings no longer block language Settings."
    normalized := Trim(RegExReplace(StrLower(VocabNfc(technical)),"[^\p{L}\p{M}]+"," "))
    Check("original strict whole threshold abstains screenshot",VocabModelClassify(profiles,normalized,8),"")
    for sentence in [technical,"The new configuration uses separate learning profiles for different languages.",
        "The selected model returns structured data in the requested language.","The network adapter was disconnected during installation.","The recipe requires fresh tomatoes, onions and olive oil."]
        Check("corroborated longer English passage",VocabDetectLanguage(sentence),"English")
    Check("corroborated German passage",VocabDetectLanguage("Die Bibliothek enthält historische Dokumente und Fotografien."),"German")
    Check("single technical sentence with trailing whitespace",VocabDetectLanguage(technical " `n"),"English")
    ; Short uncertain phrases and longer technical foreign sentences can be
    ; individually below the strict margin yet still pass both blended halves.
    for mixed in ["The selected model returns structured data in the requested language. Vielen Dank.",
        "Der Server hat während der Installation einen Fehler gemeldet. The server is unavailable.",
        "Die Pflegekraft versorgt die Wunde und achtet auf die Vitalzeichen. De software detecteert automatisch de taal van de invoer.",
        technical " Alles in Ordnung.", "Alles in Ordnung. " technical,
        RTrim(technical,".") "; Alles in Ordnung.", RTrim(technical,".") "`nAlles in Ordnung.",
        RTrim(technical,".") ".Alles in Ordnung."]
        Check("relaxed path abstains for multiple source segments",VocabDetectLanguage(mixed),"")
    Check("ordinary short English still detects",VocabDetectLanguage("I am very tired."),"English")
    Check("ordinary short German still detects",VocabDetectLanguage("Das ist eine gute Idee."),"German")
    ; Never pick enabled English/German merely because Norwegian, Danish or
    ; another unsupported profile scores close. Include technical loanwords.
    for sentence in ["Den nye versjonen beholder alle eksisterende innstillinger og preferanser.",
        "Den valgte modellen returnerer strukturerte data på det angitte språket.","Installer den nye versjonen og restart Anki etterpå.",
        "Du kan endre standardinnstillingene i Settings.","Slettede eller ufuldstændige indstillinger blokerer ikke længere for sproget.",
        "Anki mappings er ikke længere tilgængelige i sprogindstillingerne.","Den valda modellen returnerar strukturerade data på det begärda språket.",
        "De volgende versie behoudt alle bestaande instellingen.","Versi terbaru mempertahankan semua pengaturan dan preferensi yang ada.",
        "O modelo selecionado retorna dados estruturados no idioma solicitado.",
        "Anki Settings","Gift","Reset password","Ich habe das Buch gestern gelesen. We can talk later.",
        "The language profile is not enabled. Velg språket i innstillingene."]
        Check("unsupported, ambiguous or mixed text still abstains",VocabDetectLanguage(sentence),"")
}

CheckMixedSentences() {
    german := ["Ich habe das Buch gestern gelesen.","Die Pflegekraft versorgt die Wunde und achtet auf die Vitalzeichen.",
        "Wir gehen heute Abend gemeinsam ins Kino.","Das Wetter war gestern besonders schön.","Meine Schwester arbeitet in einem Krankenhaus.",
        "Morgen beginnt der Unterricht schon um acht Uhr.","Ich freue mich auf deinen Besuch.","Unsere Nachbarn haben einen kleinen Garten.",
        "Der Zug fährt in zehn Minuten ab.","Sie hat ihre Hausaufgaben rechtzeitig erledigt.","Wir sollten das Gespräch morgen fortsetzen.",
        "Die Kinder spielten den ganzen Nachmittag im Park."]
    english := ["We can talk later.","The weary traveler bade his companions farewell and set forth ere dawn.",
        "Please take the extra cost into account before you make up your mind.","The doctor explained the results to the patient.",
        "She found her keys in the kitchen this morning.","We should leave before the storm arrives.","He wanted to finish his work before dinner."]
    for _, de in german
        for _, en in english {
            Check("mixed sentence routing abstains DE→EN",VocabDetectLanguage(de " " en),"")
            Check("mixed sentence routing abstains EN→DE",VocabDetectLanguage(en " " de),"")
        }
    Check("missing space between mixed sentences abstains",VocabDetectLanguage(german[1] english[1]),"")
    left := "Ich habe das Buch gestern gelesen", right := "I am very tired."
    Check("German constituent independently confident",VocabDetectLanguage(left "."),"German")
    Check("English one-letter constituent independently confident",VocabDetectLanguage(right),"English")
    for mark in [".","!","?"]
        Check("missing space before I after " mark " abstains",VocabDetectLanguage(left mark right),"")
    second := "A new plan will help us tomorrow."
    Check("English A constituent independently confident",VocabDetectLanguage(second),"English")
    Check("missing space before A abstains",VocabDetectLanguage(left "." second),"")
    Check("same-language English with missing space before I stays English",VocabDetectLanguage("The weary traveler bade his companions farewell.I am very tired."),"English")
    Check("same-language English abbreviation with missing space stays English",VocabDetectLanguage("Dr.Ian explained the results to the patient. I am very tired."),"English")
    Check("same-language German pair still routes",VocabDetectLanguage(german[1] " " german[2]),"German")
    Check("same-language English pair still routes",VocabDetectLanguage(english[2] " " english[3]),"English")
}

CheckStaleMappingSettings(w) {
    global _vocabState,_vocabModal
    state := _vocabState, study := VocabStudyDraft(state), study["pairs"]["English"] := "English"
    stale := Map("deck","Scratch","model","Deleted type","fields",["Word","Meaning","Example","Translation"])
    valid := Map("deck","English deck","model","English type","fields",["Word","Meaning","Example","Translation"])
    study["destinations"]["German"] := stale, study["destinations"]["English"] := valid
    g := Gui("+Owner" w["gui"].Hwnd,"Disposable mapping catalog")
    dl := UIThemeDropDown(g,"xm w220",["German","English"])
    dl.Choose(1)
    deck := UIThemeDropDown(g,"xm w220",["Scratch","English deck"])
    model := UIThemeDropDown(g,"xm w220",["English type"])
    fields := []
    Loop 4
        fields.Push(UIThemeDropDown(g,"xm w220",[]))
    data := Map("gui",g,"studyDraft",study,"mappingLanguage",dl,"mappingTarget","German","mappingWarnings",Map(),
        "decks",["Scratch","English deck"],"models",["English type"],"fieldCatalog",Map("English type",valid["fields"]),
        "deck",deck,"model",model,"fields",fields,"notice",g.AddText("xm w420 h40",""),"studySummary",g.AddText("xm w420",""),"loaded",true,
        "autoGenerate",VocabAddAutoGenerateOption(g,state),"autoCorrectSource",VocabAddAutoCorrectOption(g,state))
    _vocabModal := g, w["gui"].Opt("+Disabled")
    g.Show()
    VocabShowMapping(data,stale)
    Check("deleted model selection unavailable",model.Text,"")
    VocabLanguageSettings(data)
    StudyWaitModal("Vocabulary Capture · Language pairs")
    StudyButton(_vocabModal,"Cancel")
    StudyWaitModal("Disposable mapping catalog")
    dl.Choose(2)
    VocabSwitchMappingLanguage(data)
    Check("stale mapping cannot block switching",data["mappingTarget"],"English")
    Check("valid second language model restored",model.Text,"English type")
    Check("valid second language field restored",fields[1].Text,"Word")
    Check("stale mapping kept",study["destinations"]["German"]["model"],"Deleted type")
    dl.Choose(1), VocabSwitchMappingLanguage(data)
    VocabSaveSettings(data,state)
    Check("stale mapping does not block saving Settings",IsObject(_vocabModal),false)
    saved := VocabStudy(VocabLoadState())
    Check("both independent pairs saved despite stale mapping",saved["pairs"].Count,2)
    Check("stale saved mapping preserved",saved["destinations"]["German"]["model"],"Deleted type")
    Check("valid second mapping preserved",saved["destinations"]["English"]["model"],"English type")
}

StudyControls(g,type) {
    result := []
    for ctrl in g
        if ctrl.Type=type
            result.Push(ctrl)
    return result
}

StudyButton(g,label) {
    for ctrl in g
        if ctrl.Type="Button" && ctrl.Text=label {
            PostMessage(0xF5,0,0,ctrl.Hwnd)
            return
        }
    throw Error("Missing Settings button: " label)
}

StudyWaitModal(title) {
    global _vocabModal
    start := A_TickCount
    while !IsObject(_vocabModal) || WinGetTitle("ahk_id " _vocabModal.Hwnd)!=title {
        if A_TickCount-start>3000
            throw Error("Settings modal did not open: " title)
        Sleep(25)
    }
}
