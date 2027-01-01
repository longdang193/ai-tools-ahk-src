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

SETTINGS_FILE := A_Temp "\ahk-vocab-test-" A_TickCount ".ini"
stateFile := SETTINGS_FILE ".json"
DEBUG_LOG_FILE := SETTINGS_FILE ".log"
DEFAULT_MAX_TOKENS := 1000
DEFAULT_TEMPERATURE := 0.7
DEFAULT_TOP_P := 1.0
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
exitCode := 0
try {
    FileAppend("[settings]`ndefault_mode=mode_mock`nmenu_hotkey=^+k`n[mode_mock]`nmodel=mock`nendpoint=http://127.0.0.1:1/v1/chat/completions`n[popup_menu]`n", SETTINGS_FILE, "UTF-8")
    snapshot := BuildConfigSnapshot(SETTINGS_FILE)
    Check("default hotkey", snapshot["hotkeys"]["mine_hotkey"], "^!m")
    Check("default Ask shortcut", snapshot["hotkeys"]["ask_hotkey"], "^!+m")
    CheckAskShortcutConfig(SETTINGS_FILE ".ask.ini")
    Check("default cancel shortcut", snapshot["hotkeys"]["cancel_hotkey"], "^!Escape")
    Check("idle cancellation disabled", CanCancelActiveRequest(), false)
    Check("human-readable cancel shortcut", FormatCancellationHotkey("^!Escape"), "Ctrl+Alt+Esc")
    Check("normalized Escape alias", NormalizeMineHotkey("!^Esc"), NormalizeMineHotkey("^!Escape"))
    FileAppend("`n[settings]`nhotkey_1=!^m`nhotkey_1_prompt=prompt_test`n[prompt_test]`nprompt=test`n", SETTINGS_FILE, "UTF-8")
    Check("preserve existing alias shortcut", BuildConfigSnapshot(SETTINGS_FILE)["hotkeys"]["mine_hotkey"], "")
    FileAppend("[settings]" Chr(10) "hotkey_2=!^Esc" Chr(10), SETTINGS_FILE, "UTF-8")
    Check("cancel shortcut preserves existing alias", BuildConfigSnapshot(SETTINGS_FILE)["hotkeys"]["cancel_hotkey"], "")
    sentence := "Obwohl ich anfangs Zweifel hatte, stellte sich die Entscheidung im Nachhinein als richtig heraus."
    capture := VocabSentenceAt("Vorher. Obwohl ich anfangs ", "Zweifel", " hatte, stellte sich die Entscheidung im Nachhinein als richtig heraus. Danach.", true, true)
    Check("recover exact sentence", capture["sentence"], sentence)
    Check("verified context", capture["verified"], true)
    Check("fragment not verified", VocabSentenceAt("fangs ", "Zweifel", " hatte", false, false)["verified"], false)
    Check("abbreviation", VocabSentenceAt("Dr. Anna hat ", "Zweifel", " daran. Ende.", true, true)["sentence"], "Dr. Anna hat Zweifel daran.")
    Check("selected occurrence", VocabSentenceAt("Zweifel bleiben. Er hat ", "Zweifel", " daran.", true, true)["sentence"], "Er hat Zweifel daran.")
    Check("isolated selection", VocabLooksComplete("gut"), false)
    Check("multi-sentence selection requires review", VocabSentenceAt("", "First sentence. Second sentence.", "", true, true)["verified"], false)
    Check("case-sensitive literal", VocabExactOccurrence("Vorfall Vorfälle", "Vorfall", 2), 0)

    raw := Map("entries", [
        Map("expression", "Zweifel haben", "meaning", "to have doubts", "example", sentence, "translation", "Although I initially had doubts.", "source_spans", [Map("text", "Zweifel hatte", "occurrence", 1)]),
        Map("expression", "sich herausstellen", "meaning", "to turn out", "example", sentence, "translation", "It turned out.", "source_spans", [Map("text", "stellte"), Map("text", "sich"), Map("text", "heraus")])
    ])
    rows := VocabParseReply(VocabJson(raw), sentence)
    Check("2 entries", rows.Length, 2)
    generatedRaw := Map("expression", "Zweifel haben", "meaning", "untrusted replacement",
        "example", "Ich hatte Zweifel an dem Plan.", "translation", "I had doubts about the plan.",
        "source_spans", [Map("text", "hatte"), Map("text", "Zweifel")])
    generated := VocabParseNewExample(VocabJson(generatedRaw), rows[1])
    Check("alternative retains expression", generated["expression"], rows[1]["expression"])
    Check("alternative retains original meaning", generated["meaning"], rows[1]["meaning"])
    Check("alternative generated translation", generated["translation"], generatedRaw["translation"])
    Check("alternative highlights actual inflected words", VocabExampleHtml(generated), 'Ich <b data-vocab-capture="1">hatte</b> <b data-vocab-capture="1">Zweifel</b> an dem Plan.')
    ExpectError("reject repeated alternative", (*) => VocabParseNewExample(VocabJson(generatedRaw), rows[1], generated["example"]))
    badExample := generatedRaw.Clone()
    badExample["expression"] := "unrelated"
    ExpectError("reject changed lexical expression", (*) => VocabParseNewExample(VocabJson(badExample), rows[1]))
    badExample := generatedRaw.Clone()
    badExample["source_spans"] := [Map("text", "not present")]
    ExpectError("reject unverified alternative spans", (*) => VocabParseNewExample(VocabJson(badExample), rows[1]))
    badExample := generatedRaw.Clone()
    badExample["example"] := sentence "!"
    ExpectError("reject punctuation-only variant", (*) => VocabParseNewExample(VocabJson(badExample), rows[1]))
    alternativePrompt := VocabNewExamplePrompt(rows[1], sentence, "German", "Vietnamese")
    ; A unique exact expression is independently verifiable even when the
    ; provider gives empty, malformed, or partial source_spans.
    modal := Map("expression", "sollten reichen", "meaning", "should be enough",
        "example", "Ich würde sagen, ungefähr zwei Stunden sollten reichen.",
        "translation", "I would say about two hours should be enough.")
    modalRaw := Map("expression", modal["expression"], "example", "Zwei Decken sollten reichen.",
        "translation", "Two blankets should be enough.")
    modalHtml := 'Zwei Decken <b data-vocab-capture="1">sollten reichen</b>.'
    Check("highlight recovered with absent spans", VocabExampleHtml(VocabParseNewExample(VocabJson(modalRaw), modal)), modalHtml)
    for _, spans in [[], "invalid", [Map("text", "sollte reichen")], [Map("text", "Sollten reichen")],
        [Map("text", "sollten reichen", "occurrence", 2)], [Map("text", "reichen")], [Map("text", "Decken")]] {
        modalRaw["source_spans"] := spans
        Check("exact phrase preferred over malformed or partial spans " A_Index,
            VocabExampleHtml(VocabParseNewExample(VocabJson(modalRaw), modal)), modalHtml)
    }
    modalRaw["example"] := "Sollten reichen, sagtest du; zwei Decken sollten reichen."
    modalRaw["source_spans"] := []
    ExpectError("ambiguous phrase cannot be inferred", (*) => VocabParseNewExample(VocabJson(modalRaw), modal))
    modalRaw["source_spans"] := [Map("text", "sollten reichen", "occurrence", 1)]
    Check("explicit verified spans disambiguate repeated phrase", VocabExampleHtml(VocabParseNewExample(VocabJson(modalRaw), modal)),
        'Sollten reichen, sagtest du; zwei Decken <b data-vocab-capture="1">sollten reichen</b>.')
    modalRaw["source_spans"] := [Map("text", "sollten reichen", "occurrence", 2)]
    ExpectError("invalid explicit highlight does not guess among repeated phrases", (*) => VocabParseNewExample(VocabJson(modalRaw), modal))
    modalRaw["example"] := "Für den Ausflug sollten zwei Flaschen Wasser reichen."
    modalRaw["source_spans"] := [Map("text", "sollten"), Map("text", "reichen")]
    Check("separated modal spans preserved", VocabExampleHtml(VocabParseNewExample(VocabJson(modalRaw), modal)),
        'Für den Ausflug <b data-vocab-capture="1">sollten</b> zwei Flaschen Wasser <b data-vocab-capture="1">reichen</b>.')
    modalRaw["source_spans"] := [Map("text", "sollten reichen")]
    ExpectError("noncontiguous phrase without valid spans still rejected", (*) => VocabParseNewExample(VocabJson(modalRaw), modal))
    modalRaw["example"] := "Eine Stunde sollte reichen."
    modalRaw["source_spans"] := [Map("text", "sollte reichen")]
    Check("inflected modal span preserved", VocabExampleHtml(VocabParseNewExample(VocabJson(modalRaw), modal)),
        'Eine Stunde <b data-vocab-capture="1">sollte reichen</b>.')
    modalRaw["source_spans"] := []
    ExpectError("inflected phrase without verified spans still rejected", (*) => VocabParseNewExample(VocabJson(modalRaw), modal))
    Check("one-entry alternative prompt uses both languages", InStr(alternativePrompt, "German for the example and Vietnamese") > 0, true)
    Check("alternative prompt includes exact expression and context", InStr(alternativePrompt, '"expression":"Zweifel haben"') > 0 && InStr(alternativePrompt, '"context"') > 0, true)
    Check("inflected phrase", VocabExampleHtml(rows[1]), StrReplace(sentence, "Zweifel hatte", '<b data-vocab-capture="1">Zweifel hatte</b>'))
    Check("split phrase", rows[2]["ranges"].Length, 3)
    Check("split phrase final particle", InStr(VocabExampleHtml(rows[2]), '<b data-vocab-capture="1">heraus</b>') > 0, true)
    Check("ambiguous token omitted", VocabResolveSpans("gut gut", [Map("text", "gut")]).Length, 0)
    Check("validate repeated token ordinal", VocabResolveSpans("gut gut", [Map("text", "gut", "occurrence", 2)])[1]["start"], 5)
    Check("substring not a word", VocabResolveSpans("Vorfall", [Map("text", "fall")]).Length, 0)
    Check("unsafe markup escaped", VocabExampleHtml(Map("example", "<a>& gut", "ranges", [Map("start", 6, "length", 3)])), '&lt;a&gt;&amp; <b data-vocab-capture="1">gut</b>')
    Check("literal boolean strings", VocabJson(["true", "false"]), '["true","false"]')
    unicodeFixture := "Gefährt – tiếng Việt 日本語 " Chr(0x1F600)
    Check("explicit UTF-8 bytes round trip multilingual text", VocabReadUtf8Body(VocabUtf8Body(unicodeFixture)), unicodeFixture)
    raw["entries"][1]["example"] := "Wrong sentence."
    Check("changed sentence skips only invalid row", VocabParseReply(VocabJson(raw), sentence, false, &rejected).Length, 1)
    Check("changed sentence counts invalid row", rejected, 1)
    ExpectError("all changed sentences rejected", (*) => VocabParseReply(VocabJson(Map("entries", [raw["entries"][1]])), sentence))
    raw["entries"][1]["example"] := sentence
    ; Reproduce the user's two-sentence example, with distinct source-local examples.
    firstSentence := "Ich denke, die Leute sollten besser informiert werden."
    secondSentence := "Sie sollten wissen, wie eine Blutspende abläuft und warum sie wichtig ist."
    passage := firstSentence " " secondSentence
    multiRaw := Map("entries", [
        Map("expression", "informiert werden", "meaning", "be informed", "example", firstSentence,
            "translation", "I think people should be better informed.", "source_spans", [Map("text", "informiert werden")]),
        Map("expression", "die Blutspende", "meaning", "blood donation", "example", secondSentence,
            "translation", "They should know how blood donation works and why it matters.", "source_spans", [Map("text", "Blutspende")])])
    passageRows := VocabParseReply(VocabJson(multiRaw), passage)
    Check("multi-sentence source retains both entries", passageRows.Length, 2)
    Check("first source constituent is exact", passageRows[1]["example"], firstSentence)
    Check("second source constituent is exact", passageRows[2]["example"], secondSentence)
    Check("second sentence span is local, not passage offset", VocabExampleHtml(passageRows[2]),
        'Sie sollten wissen, wie eine <b data-vocab-capture="1">Blutspende</b> abläuft und warum sie wichtig ist.')
    Check("second sentence faithful translation retained", passageRows[2]["translation"], multiRaw["entries"][2]["translation"])
    Check("whole passage remains valid", VocabSourceExampleMatches(passage, passage), true)
    Check("three-sentence contiguous excerpt is valid", VocabSourceExampleMatches("Das ist wichtig. " passage, passage), true)
    Check("paragraph break retains source-local sentence", VocabSourceExampleMatches(firstSentence "`r`n`r`n" secondSentence, secondSentence), true)
    Check("repeated constituent sentence remains exact", VocabSourceExampleMatches(passage " " secondSentence, secondSentence), true)
    Check("single sentence without punctuation stays valid", VocabSourceExampleMatches("Artensterben", "Artensterben"), true)
    Check("one-word turn can be a whole source sentence", VocabSourceExampleMatches("Wirklich? Ja!", "Ja!"), true)
    Check("user-reviewed source end does not require added punctuation", VocabSourceExampleMatches("Das ist wichtig. Danach geht sie", "Danach geht sie"), true)
    Check("empty excerpt not accepted", VocabSourceExampleMatches(passage, ""), false)
    Check("no clipping sentence beginnings", VocabSourceExampleMatches(passage, "die Leute sollten besser informiert werden."), false)
    Check("no clipping sentence tails", VocabSourceExampleMatches(passage, "Ich denke, die Leute sollten besser"), false)
    Check("no changed case", VocabSourceExampleMatches(passage, StrLower(secondSentence)), false)
    Check("no changed punctuation", VocabSourceExampleMatches(passage, firstSentence "?"), false)
    Check("no noncontiguous source excerpts", VocabSourceExampleMatches(firstSentence " Other text. " secondSentence, passage), false)
    Check("do not split German abbreviation", VocabSourceExampleMatches("Dr. Anna hat Zweifel. Danach geht sie.", "Anna hat Zweifel."), false)
    Check("actual sentence after abbreviation accepted", VocabSourceExampleMatches("Dr. Anna hat Zweifel. Danach geht sie.", "Danach geht sie."), true)
    multiRaw["entries"][2]["example"] := "Sie sollten wissen, warum Blutspenden wichtig sind."
    surviving := VocabParseReply(VocabJson(multiRaw), passage, false, &rejected)
    Check("changed example in mixed reply omitted", surviving.Length, 1)
    Check("valid example survives invalid row", surviving[1]["example"], firstSentence)
    Check("mixed reply reports invalid entry", rejected, 1)
    passagePrompt := VocabPrompt(passage, "German", "English")
    Check("prompt permits exact constituent sentences", InStr(passagePrompt, "exact contiguous excerpt") > 0, true)
    Check("prompt requests local translation and spans", InStr(passagePrompt, "Translate exactly the chosen example") > 0 && InStr(passagePrompt, "relative to that example") > 0, true)
    ; All returned examples must still be exact source quotes. The complete
    ; semicolon sentence, either clause and its original punctuation are valid.
    semiSource := "This is A; This is B"
    semiRaw := Map("entries", [
        Map("expression", "This is A", "meaning", "fixture A", "example", "This is A;",
            "translation", "Fixture A.", "source_spans", [Map("text", "This is A")]),
        Map("expression", "This is B", "meaning", "fixture B", "example", "This is B",
            "translation", "Fixture B.", "source_spans", [Map("text", "This is B")])])
    Check("entire semicolon source accepted", VocabSourceExampleMatches(semiSource, semiSource), true)
    semiRows := VocabParseReply(VocabJson(semiRaw), semiSource)
    Check("both exact semicolon clauses accepted", semiRows.Length, 2)
    Check("left semicolon retained in exact example", semiRows[1]["example"], "This is A;")
    Check("right clause retains exact source", semiRows[2]["example"], "This is B")
    Check("left highlight uses local text", VocabExampleHtml(semiRows[1]), '<b data-vocab-capture="1">This is A</b>;')
    Check("right highlight uses local text", VocabExampleHtml(semiRows[2]), '<b data-vocab-capture="1">This is B</b>')
    semiRaw["entries"][1]["example"] := "This is A"
    Check("left clause need not include separator", VocabParseReply(VocabJson(semiRaw), semiSource)[1]["example"], "This is A")
    for _, altered in ["This is A.", "This is A, This is B", "this is A", "is A", "This is B.", "This is B; This is A"]
        Check("changed or clipped semicolon excerpt rejected " A_Index, VocabSourceExampleMatches(semiSource, altered), false)
    semiRaw["entries"][1]["example"] := "This is A."
    surviving := VocabParseReply(VocabJson(semiRaw), semiSource, false, &rejected)
    Check("invented punctuation omitted from mixed reply", surviving.Length, 1)
    Check("valid second semicolon example retained", surviving[1]["example"], "This is B")
    Check("mixed semicolon rejection count", rejected, 1)
    longSemi := "This is an apple; this is a banana; this is a cherry."
    Check("adjacent semicolon clauses accepted", VocabSourceExampleMatches(longSemi, "This is an apple; this is a banana"), true)
    Check("end semicolon can stay", VocabSourceExampleMatches(longSemi, "this is a banana;"), true)
    Check("final clause keeps original period", VocabSourceExampleMatches(longSemi, "this is a cherry."), true)
    Check("cannot remove actual ending period", VocabSourceExampleMatches(longSemi, "this is a cherry"), false)
    Check("nonadjacent clauses rejected", VocabSourceExampleMatches(longSemi, "This is an apple; this is a cherry."), false)
    Check("comma is not a new clause boundary", VocabSourceExampleMatches("This is an apple, and this is a banana.", "This is an apple"), false)
    Check("natural period-delimited sentence still accepted", VocabSourceExampleMatches("This is an apple. This is a banana.", "This is an apple."), true)
    Check("natural second sentence still accepted", VocabSourceExampleMatches("This is an apple. This is a banana.", "This is a banana."), true)
    Check("newline-delimited excerpt stays valid", VocabSourceExampleMatches("This is A`nThis is B", "This is A"), true)
    capture := VocabSentenceAt("Das ist ", "wichtig", "; es hilft.", true, true)
    Check("semicolon does not shorten automatic sentence capture", capture["sentence"], "Das ist wichtig; es hilft.")
    Check("capture remains verified", capture["verified"], true)
    Check("prompt permits semicolon clauses", InStr(VocabPrompt(semiSource, "English", "German"), "semicolon-separated clauses") > 0, true)
    ; Adversarial reviewed-source matrix: real German punctuation, exact
    ; extraction, rejected non-boundary fragments, and repeated source text.
    for _, fixture in [
        ["standard z. B. abbreviation", "Ich mag z. B. Äpfel. Dann gehe ich.", "Ich mag z. B. Äpfel.", true],
        ["no clipping after z. B.", "Ich mag z. B. Äpfel. Dann gehe ich.", "Äpfel.", false],
        ["no clipping after Dr.", "Dr. Anna arbeitet heute. Morgen hat sie frei.", "Anna arbeitet heute.", false],
        ["no clipping after bzw.", "Wir treffen uns heute bzw. morgen. Das passt.", "morgen.", false],
        ["bzw. retained", "Wir treffen uns heute bzw. morgen. Das passt.", "Wir treffen uns heute bzw. morgen.", true],
        ["decimal dot", "Es kostet 3.14 Euro. Das ist günstig.", "Es kostet 3.14 Euro.", true],
        ["decimal dot not boundary", "Es kostet 3.14 Euro. Das ist günstig.", "14 Euro.", false],
        ["German localized decimal", "Es kostet 1.234,56 Euro. Das ist teuer.", "Es kostet 1.234,56 Euro.", true],
        ["thousands separator not boundary", "Es kostet 1.234,56 Euro. Das ist teuer.", "234,56 Euro.", false],
        ["date retained", "Am 3. Januar beginnt der Kurs. Danach lernen wir.", "Am 3. Januar beginnt der Kurs.", true],
        ["ordinal date not sentence boundary", "Am 3. Januar beginnt der Kurs. Danach lernen wir.", "Januar beginnt der Kurs.", false],
        ["actual sentence can end with number", "Die Antwort lautet 42. Das ist richtig.", "Die Antwort lautet 42.", true],
        ["ASCII ellipsis", "Er zögerte ... Dann sprach er.", "Er zögerte ...", true],
        ["Unicode ellipsis", "Er zögerte… Dann sprach er.", "Er zögerte…", true],
        ["question mark", "Ist er da? Ja! Jetzt geht es los.", "Ist er da?", true],
        ["one-word exclamation", "Ist er da? Ja! Jetzt geht es los.", "Ja!", true],
        ["combined punctuation", "Was?! Das kann nicht sein.", "Was?!", true],
        ["German closing quotation", "Er fragt: „Kommst du?“ Dann wartet er.", "Er fragt: „Kommst du?“", true],
        ["sentence after German quote", "Er fragt: „Kommst du?“ Dann wartet er.", "Dann wartet er.", true],
        ["inverted guillemets", "Er fragt: »Kommst du?« Dann wartet er.", "Er fragt: »Kommst du?«", true],
        ["English curly quotes", "He asks: “Are you coming?” Then he waits.", "He asks: “Are you coming?”", true],
        ["German dialogue attribution not split", "„Kommst du?“, fragte er. Dann ging er.", "„Kommst du?“", false],
        ["nested brackets", "Das ist seltsam (wirklich?!). Danach geht sie.", "Das ist seltsam (wirklich?!).", true],
        ["square bracket closer", "Das ist seltsam [wirklich?!] Danach geht sie.", "Das ist seltsam [wirklich?!]", true],
        ["brace closer", "Das ist seltsam {wirklich?!} Danach geht sie.", "Das ist seltsam {wirklich?!}", true],
        ["CRLF blank paragraphs", "Er geht.`r`n`r`nSie kommt.", "Sie kommt.", true],
        ["repeated identical sentence", "Er geht. Er geht. Sie kommt.", "Er geht.", true],
        ["adjacent repeated sentences", "Er geht. Er geht. Sie kommt.", "Er geht. Er geht.", true],
        ["semicolon without space before", "Er geht;sie kommt.", "Er geht", true],
        ["semicolon without space after", "Er geht;sie kommt.", "sie kommt.", true],
        ["quoted semicolon full exact source", "Er sagt: „Ich gehe; du bleibst.“ Danach geht er.", "Er sagt: „Ich gehe; du bleibst.“", true],
        ["quoted left semicolon clause", "„Ich gehe; du bleibst.“", "„Ich gehe;", true],
        ["quoted right semicolon clause", "„Ich gehe; du bleibst.“", "du bleibst.“", true],
        ["colon full sentence accepted", "Er denkt: Das ist wichtig.", "Das ist wichtig.", true],
        ["colon not a new end", "Er denkt: Das ist wichtig.", "Er denkt:", false],
        ["no clipping within colon sentence", "Er denkt: Das ist wichtig.", "ist wichtig.", false],
        ["colon immediately inside token not a start", "Er denkt:Das ist wichtig.", "Das ist wichtig.", false],
        ["time colon not a start", "Der Zug kommt 12:30 Uhr.", "30 Uhr.", false],
        ["space after numeric colon not a start", "Das Verhältnis ist 1: Zwei Teile.", "Zwei Teile.", false],
        ["URL colon not a start", "Sie liest https://example.com und geht.", "//example.com und geht.", false],
        ["colon inside uppercase token not a start", "Das ist KEY:VALUE und bleibt erhalten.", "VALUE und bleibt erhalten.", false],
        ["only one word after colon not a start", "Ein Wort: Haustausch.", "Haustausch.", false],
        ["colon lowercase list not a start", "Liste: rote und grüne Sachen.", "rote und grüne Sachen.", false],
        ["colon commas not a sentence beginning", "Liste: Äpfel, Birnen.", "Äpfel, Birnen.", false],
        ["colon capitalized noun label not a sentence", "Hinweis: Berlin Hauptbahnhof.", "Berlin Hauptbahnhof.", false],
        ["colon trailing unpunctuated fragment", "Ich denke: Das ist wichtig", "Das ist wichtig", false],
        ["colon full sentence before semicolon accepted", "Ich denke: Das ist wichtig; mehr sage ich nicht.", "Das ist wichtig", true],
        ["quoted colon sentence accepted", "Sie sagt: " Chr(0x201E) "Ich gehe heute." Chr(0x201C), Chr(0x201E) "Ich gehe heute." Chr(0x201C), true],
        ["dash fragment not accepted", "Er geht – weil er müde ist.", "weil er müde ist.", false],
        ["comma fragment not accepted", "Er geht, weil er müde ist.", "weil er müde ist.", false]
    ] {
        Check(fixture[1], VocabSourceExampleMatches(fixture[2], fixture[3]), fixture[4])
    }
    ; Native screenshot regression: the colon creates a legitimate
    ; optional sentence start, while the original full sentence remains valid.
    colonFirst := "Was ich auch interessant finde: Beim Haustausch lernt man ein Land ganz anders kennen."
    colonSecond := "Man lebt eher wie die Menschen vor Ort."
    colonClause := "Beim Haustausch lernt man ein Land ganz anders kennen."
    colonSource := colonFirst " " colonSecond
    for _, quote in [colonSource, colonFirst, colonClause, colonSecond, colonClause " " colonSecond]
        Check("exact colon source excerpt " A_Index, VocabSourceExampleMatches(colonSource, quote), true)
    for _, quote in ["Was ich auch interessant finde:", "Haustausch lernt man ein Land ganz anders kennen.", StrReplace(colonClause, ".", "!"), StrLower(colonClause)]
        Check("invalid colon source excerpt " A_Index, VocabSourceExampleMatches(colonSource, quote), false)
    colon1 := Map("expression", "der Haustausch", "meaning", "home exchange", "example", colonClause,
        "translation", "When exchanging homes, you get to know a country quite differently.", "source_spans", [Map("text", "Haustausch")])
    colon2 := Map("expression", "vor Ort", "meaning", "locally", "example", colonSecond,
        "translation", "You live more like the local people.", "source_spans", [Map("text", "vor Ort")])
    badColon := colon1.Clone()
    badColon["example"] := StrReplace(colonClause, ".", "!")
    colonRows := VocabParseReply(VocabJson(Map("entries", [badColon, colon1, "invalid", colon2])), colonSource, false, &rejected)
    Check("two valid colon entries survive two invalid", colonRows.Length, 2)
    Check("malformed and changed entries counted", rejected, 2)
    Check("invalid duplicate cannot suppress later valid entry", colonRows[1]["example"], colonClause)
    Check("colon highlight local to excerpt", VocabExampleHtml(colonRows[1]), 'Beim <b data-vocab-capture="1">Haustausch</b> lernt man ein Land ganz anders kennen.')
    Check("second original sentence stays exact", colonRows[2]["example"], colonSecond)
    Check("manual focus uses valid closest after invalid duplicate", VocabClosestEntries(colonRows, "Haustausch")[1]["expression"], "der Haustausch")
    ExpectError("all-invalid colon reply still fails", (*) => VocabParseReply(VocabJson(Map("entries", [badColon, "invalid"])), colonSource))
    Check("colon prompt gives precise source rule", InStr(VocabPrompt(colonSource, "German", "English"), "After a colon immediately following a letter and followed by whitespace") > 0, true)
    capture := VocabSentenceAt("Was ich auch interessant finde: Beim ", "Haustausch", " lernt man ein Land ganz anders kennen.", true, true)
    Check("colon does not shorten automatic sentence capture", capture["sentence"], colonFirst)
    Check("colon capture remains verified", capture["verified"], true)
    capture := VocabSentenceAt("Er fragt: „Kommst du?“ Dann ", "wartet", " er.", true, true)
    Check("German close quote excludes preceding sentence in automatic capture", capture["sentence"], "Dann wartet er.")
    Check("German quote capture remains verified", capture["verified"], true)
    capture := VocabSentenceAt("Am 3. Januar beginnt der ", "Kurs", ". Danach lernen wir.", true, true)
    Check("date no longer loses context in automatic capture", capture["sentence"], "Am 3. Januar beginnt der Kurs.")
    Check("date capture remains verified", capture["verified"], true)
    repeatRaw := Map("entries", [Map("expression", "gehen", "meaning", "to go", "example", "Er geht.",
        "translation", "He goes.", "source_spans", [Map("text", "geht", "occurrence", 1)])])
    Check("repeated identical source retains local highlight", VocabExampleHtml(VocabParseReply(VocabJson(repeatRaw), "Er geht. Er geht. Sie kommt.")[1]),
        'Er <b data-vocab-capture="1">geht</b>.')
    reflexSource := "Er stellte sich die Frage; später stellte sich alles als falsch heraus."
    reflexRaw := Map("entries", [Map("expression", "sich herausstellen", "meaning", "to turn out",
        "example", "später stellte sich alles als falsch heraus.", "translation", "Later everything turned out to be wrong.",
        "source_spans", [Map("text", "stellte", "occurrence", 1), Map("text", "sich", "occurrence", 1), Map("text", "heraus", "occurrence", 1)])])
    Check("discontinuous inflections remain local to selected clause", VocabExampleHtml(VocabParseReply(VocabJson(reflexRaw), reflexSource)[1]),
        'später <b data-vocab-capture="1">stellte</b> <b data-vocab-capture="1">sich</b> alles als falsch <b data-vocab-capture="1">heraus</b>.')
    question := "How do I confirm the train direction?"
    askRaw := Map("entries", [Map("expression", "in welche Richtung", "meaning", "which direction", "example", "In welche Richtung geht es?", "translation", "Which direction?", "source_spans", [Map("text", "In welche Richtung")])])
    askRows := VocabParseReply(VocabJson(askRaw), question, true)
    Check("Ask example is generated", askRows[1]["example"], "In welche Richtung geht es?")
    Check("Ask example spans validated", VocabExampleHtml(askRows[1]), '<b data-vocab-capture="1">In welche Richtung</b> geht es?')
    ExpectError("capture mode still rejects generated examples", (*) => VocabParseReply(VocabJson(askRaw), question))
    askRaw["entries"][1]["source_spans"] := [Map("text", "train")]
    Check("Ask rejects spans from question", VocabParseReply(VocabJson(askRaw), question, true)[1]["ranges"].Length, 0)
    askRaw["entries"][1]["example"] := question
    ExpectError("Ask rejects question copied as example", (*) => VocabParseReply(VocabJson(askRaw), question, true))
    askPrompt := VocabAskPrompt(question, "German", "Vietnamese")
    Check("Ask prompt question envelope", InStr(askPrompt, '"question_or_situation"') > 0, true)
    Check("Ask prompt respects configured languages", InStr(askPrompt, "German for expression and generated example, and Vietnamese for meaning and translation") > 0, true)
    Check("Ask request cache isolated", VocabCacheKey(question,"","","German","English","mode",1,true) != VocabCacheKey(question,"","","German","English","mode",1), true)
    Check("exact request not broader phrase", VocabClosestEntries([Map("expression", "gut nach Hause kommen"), Map("expression", "kommen")], "kommen")[1]["expression"], "kommen")
    Check("typo corrected", VocabClosestEntries([Map("expression", "kommen")], "kommn")[1]["expression"], "kommen")
    ExpectError("unrelated closest match rejected", (*) => VocabClosestEntries([Map("expression", "gut nach Hause kommen")], "kommen"))

    state := VocabNewState()
    state["deck"] := "Scratch", state["model"] := "Scratch type", state["fields"] := ["Word", "Meaning", "Example", "Translation"]
    dest := VocabDestination(state)
    note := VocabMappedNote(rows[2], dest)
    Check("four mapped fields only", note["fields"].Count, 4)
    Check("no internal UUID tag", note["tags"][1], "vocab-mining")
    Check("example has markup", InStr(note["fields"]["Example"], '<b data-vocab-capture="1">stellte</b>') > 0, true)
    Check("word plain", note["fields"]["Word"], "sich herausstellen")
    ExpectError("distinct field mapping", (*) => VocabValidateMapping(Map("deck","x","model","x","fields",["a","a","b","c"])))
    row := Map("entry", rows[1], "destination", dest, "status", "pending")
    state["queue"].Push(row)
    VocabSaveState(state, stateFile)
    restored := VocabLoadState(stateFile)
    Check("persist ranges", restored["queue"][1]["entry"]["ranges"].Length, 1)
    Check("dedup persistence", IsObject(VocabFindQueueRow(restored, rows[1], dest)), true)
    ; Queue identity is exactly the same seven logical values as before.
    for _, key in ["expression", "meaning", "example", "translation"] {
        changed := rows[1].Clone()
        changed[key] .= " changed"
        Check("queue identity distinguishes " key, IsObject(VocabFindQueueRow(restored, changed, dest)), false)
    }
    changed := rows[1].Clone()
    changed["expression"] := StrLower(changed["expression"])
    Check("queue identity remains case-sensitive", IsObject(VocabFindQueueRow(restored, changed, dest)), false)
    changed := rows[1].Clone()
    changed["ranges"] := []
    Check("queue identity ignores range-only changes", IsObject(VocabFindQueueRow(restored, changed, dest)), true)
    for _, key in ["deck", "model"] {
        otherDest := dest.Clone()
        otherDest[key] .= " changed"
        Check("queue identity distinguishes destination " key, IsObject(VocabFindQueueRow(restored, rows[1], otherDest)), false)
    }
    otherDest := dest.Clone()
    otherDest["fields"] := [dest["fields"][2], dest["fields"][1], dest["fields"][3], dest["fields"][4]]
    Check("queue identity includes mapped field order", IsObject(VocabFindQueueRow(restored, rows[1], otherDest)), false)
    escapedEntry := rows[1].Clone()
    escapedEntry["meaning"] := 'actual newline`nquote " and literal \n | marker'
    escapedState := VocabNewState()
    escapedState["queue"].Push(Map("entry", escapedEntry, "destination", dest, "status", "pending"))
    Check("queue identity preserves escaped text", IsObject(VocabFindQueueRow(escapedState, escapedEntry.Clone(), dest)), true)
    changed := escapedEntry.Clone()
    changed["meaning"] := StrReplace(escapedEntry["meaning"], "`n", "\n")
    Check("queue identity distinguishes literal escape from newline", IsObject(VocabFindQueueRow(escapedState, changed, dest)), false)
    actions := []
    failAdd := false
    failPreflight := false
    Check("export success", VocabExportEntry(state, row, TestAnki, TestSave), true)
    Check("added note id", row["noteId"], 123456)
    Check("saved status", VocabLoadState(stateFile)["queue"][1]["status"], "added")
    Check("one mutation", actions.Length, 3)
    Check("added not repeated", VocabExportEntry(state, row, TestAnki, TestSave), false)
    row["status"] := "pending"
    failPreflight := true
    ExpectError("duplicate preflight rejects", (*) => VocabExportEntry(state, row, TestAnki, TestSave))
    Check("preflight leaves pending", row["status"], "pending")
    failPreflight := false
    failAdd := true
    ExpectError("uncertain mutation", (*) => VocabExportEntry(state, row, TestAnki, TestSave))
    Check("uncertain status", VocabLoadState(stateFile)["queue"][1]["status"], "uncertain")
    Check("uncertain never automatically retried", VocabExportEntry(state, row, TestAnki, TestSave), false)
    row["status"] := "sending"
    VocabSaveState(state, stateFile)
    Check("crash while sending", VocabLoadState(stateFile)["queue"][1]["status"], "uncertain")

    cache := Map()
    cachedKey := VocabCacheKey(sentence, "Zweifel", "", "German", "English", "mode", 1)
    VocabCachePut(cache, cachedKey, rows)
    Check("cache hit", VocabCacheGet(cache, cachedKey).Length, 2)
    VocabCachePut(cache, cachedKey, rows, 2)
    Check("partial result cache hit", VocabCacheGet(cache, cachedKey, &cachedRejected).Length, 2)
    Check("partial result cache preserves warning count", cachedRejected, 2)
    Check("cache miss returns no rows", VocabCacheGet(cache, "no-such-key", &cachedRejected), "")
    Check("cache miss clears old warning count", cachedRejected, 0)
    Check("translation language invalidates", VocabCacheGet(cache, VocabCacheKey(sentence, "Zweifel", "", "German", "Vietnamese", "mode", 1)), "")
    loop 35
        VocabCachePut(cache, String(A_Index), rows)
    Check("bounded cache", cache.Count, 32)
    Check("evicted cache", VocabCacheGet(cache, cachedKey), "")

    ; Verify the structured handler receives raw text, never clipboard/paste.
    seen := []
    reply := VocabJson(raw)
    handler := Map("resultHandler", (text, truncated) => seen.Push([text, truncated]))
    _running := true
    HandleResponse(VocabJson(Map("choices", [Map("message", Map("content", reply), "finish_reason", "stop")])), "mode_mock", "vocabulary_capture", "", "openai", handler)
    Check("structured OpenAI callback", seen[1][1], reply)
    Check("request guard released", _running, false)
    _running := true
    HandleResponse(VocabJson(Map("candidates", [Map("content", Map("parts", [Map("text", reply)]), "finishReason", "STOP")])), "mode_mock", "vocabulary_capture", "", "gemini", handler)
    Check("structured Gemini callback", seen[2][1], reply)
    Check("Gemini guard released", _running, false)
    _running := true
    HandleResponse(VocabJson(Map("choices", [Map("message", Map("content", reply), "finish_reason", "length")])), "mode_mock", "vocabulary_capture", "", "openai", handler)
    Check("truncated flagged not pasted", seen[3][2], true)

    ; Build actual native popup without showing or touching live Anki.
    _vocabWindow := VocabBuildWindow()
    _vocabWindow["rows"] := rows
    VocabRenderRows()
    Check("native result rows", _vocabWindow["list"].GetCount(), 2)
    Check("native popup reuse", IsObject(_vocabWindow["gui"]), true)
    Check("native regenerate label", _vocabWindow["regenerate"].Text, "Regenerate")
    ; Synthetic thread-local keyboard state: no real keystrokes or focus changes.
    keyState := Buffer(256, 0), ctrlState := Buffer(256, 0)
    Check("read native keyboard state", DllCall("GetKeyboardState", "ptr", keyState.Ptr), 1)
    NumPut("UChar", 0x80, ctrlState, 0x11)
    NumPut("UChar", 0x80, ctrlState, 0xA2)
    try {
        Check("set synthetic Ctrl state", DllCall("SetKeyboardState", "ptr", ctrlState.Ptr), 1)
        PostMessage(0x100, 0x41, 0, _vocabWindow["source"].Hwnd)
        Sleep(50)
        Check("Ctrl+A in source does not select results", _vocabWindow["list"].GetCount("S"), 1)
        PostMessage(0x100, 0x41, 0, _vocabWindow["list"].Hwnd)
        Sleep(50)
        Check("Ctrl+A selects all native result rows", _vocabWindow["list"].GetCount("S"), 2)
        Check("Ctrl+A updates selected count", _vocabWindow["add"].Text, "+ Add 2 to Anki")
        _vocabWindow["list"].Modify(0, "-Select")
        _vocabWindow["list"].Modify(1, "Select Focus")
        NumPut("UChar", 0x80, ctrlState, 0x12)
        DllCall("SetKeyboardState", "ptr", ctrlState.Ptr)
        PostMessage(0x100, 0x41, 0, _vocabWindow["list"].Hwnd)
        Sleep(50)
        Check("Ctrl+Alt+A is not intercepted", _vocabWindow["list"].GetCount("S"), 1)
    } finally DllCall("SetKeyboardState", "ptr", keyState.Ptr)
    VocabShowDetails()
    broadPrompt := VocabPrompt(sentence, "German", "English", "", "Zweifel")
    Check("broad mining uses entire sentence", InStr(broadPrompt, "ENTIRE original sentence") > 0, true)
    Check("broad mining usually provides several entries", InStr(broadPrompt, "3-8 distinct learnable entries") > 0, true)
    Check("broad mining does not force filler", InStr(broadPrompt, "return fewer only if") > 0, true)
    narrowPrompt := VocabPrompt(sentence, "German", "English", "Zweifel", "Zweifel")
    Check("manual request preserves exact lexical match", InStr(narrowPrompt, "closest lexical match") > 0, true)
    Check("manual request excludes broad quota", InStr(narrowPrompt, "3-8 distinct") = 0, true)
    if _vocabWindow["rich"] {
        control := _vocabWindow["example"]
        ; Read CHARFORMAT from a known emphasized substring.
        start := rows[1]["ranges"][1]["start"] - 1
        SendMessage(0xB1, start, start + 1, control.Hwnd)
        cf := Buffer(92, 0)
        NumPut("UInt", 92, cf)
        SendMessage(0x43A, 1, cf.Ptr, control.Hwnd)
        Check("rich edit bold", NumGet(cf, 8, "UInt") & 1, 1)
        ; Repeated selection notifications must leave an unchanged RichEdit
        ; selection intact. A same-text changed range must still redraw.
        selectionBefore := SendMessage(0xB0, 0, 0, control.Hwnd)
        VocabShowDetails()
        Check("unchanged preview retains text selection", SendMessage(0xB0, 0, 0, control.Hwnd), selectionBefore)
        priorRanges := rows[1]["ranges"]
        rows[1]["ranges"] := VocabResolveSpans(sentence, [Map("text", "anfangs")])
        VocabShowDetails()
        Check("same-text changed ranges updated preview", _vocabWindow["previewRanges"], rows[1]["ranges"][1]["start"] ":" rows[1]["ranges"][1]["length"] ";")
        SendMessage(0xB1, start, start + 1, control.Hwnd)
        SendMessage(0x43A, 1, cf.Ptr, control.Hwnd)
        Check("previous highlight removed", NumGet(cf, 8, "UInt") & 1, 0)
        newStart := rows[1]["ranges"][1]["start"] - 1
        SendMessage(0xB1, newStart, newStart + 1, control.Hwnd)
        SendMessage(0x43A, 1, cf.Ptr, control.Hwnd)
        Check("new highlight applied", NumGet(cf, 8, "UInt") & 1, 1)
        rows[1]["ranges"] := priorRanges
        VocabShowDetails()
    }
    priorTranslation := rows[1]["translation"]
    rows[1]["translation"] := "Updated fixture translation."
    VocabShowDetails()
    Check("translation-only preview updates", _vocabWindow["translation"].Value, "Updated fixture translation.")
    rows[1]["translation"] := priorTranslation
    _vocabWindow["exampleVariants"][rows[1]] := Map("generated", generated, "useNew", true)
    VocabShowDetails()
    Check("alternative preview changes text", _vocabWindow["previewText"], generated["example"])
    Check("alternative preview changes translation", _vocabWindow["translation"].Value, generated["translation"])
    _vocabWindow["exampleVariants"][rows[1]]["useNew"] := false
    VocabShowDetails()
    Check("reverted preview restores original text", _vocabWindow["previewText"], sentence)
    Check("reverted preview restores original translation", _vocabWindow["translation"].Value, priorTranslation)
    _vocabWindow["rows"] := []
    _vocabWindow["exampleVariants"] := Map()
    VocabRenderRows()
    Check("empty preview releases previous text", _vocabWindow["previewText"], "")
    Check("empty preview releases previous translation", _vocabWindow["translation"].Value, "")
    ; Both modes use the same pane algorithm and actual native control bounds.
    w := _vocabWindow
    Check("default translation has substantial height", w["layout"]["heights"][3] >= 100, true)
    Check("list divider has no visible wording", w["listSplitter"].Text, "")
    Check("translation divider has no visible wording", w["translationSplitter"].Text, "")
    CheckVocabLayout(w, 710, 730)
    CheckVocabLayout(w, 640, 585)
    minHeights := w["layout"]["heights"]
    Check("minimum list height", minHeights[1] >= 78, true)
    Check("minimum example height", minHeights[2] >= 56, true)
    Check("minimum translation height", minHeights[3] >= 64, true)
    CheckVocabLayout(w, 900, 820)
    roomy := w["layout"]["heights"].Clone()
    moved := VocabResizePanes(roomy, 2, -40)
    Check("translation splitter enlarges translation", moved[3], roomy[3]+40)
    Check("translation splitter reduces example", moved[2], roomy[2]-40)
    Check("list height unchanged by translation splitter", moved[1], roomy[1])
    w["layout"]["weights"] := VocabPaneWeights(moved, w["layout"]["weights"])
    VocabApplyLayout(w, 900, 820, moved)
    w["translation"].GetPos(,, , &translationHeight)
    Check("actual translation control resized", translationHeight, moved[3])
    clamped := VocabResizePanes(moved, 2, -10000)
    Check("translation drag clamps example minimum", clamped[2], 56)
    clamped := VocabResizePanes(moved, 1, -10000)
    Check("list drag clamps results minimum", clamped[1], 78)
    Check("list drag leaves translation height unchanged", clamped[3], moved[3])
    CheckVocabLayout(w, 710, 730)
    Check("resized pane preference preserved as window changes", w["layout"]["heights"][3] > 100, true)
    ; Long previews must reflow instead of forcing the user to scroll sideways.
    longSentence := "", longTranslation := ""
    Loop 8 {
        longSentence .= "This is a very long example sentence with several clauses and repeated words, designed to wrap naturally across many visible lines. "
        longTranslation .= "This is a very long translation that needs to wrap across several lines in the read-only preview. "
    }
    VocabSetPreview(w, Map("example", longSentence, "translation", longTranslation, "ranges", []))
    Check("long example native wraps", SendMessage(0xBA, 0, 0, w["example"].Hwnd) > 3, true)
    Check("long translation native wraps", SendMessage(0xBA, 0, 0, w["translation"].Hwnd) > 3, true)
    Check("example has no horizontal scrollbar", (WinGetStyle("ahk_id " w["example"].Hwnd) & 0x100000) = 0, true)
    Check("translation has no horizontal scrollbar", (WinGetStyle("ahk_id " w["translation"].Hwnd) & 0x100000) = 0, true)
    _vocabWindow["gui"].Destroy()
    FileAppend("PASS " checks " vocabulary checks`n", "*")
} catch as e {
    FileAppend("FAIL: " e.Message " line " e.Line "`n" e.Stack "`n", "**")
    exitCode := 1
} finally {
    for _, path in [SETTINGS_FILE, stateFile, DEBUG_LOG_FILE] {
        if FileExist(path)
            try FileDelete(path)
    }
}
ExitApp(exitCode)

