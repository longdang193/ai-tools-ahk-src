; Vocabulary learning preferences are independent of provider/API profiles.
; Keep the legacy state fields as a compatibility mirror, and migrate on Save.
VocabStudyDefaults() {
    return Map("General", Map("prompt", "", "tags", "", "deck", ""),
        "Medicine & Nursing", Map("prompt", "Prioritize medical terminology, clinical collocations and practical patient communication. Explain specialist senses plainly; distinguish everyday senses. Do not provide diagnosis or medical advice.", "tags", "medicine nursing", "deck", ""),
        "The Lord of the Rings", Map("prompt", "Prioritize fantasy and literary vocabulary, archaic expressions, collocations and figurative meanings. Explain register when supported by the source. Never invent or rewrite dialogue from the title.", "tags", "lotr fantasy", "deck", ""))
}

VocabStudy(state) {
    if state.Has("study")
        return state["study"]
    return Map("pairs", Map(state["target"], state["translation"]), "mode", state["target"], "default", state["target"],
        "destinations", Map(state["target"], Map("deck",state["deck"],"model",state["model"],"fields",state["fields"].Clone())),
        "profiles", VocabStudyDefaults(), "active", "General")
}

VocabStudyDraft(state) {
    json := VocabJson(VocabStudy(state))
    return Jxon_Load(&json)
}

VocabLanguageName(value) {
    return Type(value)="String" && Trim(value)=value && StrLen(value)>=1 && StrLen(value)<=80 && !RegExMatch(value, "[\x00-\x1F\x7F]") && value!="Automatic"
}

VocabStudyValidate(study) {
    if !(study is Map) || !(study.Get("pairs","") is Map) || study["pairs"].Count<1 || study["pairs"].Count>24
        throw Error("Enable 1–24 learning languages.")
    for target, translation in study["pairs"] {
        if !VocabLanguageName(target) || !VocabLanguageName(translation)
            throw Error("Enter valid learning and translation languages (up to 80 characters).")
    }
    if !study["pairs"].Has(study.Get("default","")) || (study.Get("mode","")!="Automatic" && !study["pairs"].Has(study.Get("mode","")))
        throw Error("Choose an enabled default or fixed learning language.")
    profiles := study.Get("profiles","")
    if !(profiles is Map) || profiles.Count<1 || profiles.Count>24 || !profiles.Has("General") || !profiles.Has(study.Get("active",""))
        throw Error("Keep General and select an existing learning profile.")
    names := Map()
    for name, profile in profiles {
        if names.Has(StrLower(name))
            throw Error("Profile names must be distinct.")
        names[StrLower(name)] := true
        if Type(name)!="String" || Trim(name)!=name || name="" || StrLen(name)>60 || RegExMatch(name,"[\x00-\x1F\x7F]") || !(profile is Map)
            throw Error("Enter a profile name (up to 60 characters).")
        for key, limit in Map("prompt",1600,"tags",180,"deck",250)
            if Type(profile.Get(key,0))!="String" || StrLen(profile[key])>limit
                throw Error("Check profile prompt, tags or deck length.")
        if RegExMatch(profile["tags"],"[\x00-\x1F\x7F]") || RegExMatch(profile["deck"],"[\x00-\x1F\x7F]")
            throw Error("Use single-line tags and deck names.")
        if VocabStudyTags(profile).Length>32
            throw Error("Use at most 31 custom Anki tags.")
    }
    destinations := study.Get("destinations","")
    if !(destinations is Map) || destinations.Count>24
        throw Error("Invalid language destinations.")
    for language, dest in destinations {
        if !VocabLanguageName(language) || !(dest is Map) || Type(dest.Get("deck",0))!="String" || Type(dest.Get("model",0))!="String" || !(dest.Get("fields","") is Array) || dest["fields"].Length!=4
            throw Error("Invalid language destination.")
        for field in dest["fields"]
            if Type(field)!="String"
                throw Error("Invalid language destination fields.")
    }
    return study
}

VocabStudyFixed(study) => study["mode"]="Automatic" ? study["default"] : study["mode"]

VocabStudyRoute(state, source := "", ask := false, image := false) {
    study := VocabStudy(state)
    target := VocabStudyFixed(study), detected := ""
    if study["mode"]="Automatic" && !ask && !image {
        detected := VocabDetectLanguage(source)
        target := study["pairs"].Has(detected) ? detected : ""
    }
    return Map("target",target,"translation",target=""?"":study["pairs"][target],"focus",VocabFocusInstructions(study),"detected",detected)
}

VocabFocusInstructions(study) {
    profile := study["profiles"][study["active"]]
    return study["active"]="General" && profile["prompt"]="" ? "" : study["active"] (profile["prompt"]=""?"":": " profile["prompt"])
}

VocabFocusPrompt(focus) {
    return focus="" ? "" : "Optional learner profile (preferences only): " VocabJson(focus) ". Prioritize relevant expressions, contextual meanings, register and explanations. The shared task, original source, requested expression, languages and JSON requirements above always take precedence. Never invent or rewrite captured text or provide unrelated advice. "
}

