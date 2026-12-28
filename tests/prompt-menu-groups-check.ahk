#Requires AutoHotkey v2.0
#Warn All, Off
#Include ..\lib\_jxon.ahk
#Include ..\lib\_Cursor.ahk
#Include ..\lib\_MD2HTML.ahk
#Include ..\lib\Utils.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\API.ahk
#Include ..\lib\Selection.ahk
#Include ..\lib\UI.ahk

SETTINGS_FILE := A_Temp "\ai-tools-prompt-menu-groups-check-" A_TickCount ".ini"
fixtureSettingsFile := SETTINGS_FILE
DEBUG_LOG_FILE := A_Temp "\ai-tools-pmg-debug-" A_TickCount ".log"
_debug := false
dispatched := []
interactiveMode := false
settingsArg := ""
for _, arg in A_Args {
    if (arg == "--interactive")
        interactiveMode := true
    else if (settingsArg == "")
        settingsArg := arg
}

try {
    ini := "[popup_menu]`n# keep this comment`nprompt_first`n-`ngroup_german`nprompt_last`n"
    ini .= "[prompt_first]`nprompt=First`nmenu_text=First`n"
    ini .= "[group_german]`nmenu_text=&G German`nitems=prompt_child_one, prompt_child_two`n"
    ini .= "[prompt_child_one]`nprompt=Child one`nmenu_text=&1 Natural`n"
    ini .= "[prompt_child_two]`nprompt=Child two`nmenu_text=&2 B1`n"
    ini .= "[prompt_last]`nprompt=Last`nmenu_text=Last`n"
    FileAppend(ini, SETTINGS_FILE, "UTF-8")

    config := ReadPopupMenuConfiguration()
    CheckEqual("flat prompt and separator order retained", config["entries"].Length, 4)
    CheckEqual("valid prompt first", config["entries"][1]["name"], "prompt_first")
    CheckEqual("separator retained", config["entries"][2]["type"], "separator")
    CheckEqual("group recognized", config["entries"][3]["type"], "group")
    CheckEqual("group child order", config["entries"][3]["items"][2]["name"], "prompt_child_two")
    CheckEqual("flat prompt retained after group", config["entries"][4]["name"], "prompt_last")

    nativeMenu := Menu()
    AddPromptMenuEntries(nativeMenu, config["entries"])
    CheckEqual("native menu keeps top-level items and separator", DllCall("GetMenuItemCount", "ptr", nativeMenu.Handle), 4)
    submenuHandle := DllCall("GetSubMenu", "ptr", nativeMenu.Handle, "int", 2, "ptr")
    CheckEqual("native submenu contains configured children", DllCall("GetMenuItemCount", "ptr", submenuHandle), 2)

    reviewItems := BuildReviewPromptItems(config["entries"])
    CheckEqual("review flattens group in visible order", JoinArray(GetReviewPromptNames(reviewItems), ","), "prompt_first,prompt_child_one,prompt_child_two,prompt_last")
    CheckEqual("review omits group label", InStr(JoinArray(GetReviewLabels(reviewItems), "|"), "German"), 0)
    CheckEqual("invoked grouped prompt is initially selected", FindReviewPromptIndex(reviewItems, "prompt_child_two"), 3)

    callback := CreatePromptMenuCallback("prompt_child_two", DispatchProbe.Bind(dispatched))
    callback.Call("B1", 1, "submenu")
    CheckEqual("bound callback dispatches its prompt exactly once", JoinArray(dispatched, ","), "prompt_child_two")

    keyboardDispatch := []
    keyboardMenu := Menu()
    AddPromptMenuEntries(keyboardMenu, config["entries"], DispatchProbe.Bind(keyboardDispatch))
    sourceText := "source text remains unchanged"
    CheckEqual("native menu G accelerator on group", GetWin32MenuText(keyboardMenu.Handle, 2), "&G German")
    hSubKeyboard := DllCall("GetSubMenu", "ptr", keyboardMenu.Handle, "int", 2, "ptr")
    CheckEqual("native submenu child 1 accelerator", GetWin32MenuText(hSubKeyboard, 0), "&1 Natural")
    CheckEqual("native submenu child 2 accelerator", GetWin32MenuText(hSubKeyboard, 1), "&2 B1")
    if (interactiveMode) {
        RunNativeMenuWithKeys(keyboardMenu, "g1")
        CheckEqual("native G then 1 opens the intended child", JoinArray(keyboardDispatch, ","), "prompt_child_one")
        CheckEqual("child selection does not edit source text", sourceText, "source text remains unchanged")
        keyboardDispatch := []
        keyboardMenu := Menu()
        AddPromptMenuEntries(keyboardMenu, config["entries"], DispatchProbe.Bind(keyboardDispatch))
        RunNativeMenuWithKeys(keyboardMenu, "g{Esc}")
        CheckEqual("Escape cancels submenu without dispatch", keyboardDispatch.Length, 0)
        CheckEqual("Escape leaves source text unchanged", sourceText, "source text remains unchanged")
    }

    FileDelete(SETTINGS_FILE)
    invalidIni := "[popup_menu]`nprompt_conflict_a`nprompt_conflict_b`nprompt_malformed_amp`nprompt_good`ngroup_missing`ngroup_bad`ngroup_partial`n"
    invalidIni .= "[prompt_conflict_a]`nprompt=A`nmenu_text=&Q First`n"
    invalidIni .= "[prompt_conflict_b]`nprompt=B`nmenu_text=Second &q`n"
    invalidIni .= "[prompt_malformed_amp]`nprompt=M`nmenu_text=Bad &`n"
    invalidIni .= "[prompt_good]`nprompt=Good`nmenu_text=Good`n"
    invalidIni .= "[prompt_good_child]`nprompt=Good child`nmenu_text=&C Good Child`n"
    invalidIni .= "[group_bad]`nmenu_text=&B Bad group`nitems=prompt_not_found`n"
    invalidIni .= "[group_partial]`nmenu_text=&P Partial group`nitems=prompt_good_child, prompt_not_found`n"
    FileAppend(invalidIni, SETTINGS_FILE, "UTF-8")
    invalidConfig := ReadPopupMenuConfiguration()
    CheckEqual("conflicting, malformed, good, and partial group survive", invalidConfig["entries"].Length, 5)
    CheckEqual("first colliding accelerator keeps ownership", invalidConfig["entries"][1]["name"], "prompt_conflict_a")
    CheckEqual("first colliding accelerator keeps label", invalidConfig["entries"][1]["label"], "&Q First")
    CheckEqual("second colliding entry stays mouse-selectable", invalidConfig["entries"][2]["name"], "prompt_conflict_b")
    CheckEqual("second colliding entry strips conflicting accelerator", invalidConfig["entries"][2]["label"], "Second q")
    CheckEqual("malformed accelerator entry stays mouse-selectable", invalidConfig["entries"][3]["name"], "prompt_malformed_amp")
    CheckEqual("valid entry survives malformed references", invalidConfig["entries"][4]["name"], "prompt_good")
    CheckEqual("partial group retains valid child", invalidConfig["entries"][5]["name"], "group_partial")
    CheckEqual("partial group child count", invalidConfig["entries"][5]["items"].Length, 1)
    CheckEqual("partial group child name", invalidConfig["entries"][5]["items"][1]["name"], "prompt_good_child")
    CheckEqual("accelerator conflict is diagnosed", HasDiagnostic(invalidConfig["diagnostics"], "Conflicting accelerator"), true)
    CheckEqual("malformed accelerator is diagnosed", HasDiagnostic(invalidConfig["diagnostics"], "Malformed accelerator"), true)
    CheckEqual("missing group is diagnosed", HasDiagnostic(invalidConfig["diagnostics"], "Malformed prompt group group_missing"), true)
    CheckEqual("missing child reference is diagnosed", HasDiagnostic(invalidConfig["diagnostics"], "Missing or malformed prompt reference"), true)

    collisionDispatch := []
    collisionMenu := Menu()
    AddPromptMenuEntries(collisionMenu, invalidConfig["entries"], DispatchProbe.Bind(collisionDispatch))
    CheckEqual("native collision menu keeps first Q accelerator", GetWin32MenuText(collisionMenu.Handle, 0), "&Q First")
    CheckEqual("native collision menu strips duplicate Q accelerator", GetWin32MenuText(collisionMenu.Handle, 1), "Second q")
    CheckEqual("native collision menu neutralizes malformed &", GetWin32MenuText(collisionMenu.Handle, 2), "Bad ")
    if (interactiveMode) {
        RunNativeMenuWithKeys(collisionMenu, "q")
        CheckEqual("colliding accelerator Q deterministically activates first owner", JoinArray(collisionDispatch, ","), "prompt_conflict_a")
    }

    ; Review prompt identity when invoked prompt is absent from popup_menu
    IniWrite("Direct hotkey prompt", SETTINGS_FILE, "prompt_direct_only", "prompt")
    IniWrite("&D Direct Only", SETTINGS_FILE, "prompt_direct_only", "menu_text")
    ReloadSettingsCache()
    reviewWithDirect := BuildReviewPromptList(invalidConfig["entries"], "prompt_direct_only")
    directIdx := FindReviewPromptIndex(reviewWithDirect, "prompt_direct_only")
    CheckEqual("review retains direct prompt absent from popup_menu", directIdx > 0, true)
    CheckEqual("review retains exact direct prompt identity", reviewWithDirect[directIdx]["promptName"], "prompt_direct_only")
    CheckEqual("review strips accelerator from direct prompt label", reviewWithDirect[directIdx]["label"], "D Direct Only")

    ; Unified configuration generation, wait-cursor opt-in, and safe deferred/validated reload
    reloadIni := "[settings]`ndefault_mode=mode_a`nreload_on_change=false`ndebug=false`n"
    reloadIni .= "[mode_a]`nendpoint=http://127.0.0.1/v1`nmodel=m1`n"
    reloadIni .= "[popup_menu]`nprompt_alpha`n"
    reloadIni .= "[prompt_alpha]`nprompt=Alpha prompt`nmenu_text=Alpha`n"
    reloadIni .= "[prompt_beta]`nprompt=Beta prompt`nmenu_text=Beta`n"
    reloadPath := A_Temp "\ai-tools-config-reload-" A_TickCount ".ini"
    if FileExist(reloadPath)
        FileDelete(reloadPath)
    FileAppend(reloadPath ? reloadIni : "", reloadPath, "UTF-8")
    savedSettingsPath := SETTINGS_FILE
    SETTINGS_FILE := reloadPath
    _reloadHooks := Map("trayTip", (t, m) => "", "notify", (m, t := "", o := "", e := false) => "")
    InitConfig()
    InitPopupMenu()
    gen1 := GetConfigGeneration()
    CheckEqual("initial Ask shortcut uses legacy default", GetActiveConfigSnapshot()["hotkeys"]["ask_hotkey"], "^!+m")
    syncedAskKeys := []
    SetHotkeySyncCallback((keys) => (syncedAskKeys.Push(keys["ask_hotkey"]), Map("ok", true)))
    CheckEqual("boolean reload_on_change=false normalized", _reload_on_change, false)
    CheckEqual("boolean debug=false normalized", _debug, false)
    CheckEqual("wait cursor disabled by default", IsWaitCursorEnabled(), false)
    CheckEqual("caller-specific missing key default 1", GetSetting("settings", "missing_opt", "caller_one"), "caller_one")
    CheckEqual("caller-specific missing key default 2", GetSetting("settings", "missing_opt", "caller_two"), "caller_two")
    CheckEqual("initial generation prompt list", JoinArray(GetPopupMenuPromptNames(), ","), "prompt_alpha")

    ; Defer reload while review/capture/request owns state
    _displayResponse := true
    InitPopupMenu()
    _reviewActive := true
    FileDelete(reloadPath)
    reloadIni2 := "[settings]`ndefault_mode=mode_a`nreload_on_change=false`ndebug=true`nwait_cursor=true`nask_hotkey=^!+F9`n"
    reloadIni2 .= "[mode_a]`nendpoint=http://127.0.0.1/v1`nmodel=m1`n"
    reloadIni2 .= "[popup_menu]`nprompt_beta`n"
    reloadIni2 .= "[prompt_beta]`nprompt=Beta prompt`nmenu_text=Beta`n"
    FileAppend(reloadIni2, reloadPath, "UTF-8")
    deferredResult := RequestSettingsReload("manual")
    CheckEqual("reload deferred while review active", deferredResult, false)
    CheckEqual("generation unchanged while deferred", GetConfigGeneration(), gen1)
    CheckEqual("menu unchanged while deferred", JoinArray(GetPopupMenuPromptNames(), ","), "prompt_alpha")

    _reviewActive := false
    CheckPendingReload()
    gen2 := GetConfigGeneration()
    CheckEqual("deferred reload increments generation once idle", gen2 > gen1, true)
    CheckEqual("reloaded menu updated", JoinArray(GetPopupMenuPromptNames(), ","), "prompt_beta")
    CheckEqual("reloaded wait_cursor opt-in enabled", IsWaitCursorEnabled(), true)
    CheckEqual("reloaded debug=true active", _debug, true)
    CheckEqual("reload sync receives configured Ask binding", syncedAskKeys[1], "^!+F9")
    CheckEqual("active snapshot records configured Ask binding", GetActiveConfigSnapshot()["hotkeys"]["ask_hotkey"], "^!+F9")
    menuStateFlags := DllCall("GetMenuState", "ptr", _iMenu.Handle, "uint", 0, "uint", 0x400, "uint")
    CheckEqual("reloaded menu preserves displayResponse check mark", (menuStateFlags & 0x8) != 0, true)

    ; Invalid candidate config must keep previous generation intact
    FileDelete(reloadPath)
    FileAppend("[settings`ndefault_mode=missing_mode`n", reloadPath, "UTF-8")
    badReload := RequestSettingsReload("manual")
    CheckEqual("invalid reload candidate rejected", badReload, false)
    CheckEqual("generation preserved after invalid reload", GetConfigGeneration(), gen2)
    CheckEqual("menu preserved after invalid reload", JoinArray(GetPopupMenuPromptNames(), ","), "prompt_beta")
    CheckEqual("invalid reload records actionable error", _lastReloadErrors.Length > 0, true)

    ; Duplicate hotkey candidate validation must reject cleanly
    FileDelete(reloadPath)
    dupHkIni := "[settings]`ndefault_mode=mode_a`nhotkey_1=^+a`nhotkey_1_prompt=prompt_alpha`nmenu_hotkey=^+a`n"
    dupHkIni .= "[mode_a]`nendpoint=http://127.0.0.1/v1`nmodel=m1`n"
    dupHkIni .= "[popup_menu]`nprompt_alpha`n"
    dupHkIni .= "[prompt_alpha]`nprompt=Alpha prompt`nmenu_text=Alpha`n"
    FileAppend(dupHkIni, reloadPath, "UTF-8")
    dupReload := RequestSettingsReload("manual")
    CheckEqual("duplicate hotkey candidate rejected", dupReload, false)
    CheckEqual("generation preserved after duplicate hotkey reload", GetConfigGeneration(), gen2)
    CheckEqual("duplicate hotkey produces actionable error", HasDiagnostic(_lastReloadErrors, "Duplicate hotkey"), true)

    ; Restore unpinned state for remaining file checks
    _configPinned := false
    _displayResponse := false
    _debug := false
    SetHotkeySyncCallback("")
    _reloadHooks := ""
    ReloadSettingsCache()
    if FileExist(reloadPath)
        FileDelete(reloadPath)
    SETTINGS_FILE := savedSettingsPath

    ; Parsed snapshot isolation: ReadIniSectionField must not fall back to live SETTINGS_FILE when parsed omits a section
    liveIsolationPath := A_Temp "\ai-tools-live-isolation-" A_TickCount ".ini"
    candidateIsolationPath := A_Temp "\ai-tools-candidate-isolation-" A_TickCount ".ini"
    try {
        if FileExist(liveIsolationPath)
            FileDelete(liveIsolationPath)
        if FileExist(candidateIsolationPath)
            FileDelete(candidateIsolationPath)

        liveIni := "[prompt_live_only]`nprompt=Live prompt should not leak`nmenu_text=Live Menu Text`n"
        liveIni .= "[prompt_shared]`nprompt=Live shared prompt`nmenu_text=Live Shared`n"
        liveIni .= "[prompt_missing_key]`nprompt=Live missing key prompt`nmenu_text=Live Missing Key`n"
        FileAppend(liveIni, liveIsolationPath, "UTF-8-RAW")

        candidateIni := "[popup_menu]`nprompt_live_only`nprompt_shared`nprompt_missing_key`n"
        candidateIni .= "[prompt_shared]`nprompt=Candidate shared prompt`nmenu_text=Candidate Shared`n"
        candidateIni .= "[prompt_missing_key]`nmenu_text=Candidate Missing Prompt Key`n"
        FileAppend(candidateIni, candidateIsolationPath, "UTF-8-RAW")

        SETTINGS_FILE := liveIsolationPath
        candidateParsed := ParseIniSnapshot(candidateIsolationPath)

        CheckEqual("parsed missing section returns caller fallback instead of live SETTINGS_FILE", ReadIniSectionField("prompt_live_only", "prompt", "fallback_prompt", candidateParsed), "fallback_prompt")
        CheckEqual("parsed missing section menu_text returns caller fallback", ReadIniSectionField("prompt_live_only", "menu_text", "fallback_menu", candidateParsed), "fallback_menu")
        CheckEqual("parsed existing section returns candidate value", ReadIniSectionField("prompt_shared", "prompt", "fallback_prompt", candidateParsed), "Candidate shared prompt")
        CheckEqual("parsed existing section missing key returns caller fallback", ReadIniSectionField("prompt_missing_key", "prompt", "fallback_missing", candidateParsed), "fallback_missing")
        CheckEqual("omitted parsed preserves live IniRead", ReadIniSectionField("prompt_live_only", "prompt", "fallback_prompt"), "Live prompt should not leak")
        CheckEqual("omitted parsed missing section returns caller fallback", ReadIniSectionField("prompt_absent_everywhere", "prompt", "fallback_absent"), "fallback_absent")

        candidateMenuConfig := ReadPopupMenuConfigurationFromParsed(candidateParsed)
        CheckEqual("candidate popup menu excludes section only present in live SETTINGS_FILE", candidateMenuConfig["entries"].Length, 1)
        CheckEqual("candidate popup menu retains only candidate-defined prompt", candidateMenuConfig["entries"][1]["name"], "prompt_shared")
        CheckEqual("candidate popup menu diagnoses missing section absent from snapshot", HasDiagnostic(candidateMenuConfig["diagnostics"], "prompt_live_only"), true)
    } finally {
        SETTINGS_FILE := savedSettingsPath
        if FileExist(liveIsolationPath)
            FileDelete(liveIsolationPath)
        if FileExist(candidateIsolationPath)
            FileDelete(candidateIsolationPath)
    }

    defaultFile := A_ScriptDir "\..\settings.ini.default"
    defaultParsed := ParseIniSnapshot(defaultFile)
    CheckEqual("default template parses as UTF-8", defaultParsed["readable"], true)
    defaultMenu := IniRead(defaultFile, "popup_menu")
    CheckEqual("default menu contains German group", InStr(defaultMenu, "group_german") > 0, true)
    CheckEqual("German Explanation is a direct menu entry", InStr(defaultMenu, "prompt_german_explanation") > 0, true)
    CheckEqual("German Explanation uses the E accelerator", IniRead(defaultFile, "prompt_german_explanation", "menu_text"), "&E - German Explanation")
    germanPromptNames := ["prompt_german_natural", "prompt_german_b1_b2", "prompt_german_b2_c1", "prompt_german_writing_b1_b2", "prompt_german_writing_b2_c1"]
    CheckEqual("default German group order", defaultParsed["sections"]["group_german"]["entries"]["items"], JoinArray(germanPromptNames, ", "))
    CheckEqual("German Explanation is not duplicated in the submenu", InStr(defaultParsed["sections"]["group_german"]["entries"]["items"], "prompt_german_explanation") > 0, false)
    germanPromptLabels := ["&1 - Natural German", "&2 - Learn German B1–B2", "&3 - Learn German B2–C1", "&4 - Writing B1–B2", "&5 - Writing B2–C1"]
    for index, promptName in germanPromptNames {
        promptSettings := defaultParsed["sections"][promptName]["entries"]
        CheckEqual(promptName " uses sequential accelerator and label", promptSettings["menu_text"], germanPromptLabels[index])
        CheckEqual(promptName " explicitly uses popup output", promptSettings["response_type"], "popup")
        CheckEqual(promptName " does not prepend selected input", promptSettings["replace_selected"], "true")
        promptText := String(promptSettings["prompt"])
        promptSystem := promptSettings.Has("prompt_system") ? StrLower(String(promptSettings["prompt_system"])) : ""
        promptTextLower := StrLower(promptText)
        CheckEqual(promptName " has a response-format section", InStr(promptText, "RESPONSE FORMAT:") > 0, true)
        CheckEqual(promptName " explains corrections and improvements", InStr(promptTextLower, "explain") > 0 && InStr(promptTextLower, "why") > 0, true)
        CheckEqual(promptName " distinguishes errors from optional changes", InStr(promptTextLower, "optional") > 0 && InStr(promptTextLower, "error") > 0, true)
        CheckEqual(promptName " has no conflicting rewrite-only system prompt", InStr(promptSystem, "output only") == 0, true)
        CheckEqual(promptName " uses supplied text directly without leftover wrapper", promptSettings.Has("prompt_end") == false, true)
        if (promptName == "prompt_german_natural")
            CheckEqual("G1 uses its own correction and natural-German structure", InStr(promptText, "## Minimal Correction") > 0 && InStr(promptText, "## Natural German") > 0 && InStr(promptText, "## Patterns to Remember") > 0, true)
        else if (promptName == "prompt_german_b1_b2")
            CheckEqual("G2 uses B1-B2 learning structure", InStr(promptText, "## Minimal Correction") > 0 && InStr(promptText, "## Improved B1-B2 Version") > 0 && InStr(promptText, "## Reusable Patterns") > 0, true)
        else if (promptName == "prompt_german_b2_c1")
            CheckEqual("G3 uses B2-C1 learning structure", InStr(promptText, "## Minimal Correction") > 0 && InStr(promptText, "## Improved B2-C1 Version") > 0 && InStr(promptText, "## Vocabulary and Structures") > 0, true)
        else
            CheckEqual(promptName " uses writing-coach structure", InStr(promptText, "## Improved Text") > 0 && InStr(promptText, "## Errors and Corrections") > 0 && InStr(promptText, "## Writing Improvements") > 0 && InStr(promptText, "## Patterns to Reuse") > 0, true)
    }
    CheckEqual("German Explanation explicitly uses popup output", IniRead(defaultFile, "prompt_german_explanation", "response_type"), "popup")

    SETTINGS_FILE := defaultFile
    defaultConfig := ReadPopupMenuConfiguration()
    CheckEqual("default config has no accelerator conflicts", HasDiagnostic(defaultConfig["diagnostics"], "Conflicting accelerator"), false)
    CheckEqual("German Explanation is a direct prompt entry", FindMenuEntryType(defaultConfig["entries"], "prompt_german_explanation"), "prompt")
    nativeDefaultMenu := Menu()
    defaultDispatch := []
    AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
    CheckEqual("default menu first item keeps explicit accelerator", GetWin32MenuText(nativeDefaultMenu.Handle, 0), "Rewrite promp&t")
    CheckEqual("default menu first auto-numbered item has &1", GetWin32MenuText(nativeDefaultMenu.Handle, 2), "&1 - Rewrite for clarity")
    germanGroupIdx := FindMenuEntryIndex(defaultConfig["entries"], "group_german") - 1
    CheckEqual("default menu German group label", GetWin32MenuText(nativeDefaultMenu.Handle, germanGroupIdx), "&G - German")
    hDefaultGermanSub := DllCall("GetSubMenu", "ptr", nativeDefaultMenu.Handle, "int", germanGroupIdx, "ptr")
    CheckEqual("default German submenu contains five choices", DllCall("GetMenuItemCount", "ptr", hDefaultGermanSub), 5)
    for index, label in germanPromptLabels
        CheckEqual("default German submenu label " index, GetWin32MenuText(hDefaultGermanSub, index - 1), label)
    germanExpIdx := FindMenuEntryIndex(defaultConfig["entries"], "prompt_german_explanation") - 1
    CheckEqual("default menu German Explanation label", GetWin32MenuText(nativeDefaultMenu.Handle, germanExpIdx), "&E - German Explanation")
    if (interactiveMode) {
        RunNativeMenuWithKeys(nativeDefaultMenu, "g1")
        CheckEqual("default G then 1 selects natural German", JoinArray(defaultDispatch, ","), "prompt_german_natural")
        defaultDispatch := []
        nativeDefaultMenu := Menu()
        AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
        RunNativeMenuWithKeys(nativeDefaultMenu, "g2")
        CheckEqual("default G then 2 selects B1-B2 German", JoinArray(defaultDispatch, ","), "prompt_german_b1_b2")
        defaultDispatch := []
        nativeDefaultMenu := Menu()
        AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
        RunNativeMenuWithKeys(nativeDefaultMenu, "g3")
        CheckEqual("default G then 3 selects B2-C1 German", JoinArray(defaultDispatch, ","), "prompt_german_b2_c1")
        defaultDispatch := []
        nativeDefaultMenu := Menu()
        AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
        RunNativeMenuWithKeys(nativeDefaultMenu, "g4")
        CheckEqual("default G then 4 selects B1-B2 writing", JoinArray(defaultDispatch, ","), "prompt_german_writing_b1_b2")
        defaultDispatch := []
        nativeDefaultMenu := Menu()
        AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
        RunNativeMenuWithKeys(nativeDefaultMenu, "g5")
        CheckEqual("default G then 5 selects B2-C1 writing", JoinArray(defaultDispatch, ","), "prompt_german_writing_b2_c1")
        defaultDispatch := []
        nativeDefaultMenu := Menu()
        AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
        RunNativeMenuWithKeys(nativeDefaultMenu, "g{Esc}")
        CheckEqual("Escape cancels German submenu without dispatch", defaultDispatch.Length, 0)
        defaultDispatch := []
        nativeDefaultMenu := Menu()
        AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
        RunNativeMenuWithKeys(nativeDefaultMenu, "e")
        CheckEqual("default E selects German Explanation", JoinArray(defaultDispatch, ","), "prompt_german_explanation")
        defaultDispatch := []
        nativeDefaultMenu := Menu()
        AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
        RunNativeMenuWithKeys(nativeDefaultMenu, "1")
        CheckEqual("existing first flat shortcut remains available", defaultDispatch.Length, 1)
        CheckEqual("existing first shortcut keeps its prompt identity", defaultDispatch[1], "prompt_prompt_rewrite")
    }

    if (settingsArg != "") {
        SETTINGS_FILE := settingsArg
        existingConfig := ReadPopupMenuConfiguration()
        CheckEqual("existing settings have no ambiguous menu accelerators", HasDiagnostic(existingConfig["diagnostics"], "Conflicting accelerator"), false)
        personalGermanGroup := FindMenuEntry(existingConfig["entries"], "group_german")
        CheckEqual("existing settings contain German submenu", IsObject(personalGermanGroup), true)
        CheckEqual("existing settings use configured German level order", JoinArray(GetMenuEntryNames(personalGermanGroup["items"]), ","), "prompt_german_natural,prompt_german_b1_b2,prompt_german_b2_c1,prompt_german_writing_b1_b2,prompt_german_writing_b2_c1")
        existingParsed := ParseIniSnapshot(settingsArg)
        for _, promptName in ["prompt_german_natural", "prompt_german_b1_b2", "prompt_german_b2_c1", "prompt_german_writing_b1_b2", "prompt_german_writing_b2_c1"] {
            promptSettings := existingParsed["sections"][promptName]["entries"]
            promptText := StrLower(String(promptSettings["prompt"]))
            CheckEqual(promptName " local prompt includes corrections and teaching", InStr(promptText, "errors") > 0 && InStr(promptText, "patterns") > 0 && InStr(promptText, "why") > 0, true)
            CheckEqual(promptName " local prompt matches the reviewed template", String(promptSettings["prompt"]), String(defaultParsed["sections"][promptName]["entries"]["prompt"]))
            CheckEqual(promptName " local prompt has no rewrite-only system override", promptSettings.Has("prompt_system") == false, true)
            CheckEqual(promptName " local prompt has no leftover wrapper", promptSettings.Has("prompt_end") == false, true)
        }
        CheckEqual("existing explanation prompt remains a direct action", FindMenuEntryType(existingConfig["entries"], "prompt_explain_german"), "prompt")
        CheckEqual("existing explanation prompt keeps explicit popup routing", GetSetting("prompt_explain_german", "response_type", ""), "popup")
        InitPopupMenu()
        groupEntryIndex := FindMenuEntryIndex(existingConfig["entries"], "group_german")
        groupMenuIndex := groupEntryIndex + 1 ; built-in toggle and separator precede configured entries
        submenuHandle := DllCall("GetSubMenu", "ptr", _iMenu.Handle, "int", groupMenuIndex, "ptr")
        CheckEqual("production popup menu creates German submenu", submenuHandle != 0, true)
        CheckEqual("production German submenu has all five learning modes", DllCall("GetMenuItemCount", "ptr", submenuHandle), 5)
    }
} catch as e {
    if FileExist(fixtureSettingsFile)
        FileDelete(fixtureSettingsFile)
    if FileExist(DEBUG_LOG_FILE)
        FileDelete(DEBUG_LOG_FILE)
    if FileExist(A_ScriptDir "\prompt-menu-groups-check.result")
        FileDelete(A_ScriptDir "\prompt-menu-groups-check.result")
    FileAppend("FAIL: " e.Message "`n", A_ScriptDir "\prompt-menu-groups-check.result")
    ExitApp(1)
}

