; Native, Settings-only editors. Nested dialogs modify a disposable draft;
; the parent Settings Save is the only persistence boundary.

VocabMapKeys(map) {
    keys := []
    for key, _ in map
        keys.Push(key)
    return keys
}

VocabSettingsSummary(data) {
    study := data["studyDraft"]
    mode := study["mode"]="Automatic" ? "Automatic (default " study["default"] ")" : study["mode"]
    data["studySummary"].Text := "Language: " mode " · " study["pairs"].Count " enabled`nProfile: " study["active"]
}

VocabShowMapping(data,mapping) {
    if !data["loaded"]
        return
    VocabChoose(data["deck"],data["decks"],mapping["deck"])
    VocabChoose(data["model"],data["models"],mapping["model"])
    VocabLoadModelFields(data,mapping)
}

VocabSaveMappingDraft(data) {
    if !data["loaded"]
        return true
    deck := data["deck"].Text, model := data["model"].Text
    previous := VocabStudyDestinationDraft(data["studyDraft"],data["mappingTarget"])
    if deck="" && model="" && previous["deck"]="" && previous["model"]=""
        return true
    fields := []
    for _, control in data["fields"]
        fields.Push(control.Text)
    try {
        mapping := VocabValidateMapping(Map("deck",deck,"model",model,"fields",fields))
        data["studyDraft"]["destinations"][data["mappingTarget"]] := mapping
        if data["mappingWarnings"].Has(data["mappingTarget"])
            data["mappingWarnings"].Delete(data["mappingTarget"])
        return true
    } catch {
        ; Stale catalogs or incomplete edits cannot prevent saving independent
        ; language/profile settings. Preserve the last saved mapping until a
        ; complete replacement is chosen; export still validates it.
        data["mappingWarnings"][data["mappingTarget"]] := true
        data["notice"].Text := "Incomplete or unavailable mapping kept unchanged. Configure it later."
        return false
    }
}

VocabSwitchMappingLanguage(data) {
    target := data["mappingLanguage"].Text, current := data["mappingTarget"]
    if target="" || target=current
        return
    valid := VocabSaveMappingDraft(data)
    data["mappingTarget"] := target
    VocabShowMapping(data,VocabStudyDestinationDraft(data["studyDraft"],target))
    if !valid
        data["notice"].Text := "Previous mapping kept unchanged. Configure " target " independently."
}

VocabRefreshStudyDestinations(data) {
    try VocabSaveMappingDraft(data)
    catch {
        ; Refresh can repair an incomplete catalog; retain last valid mapping.
    }
    data["fieldCatalog"] := Map()
    VocabLoadDestinations(data,VocabStudyDestinationDraft(data["studyDraft"],data["mappingTarget"]))
}

VocabOpenSettingsChild(parent,g,primary) {
    global _vocabModal
    _vocabModal := g
    parent["gui"].Opt("+Disabled")
    UIThemeApply(g,primary)
    g.Show()
}

VocabCloseSettingsChild(parent,g) {
    global _vocabModal
    _vocabModal := parent["gui"]
    g.Destroy()
    parent["gui"].Opt("-Disabled")
    return 1
}