CheckAskShortcutConfig(path) {
    ; Build each snapshot from a fresh synthetic INI, so no case can
    ; accidentally inherit a prior collision.
    try {
        for _, name in ["hotkey_1", "hotkey_2", "menu_hotkey", "mine_hotkey", "cancel_hotkey"] {
            settings := "[settings]`ndefault_mode=mode_mock`nhotkey_1_prompt=prompt_fixture`n" name "=+!^m`n[mode_mock]`nmodel=fixture`n[prompt_fixture]`nprompt=Fixture`n[popup_menu]`n"
            if FileExist(path)
                FileDelete(path)
            FileAppend(settings, path, "UTF-8-RAW")
            snapshot := BuildConfigSnapshot(path)
            Check("valid collision configuration " name, snapshot["errors"].Length, 0)
            Check("Ask collision disabled with " name, snapshot["hotkeys"]["ask_hotkey"], "")
            Check("existing " name " preserved", snapshot["hotkeys"][name], "+!^m")
            found := false
            for _, warning in snapshot["diagnostics"]
                if InStr(warning, "Ask & Mine shortcut conflicts with " name)
                    found := true
            Check("Ask collision diagnostic " name, found, true)
        }
        FileDelete(path)
        FileAppend("[settings]`ndefault_mode=mode_mock`nask_hotkey=^!+F9`n[mode_mock]`nmodel=fixture`n[popup_menu]`n", path, "UTF-8-RAW")
        Check("custom Ask shortcut", BuildConfigSnapshot(path)["hotkeys"]["ask_hotkey"], "^!+F9")
        IniWrite("", path, "settings", "ask_hotkey")
        Check("explicit blank Ask disables shortcut", BuildConfigSnapshot(path)["hotkeys"]["ask_hotkey"], "")
        IniWrite("^!+F8", path, "settings", "ask_hotkey")
        Check("next snapshot resolves changed Ask shortcut", BuildConfigSnapshot(path)["hotkeys"]["ask_hotkey"], "^!+F8")
    } finally {
        if FileExist(path)
            FileDelete(path)
    }
}