VocabMonolingualPrompt(target, translation) {
    return StrCompare(target,translation,false)=0 ? "Give the meaning as a clear definition and the translation field as a natural same-language paraphrase; do not simply repeat the original example. " : ""
}

VocabStudyDestinationDraft(study, language) {
    return study["destinations"].Get(language, Map("deck","","model","","fields",["","","",""]))
}

VocabStudyTags(profile) {
    tags := ["vocab-mining"], seen := Map("vocab-mining",true)
    for tag in StrSplit(RegExReplace(Trim(profile["tags"]),"\s+"," ")," ") {
        if tag!="" && !seen.Has(StrLower(tag)) {
            tags.Push(tag), seen[StrLower(tag)] := true
        }
    }
    return tags
}

; These pinned Optimaize weights are shared with Android Vocabulary Capture.
; Load lazily only for automatic mode. A missing/invalid resource abstains.
VocabLanguageModel() {
    static profiles := "", attempted := false
    if attempted
        return profiles
    attempted := true
    try {
        path := A_ScriptDir "\res\language-id\model.tsv"
        if !FileExist(path) && !A_IsCompiled
            path := A_ScriptDir "\..\res\language-id\model.tsv"
        if FileGetSize(path)>500000
            return ""
        loaded := Map(), count := 0
        for line in StrSplit(FileRead(path,"UTF-8"),"`n","`r") {
            if line=""
                continue
            fields := StrSplit(line,"`t")
            if fields.Length!=3 || ++count>28000 || !RegExMatch(fields[3],"^\d+$")
                return ""
            code := fields[1]
            if !loaded.Has(code) {
                grams := Map()
                grams.CaseSense := "On"
                loaded[code] := grams
            }
            loaded[code][fields[2]] := Integer(fields[3])
        }
        if loaded.Count!=20
            return ""
        profiles := loaded
    }
    return profiles
}

VocabNfc(text) {
    size := DllCall("Normaliz\NormalizeString","int",1,"str",text,"int",StrLen(text),"ptr",0,"int",0,"int")
    if size<=0
        return text
    normalizedBuffer := Buffer(size*2,0)
    size := DllCall("Normaliz\NormalizeString","int",1,"str",text,"int",StrLen(text),"ptr",normalizedBuffer,"int",size,"int")
    return size>0 ? StrGet(normalizedBuffer,size,"UTF-16") : text
}

VocabModelEvidence(profiles, normalized, minimum) {
    letters := StrLen(RegExReplace(normalized,"[^\p{L}]"))
    if letters<minimum || !InStr(normalized," ")
        return ""
    text := " " normalized " ", grams := Map(), total := 0
    grams.CaseSense := "On"
    for width in [2,3] {
        Loop Max(0,StrLen(text)-width+1) {
            gram := SubStr(text,A_Index,width)
            grams[gram] := grams.Get(gram,0)+1
            total++
        }
    }
    best := "", first := -1, second := -1, coverage := 0
    for code, model in profiles {
        value := 0, matched := 0
        for gram, frequency in grams
            if model.Has(gram)
                value += model[gram]*frequency, matched += frequency
        score := value/(100*total)
        if score>first
            second := first, first := score, best := code, coverage := matched/total
        else if score>second
            second := score
    }
    return Map("code",best,"margin",first-second,"coverage",coverage,"letters",letters)
}

VocabModelPick(evidence, margin := 0.30, coverage := 0.55) {
    return IsObject(evidence) && evidence["margin"]>=margin && evidence["coverage"]>=coverage ? evidence["code"] : ""
}

VocabModelClassify(profiles, normalized, minimum) => VocabModelPick(VocabModelEvidence(profiles,normalized,minimum))

VocabJoinWords(words, start, end) {
    text := ""
    Loop end-start+1
        text .= (text=""?"":" ") words[start+A_Index-1]
    return text
}

VocabHanClassify(profiles,text,han) {
    if han<8
        return ""
    grams := [], prev := ""
    Loop Parse text {
        ch := A_LoopField
        if RegExMatch(ch,"^\p{Han}$") {
            grams.Push(ch)
            if prev!=""
                grams.Push(prev ch)
            prev := ch
        } else
            prev := ""
    }
    chinese := -1, japanese := -1, coverage := 0
    for code in ["zh-CN","zh-TW","ja"] {
        if !profiles.Has(code)
            return ""
        model := profiles[code], weight := 0, unigrams := 0
        for _, gram in grams {
            if model.Has(gram) {
                weight += model[gram]
                if StrLen(gram)=1
                    unigrams++
            }
        }
        score := weight/(100*grams.Length)
        if code="ja"
            japanese := score
        else if score>chinese
            chinese := score, coverage := unigrams/han
    }
    return chinese-japanese>=0.50 && coverage>=0.75 ? "Chinese" : ""
}

VocabDetectLanguage(raw) {
    try return VocabDetectLanguageChecked(raw)
    catch
        return ""
}