VocabLanguageSettings(parent) {
    VocabSaveMappingDraft(parent)
    draft := parent["studyDraft"].Clone(), draft["pairs"] := draft["pairs"].Clone()
    g := Gui("+Owner" parent["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture · Language pairs")
    g.SetFont("s10","Segoe UI")
    g.AddText("xm w480","Add each learning language and its explanation/translation language. Automatic detects the reviewed capture locally; choose a fixed language here to override an uncertain result.")
    list := g.AddListView("xm w480 r6 -Multi", ["Learning language","Translation language"])
    list.ModifyCol(1,220), list.ModifyCol(2,240)
    g.AddText("xm w230","Learning language")
    g.AddText("x+12 yp w230","Translation language")
    target := g.AddEdit("xm w230")
    translation := g.AddEdit("x+12 yp w230")
    add := g.AddButton("xm w230","Add / update pair")
    remove := g.AddButton("x+12 w230","Remove selected pair")
    g.AddText("xm w480","Language selection (Automatic or fixed override)")
    mode := UIThemeDropDown(g,"xm w480",[])
    g.AddText("xm w480","Default for Ask && Mine and image requests in Automatic mode")
    fallback := UIThemeDropDown(g,"xm w480",[])
    notice := g.AddText("xm w480 h38","For same-language explanations, use the same language in both fields.")
    save := g.AddButton("xm w120 Default","Done")
    cancel := g.AddButton("x+8 w120","Cancel")
    data := Map("gui",g,"draft",draft,"list",list,"target",target,"translation",translation,"mode",mode,"fallback",fallback,"notice",notice)
    VocabRenderLanguageSettings(data)
    list.OnEvent("ItemSelect", (ctrl,row,selected) => VocabChoosePair(data,row,selected))
    add.OnEvent("Click", (*) => VocabPutPair(data))
    remove.OnEvent("Click", (*) => VocabRemovePair(data))
    save.OnEvent("Click", (*) => VocabCommitPairs(parent,data))
    cancel.OnEvent("Click", (*) => VocabCloseSettingsChild(parent,g))
    g.OnEvent("Close", (*) => VocabCloseSettingsChild(parent,g))
    g.OnEvent("Escape", (*) => VocabCloseSettingsChild(parent,g))
    VocabOpenSettingsChild(parent,g,[save,add])
}

VocabReadPairSelectors(data) {
    draft := data["draft"]
    if data["mode"].Text!=""
        draft["mode"] := data["mode"].Text
    if data["fallback"].Text!=""
        draft["default"] := data["fallback"].Text
}

VocabRenderLanguageSettings(data) {
    draft := data["draft"], pairs := draft["pairs"]
    list := data["list"], list.Delete()
    for language, translation in pairs
        list.Add("",language,translation)
    keys := VocabMapKeys(pairs), modes := ["Automatic"]
    for language in keys
        modes.Push(language)
    if !pairs.Has(draft["default"])
        draft["default"] := keys[1]
    if draft["mode"]!="Automatic" && !pairs.Has(draft["mode"])
        draft["mode"] := draft["default"]
    VocabChoose(data["mode"],modes,draft["mode"])
    VocabChoose(data["fallback"],keys,draft["default"])
}

VocabChoosePair(data,row,selected) {
    if !selected || !row
        return
    data["target"].Value := data["list"].GetText(row,1)
    data["translation"].Value := data["list"].GetText(row,2)
}

VocabPutPair(data) {
    target := Trim(data["target"].Value), translation := Trim(data["translation"].Value)
    pairs := data["draft"]["pairs"]
    if !VocabLanguageName(target) || !VocabLanguageName(translation) {
        data["notice"].Text := "Enter two language names of 1–80 characters."
        return
    }
    ; Canonicalize the supported detector names without rejecting legacy custom fixed pairs.
    for name in ["English","German","Vietnamese","French","Spanish","Italian","Japanese","Korean","Chinese"] {
        if StrCompare(target,name,false)=0
            target := name
        if StrCompare(translation,name,false)=0
            translation := name
    }
    if pairs.Count>=24 && !pairs.Has(target) {
        data["notice"].Text := "At most 24 language pairs."
        return
    }
    VocabReadPairSelectors(data)
    pairs[target] := translation
    VocabRenderLanguageSettings(data)
    data["notice"].Text := "Pair updated in draft."
}

VocabRemovePair(data) {
    row := data["list"].GetNext()
    if !row
        return
    pairs := data["draft"]["pairs"]
    if pairs.Count<=1 {
        data["notice"].Text := "Keep at least one learning language."
        return
    }
    VocabReadPairSelectors(data)
    pairs.Delete(data["list"].GetText(row,1))
    VocabRenderLanguageSettings(data)
    data["notice"].Text := "Pair removed; its saved Anki mapping is retained."
}

VocabCommitPairs(parent,data) {
    try {
        VocabReadPairSelectors(data)
        draft := VocabStudyValidate(data["draft"])
        parent["studyDraft"] := draft
        if !draft["pairs"].Has(parent["mappingTarget"])
            parent["mappingTarget"] := VocabStudyFixed(draft)
        VocabChoose(parent["mappingLanguage"],VocabMapKeys(draft["pairs"]),parent["mappingTarget"])
        VocabShowMapping(parent,VocabStudyDestinationDraft(draft,parent["mappingTarget"]))
        VocabSettingsSummary(parent)
        VocabCloseSettingsChild(parent,data["gui"])
    } catch as e
        data["notice"].Text := e.Message
}

VocabFocusSettings(parent) {
    draft := parent["studyDraft"].Clone(), draft["profiles"] := draft["profiles"].Clone()
    g := Gui("+Owner" parent["gui"].Hwnd " +AlwaysOnTop", "Vocabulary Capture · Learning profiles")
    g.SetFont("s10","Segoe UI")
    g.AddText("xm w480","Profiles guide the existing AI enrichment prompt. The source remains exact; there are no additional AI requests.")
    pick := UIThemeDropDown(g,"xm w350",[])
    newButton := g.AddButton("x+8 w120","New profile")
    g.AddText("xm","Profile name")
    name := g.AddEdit("xm w480")
    g.AddText("xm","Learning focus / system prompt preferences")
    prompt := g.AddEdit("xm w480 h130 Wrap VScroll")
    g.AddText("xm","Optional Anki tags (space-separated)")
    tags := g.AddEdit("xm w480")
    g.AddText("xm","Optional existing Anki deck override")
    deck := UIThemeDropDown(g,"xm w480",[])
    notice := g.AddText("xm w480 h38","Save & use applies your selected profile when Settings is saved.")
    save := g.AddButton("xm w158 Default","Save && use")
    remove := g.AddButton("x+8 w120","Delete")
    cancel := g.AddButton("x+8 w100","Cancel")
    data := Map("gui",g,"draft",draft,"pick",pick,"name",name,"prompt",prompt,"tags",tags,"deck",deck,"notice",notice,"remove",remove,"editing", "", "decks",parent.Get("decks",[]))
    VocabChoose(pick,VocabMapKeys(draft["profiles"]),draft["active"])
    VocabFocusEdit(data,draft["active"])
    pick.OnEvent("Change", (*) => VocabFocusEdit(data,pick.Text))
    newButton.OnEvent("Click", (*) => VocabFocusEdit(data,""))
    save.OnEvent("Click", (*) => VocabCommitFocus(parent,data))
    remove.OnEvent("Click", (*) => VocabRemoveFocus(data))
    cancel.OnEvent("Click", (*) => VocabCloseSettingsChild(parent,g))
    g.OnEvent("Close", (*) => VocabCloseSettingsChild(parent,g))
    g.OnEvent("Escape", (*) => VocabCloseSettingsChild(parent,g))
    VocabOpenSettingsChild(parent,g,[save])
}

VocabFocusEdit(data,selected) {
    profiles := data["draft"]["profiles"]
    profile := profiles.Get(selected,Map("prompt","","tags","","deck",""))
    data["editing"] := selected
    data["name"].Value := selected, data["prompt"].Value := profile["prompt"], data["tags"].Value := profile["tags"]
    data["name"].Enabled := selected!="General"
    data["remove"].Enabled := selected!="" && selected!="General"
    if selected=""
        data["pick"].Choose(0)
    decks := ["(Inherit language deck)"], found := false
    for deck in data["decks"] {
        decks.Push(deck)
        if StrCompare(deck,profile["deck"],true)=0
            found := true
    }
    if profile["deck"]!="" && !found
        decks.Push(profile["deck"]) ; preserve a saved override if Anki is offline
    data["deck"].Delete()
    data["deck"].Add(decks)
    choice := 1
    if profile["deck"]!=""
        for index, deck in decks
            if index>1 && StrCompare(deck,profile["deck"],true)=0 {
                choice := index
                break
            }
    data["deck"].Choose(choice)
}

VocabCommitFocus(parent,data) {
    try {
        name := Trim(data["name"].Value), editing := data["editing"], draft := data["draft"]
        profiles := draft["profiles"].Clone()
        for existing, _ in profiles
            if StrCompare(existing,editing,true)!=0 && StrCompare(existing,name,false)=0
                throw Error("Profile name already exists.")
        if editing!="" && StrCompare(editing,name,true)!=0
            profiles.Delete(editing)
        profiles[name] := Map("prompt",Trim(data["prompt"].Value),"tags",Trim(data["tags"].Value),
            "deck",data["deck"].Value>1?data["deck"].Text:"")
        updated := draft.Clone(), updated["profiles"] := profiles, updated["active"] := name
        parent["studyDraft"] := VocabStudyValidate(updated)
        VocabSettingsSummary(parent)
        VocabCloseSettingsChild(parent,data["gui"])
    } catch as e
        data["notice"].Text := e.Message
}

VocabRemoveFocus(data) {
    editing := data["editing"], draft := data["draft"]
    if editing="" || editing="General"
        return
    draft["profiles"].Delete(editing)
    if draft["active"]=editing
        draft["active"] := "General"
    VocabChoose(data["pick"],VocabMapKeys(draft["profiles"]),draft["active"])
    VocabFocusEdit(data,draft["active"])
    data["notice"].Text := "Profile removed in draft. Save & use to keep this change."
}