Check(name, actual, expected) {
    global checks
    if actual != expected
        throw Error(name ": expected " expected ", got " actual)
    checks++
}

ExpectError(name, fn) {
    global checks
    try fn.Call()
    catch {
        checks++
        return
    }
    throw Error(name ": expected error")
}

TestSave(state) {
    global stateFile
    VocabSaveState(state, stateFile)
}

TestAnki(action, params) {
    global actions, failAdd, failPreflight
    actions.Push(action)
    switch action {
        case "modelFieldNames":
            return ["Word", "Meaning", "Example", "Translation", "Audio"]
        case "canAddNotesWithErrorDetail":
            return [Map("canAdd", !failPreflight)]
        case "addNote":
            if failAdd
                throw Error("synthetic transport timeout")
            return 123456
    }
    throw Error("Unexpected action")
}

CheckVocabLayout(w, width, height) {
    VocabApplyLayout(w, width, height)
    for _, name in ["heading", "language", "modeButton", "settingsButton", "exportButton", "sourceLabel", "source",
        "generate", "regenerate", "request", "enrich", "status", "statusDetails", "list", "listSplitter", "exampleLabel", "newExample",
        "toggleExample", "example", "translationSplitter", "translationLabel", "translation", "add", "selectAll", "cancel", "close"] {
        w[name].GetPos(&x, &y, &cw, &ch)
        Check("control fits " name " at " width "x" height, x >= 0 && y >= 0 && cw > 0 && ch > 0 && x+cw <= width+1 && y+ch <= height+1, true)
    }
    for _, pair in [["list", "listSplitter"], ["example", "translationSplitter"]] {
        w[pair[1]].GetPos(, &paneY,, &paneH)
        w[pair[2]].GetPos(, &splitY,, &splitH)
        Check("resize hit area starts at pane border " pair[2], splitY, paneY+paneH)
        Check("resize hit area remains usable " pair[2], splitH >= 12 && (WinGetStyle("ahk_id " w[pair[2]].Hwnd) & 0x100) != 0, true)
    }
    previousEnd := 0
    for _, name in ["source", "generate", "status", "list", "listSplitter", "newExample", "example", "translationSplitter", "translationLabel", "translation", "add"] {
        w[name].GetPos(, &y,, &ch)
        Check("vertical layout does not overlap " name, y >= previousEnd, true)
        previousEnd := y + ch
    }
}