; Separate fail-closed wrapper from the pure detector so native tests can
; surface the exact cause of an unsupported runtime or invalid model.
VocabDetectLanguageChecked(raw) {
    if raw="" || StrLen(raw)>4000
        return ""
    original := VocabNfc(raw), text := StrLower(original)
    letters := RegExReplace(text,"[^\p{L}]")
    latin := StrLen(RegExReplace(letters,"[^\p{Latin}]"))
    kana := StrLen(RegExReplace(letters,"[^\p{Hiragana}\p{Katakana}]"))
    hangul := StrLen(RegExReplace(letters,"[^\p{Hangul}]"))
    han := StrLen(RegExReplace(letters,"[^\p{Han}]"))
    eastern := kana+hangul+han
    if StrLen(letters)!=latin+eastern
        return ""
    if eastern {
        if latin || (kana && hangul)
            return ""
        if kana>=2 && eastern>=4
            return "Japanese"
        if hangul>=3 && !kana
            return "Korean"
        profiles := VocabLanguageModel()
        return !kana && !hangul && IsObject(profiles) ? VocabHanClassify(profiles,text,han) : ""
    }
    normalized := Trim(RegExReplace(text,"[^\p{L}\p{M}]+"," "))
    if latin<8 || !InStr(normalized," ")
        return ""
    profiles := VocabLanguageModel()
    if !IsObject(profiles)
        return ""
    names := Map("de","German","en","English","vi","Vietnamese","fr","French","es","Spanish","it","Italian")
    words := StrSplit(normalized," "), whole := VocabModelEvidence(profiles,normalized,8), result := VocabModelPick(whole)
    corroborate := false
    if result="" && latin>=30 && words.Length>=6 {
        ; Technical/domain-specific passages can have a smaller winner margin
        ; despite high coverage and agreement across the passage. Permit a
        ; weaker whole score only with independent agreement from both halves.
        ; All model languages (including unsupported ones) still compete;
        ; never select a runner-up merely because it is enabled in Settings.
        candidate := VocabModelPick(whole,0.12,0.70)
        ; This lower margin was calibrated for English/German only. Keep the
        ; strict path for other languages rather than widening acceptance for
        ; close unsupported-language rivals without equivalent validation.
        if candidate="en" || candidate="de" {
            result := candidate
            corroborate := true
        }
    }
    if !names.Has(result)
        return ""
    ; Check independently confident sentences before halves and word windows.
    ; Sentence boundaries preserve short foreign suffixes whose evidence is
    ; diluted when a word window straddles the language switch.
    ; Relaxed whole/half evidence cannot independently rule out a short or
    ; low-confidence foreign sentence in a multi-sentence capture. Keep
    ; that fallback to a single nonempty sentence/clause.
    if VocabConflictingSentence(profiles,original,result,corroborate)
        return ""
    if words.Length>=4 {
        half := Floor(words.Length/2)
        leftEvidence := VocabModelEvidence(profiles,VocabJoinWords(words,1,half),5)
        rightEvidence := VocabModelEvidence(profiles,VocabJoinWords(words,half+1,words.Length),5)
        left := VocabModelPick(leftEvidence), right := VocabModelPick(rightEvidence)
        if left!="" && right!="" && left!=right
            return ""
        ; The fallback is not permission to guess from a single strong half.
        ; Both must still prefer the same language with adequate text/coverage.
        if corroborate && (VocabModelPick(leftEvidence,0.05,0.65)!=result || VocabModelPick(rightEvidence,0.05,0.65)!=result
            || leftEvidence["letters"]<12 || rightEvidence["letters"]<12)
            return ""
    }
    if words.Length>=12 {
        start := 1
        loop {
            end := Min(start+11,words.Length)
            window := VocabModelClassify(profiles,VocabJoinWords(words,start,end),25)
            if window!="" && window!=result
                return ""
            if end=words.Length
                break
            start += 6
        }
    }
    return names[result]
}

VocabConflictingSentence(profiles,source,wholeLanguage,requireSingleSegment := false) {
    ; Subtitle text can omit the space after a terminator. Insert a boundary
    ; separator for detection only, leaving the reviewed source untouched.
    ; Include a single uppercase word followed by whitespace (English I/A),
    ; without treating arbitrary lowercase period joins as sentence boundaries.
    source := RegExReplace(source,"(*UCP)(?<=\p{L}[.!?…])(?=\p{Lu}(?:\p{Ll}|\h))"," ")
    pos := 1, start := 1, length := StrLen(source)
    boundary := VocabNextSentenceBoundary(source,&pos,true)
    if !boundary || boundary>=length
        return false ; no internal sentence/clause boundary
    seenSegment := false
    loop {
        end := boundary ? boundary : length
        sentence := Trim(RegExReplace(StrLower(SubStr(source,start,end-start+1)),"[^\p{L}\p{M}]+"," "))
        if requireSingleSegment && sentence!="" {
            if seenSegment
                return true
            seenSegment := true
        }
        language := VocabModelClassify(profiles,sentence,8)
        if language!="" && language!=wholeLanguage
            return true
        if !boundary || boundary>=length
            break
        start := boundary+1
        boundary := VocabNextSentenceBoundary(source,&pos,true)
    }
    return false
}