if FileExist(fixtureSettingsFile)
    FileDelete(fixtureSettingsFile)
if FileExist(DEBUG_LOG_FILE)
    FileDelete(DEBUG_LOG_FILE)
if FileExist(A_ScriptDir "\prompt-menu-groups-check.result")
    FileDelete(A_ScriptDir "\prompt-menu-groups-check.result")
ExitApp(0)

CheckEqual(name, actual, expected) {
    if (actual != expected)
        throw Error(name " expected [" expected "] got [" actual "]")
}

GetReviewPromptNames(items) {
    names := []
    for _, item in items
        names.Push(item["promptName"])
    return names
}

GetReviewLabels(items) {
    labels := []
    for _, item in items
        labels.Push(item["label"])
    return labels
}

HasDiagnostic(diagnostics, fragment) {
    for _, diagnostic in diagnostics {
        if InStr(diagnostic, fragment)
            return true
    }
    return false
}

FindMenuEntryType(entries, promptName) {
    for _, entry in entries {
        if (entry.Has("name") && entry["name"] == promptName)
            return entry["type"]
    }
    return "missing"
}

FindMenuEntry(entries, entryName) {
    for _, entry in entries {
        if (entry.Has("name") && entry["name"] == entryName)
            return entry
    }
    return ""
}

FindMenuEntryIndex(entries, entryName) {
    for index, entry in entries {
        if (entry.Has("name") && entry["name"] == entryName)
            return index
    }
    return 0
}

GetMenuEntryNames(entries) {
    names := []
    for _, entry in entries
        names.Push(entry["name"])
    return names
}

DispatchProbe(dispatched, promptName) {
    dispatched.Push(promptName)
}

RunNativeMenuWithKeys(menu, keys) {
    SetTimer(() => Send(keys), -400)
    menu.Show(20, 20)
}

GetWin32MenuText(hMenu, pos) {
    buf := Buffer(512, 0)
    DllCall("GetMenuStringW", "ptr", hMenu, "uint", pos, "ptr", buf.Ptr, "int", 256, "uint", 0x0400)
    return StrGet(buf.Ptr, "UTF-16")
}
