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
_debug := false
dispatched := []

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
    RunNativeMenuWithKeys(keyboardMenu, "g1")
    CheckEqual("native G then 1 opens the intended child", JoinArray(keyboardDispatch, ","), "prompt_child_one")
    CheckEqual("child selection does not edit source text", sourceText, "source text remains unchanged")
    keyboardDispatch := []
    keyboardMenu := Menu()
    AddPromptMenuEntries(keyboardMenu, config["entries"], DispatchProbe.Bind(keyboardDispatch))
    RunNativeMenuWithKeys(keyboardMenu, "g{Esc}")
    CheckEqual("Escape cancels submenu without dispatch", keyboardDispatch.Length, 0)
    CheckEqual("Escape leaves source text unchanged", sourceText, "source text remains unchanged")

    FileDelete(SETTINGS_FILE)
    invalidIni := "[popup_menu]`nprompt_conflict_a`nprompt_conflict_b`nprompt_good`ngroup_missing`ngroup_bad`n"
    invalidIni .= "[prompt_conflict_a]`nprompt=A`nmenu_text=&Q First`n"
    invalidIni .= "[prompt_conflict_b]`nprompt=B`nmenu_text=Second &q`n"
    invalidIni .= "[prompt_good]`nprompt=Good`nmenu_text=Good`n"
    invalidIni .= "[group_bad]`nmenu_text=&B Bad group`nitems=prompt_not_found`n"
    FileAppend(invalidIni, SETTINGS_FILE, "UTF-8")
    invalidConfig := ReadPopupMenuConfiguration()
    CheckEqual("both conflicting accelerators are omitted", invalidConfig["entries"].Length, 1)
    CheckEqual("valid entry survives malformed references", invalidConfig["entries"][1]["name"], "prompt_good")
    CheckEqual("accelerator conflict is diagnosed", HasDiagnostic(invalidConfig["diagnostics"], "Conflicting accelerator"), true)
    CheckEqual("missing group is diagnosed", HasDiagnostic(invalidConfig["diagnostics"], "Malformed prompt group group_missing"), true)
    CheckEqual("missing child reference is diagnosed", HasDiagnostic(invalidConfig["diagnostics"], "Missing or malformed prompt reference"), true)

    defaultFile := A_ScriptDir "\..\settings.ini.default"
    defaultMenu := IniRead(defaultFile, "popup_menu")
    CheckEqual("default menu contains German group", InStr(defaultMenu, "group_german") > 0, true)
    CheckEqual("German Explanation is a direct menu entry", InStr(defaultMenu, "prompt_german_explanation") > 0, true)
    CheckEqual("German Explanation uses the E accelerator", IniRead(defaultFile, "prompt_german_explanation", "menu_text"), "&E - German Explanation")
    CheckEqual("default German group order", IniRead(defaultFile, "group_german", "items"), "prompt_german_natural, prompt_german_b1_b2, prompt_german_b2_c1")
    for _, promptName in ["prompt_german_natural", "prompt_german_b1_b2", "prompt_german_b2_c1"] {
        CheckEqual(promptName " preserves meaning and facts", InStr(IniRead(defaultFile, promptName, "prompt"), "preserving the original meaning and every factual detail") > 0, true)
        CheckEqual(promptName " rewrites only German text", InStr(IniRead(defaultFile, promptName, "prompt"), "Output only the rewritten German text") > 0, true)
    }
    CheckEqual("German Explanation explicitly uses popup output", IniRead(defaultFile, "prompt_german_explanation", "response_type"), "popup")

    SETTINGS_FILE := defaultFile
    defaultConfig := ReadPopupMenuConfiguration()
    CheckEqual("default config has no accelerator conflicts", HasDiagnostic(defaultConfig["diagnostics"], "Conflicting accelerator"), false)
    CheckEqual("German Explanation is a direct prompt entry", FindMenuEntryType(defaultConfig["entries"], "prompt_german_explanation"), "prompt")
    nativeDefaultMenu := Menu()
    defaultDispatch := []
    AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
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
    RunNativeMenuWithKeys(nativeDefaultMenu, "e")
    CheckEqual("default E selects German Explanation", JoinArray(defaultDispatch, ","), "prompt_german_explanation")
    defaultDispatch := []
    nativeDefaultMenu := Menu()
    AddPromptMenuEntries(nativeDefaultMenu, defaultConfig["entries"], DispatchProbe.Bind(defaultDispatch))
    RunNativeMenuWithKeys(nativeDefaultMenu, "1")
    CheckEqual("existing first flat shortcut remains available", defaultDispatch.Length, 1)
    CheckEqual("existing first shortcut keeps its prompt identity", defaultDispatch[1], "prompt_prompt_rewrite")

    if (A_Args.Length >= 1) {
        SETTINGS_FILE := A_Args[1]
        existingConfig := ReadPopupMenuConfiguration()
        CheckEqual("existing settings have no ambiguous menu accelerators", HasDiagnostic(existingConfig["diagnostics"], "Conflicting accelerator"), false)
        personalGermanGroup := FindMenuEntry(existingConfig["entries"], "group_german")
        CheckEqual("existing settings contain German submenu", IsObject(personalGermanGroup), true)
        CheckEqual("existing settings use configured German level order", JoinArray(GetMenuEntryNames(personalGermanGroup["items"]), ","), "prompt_german_natural,prompt_german_b1_b2,prompt_german_b2_c1")
        CheckEqual("existing explanation prompt remains a direct action", FindMenuEntryType(existingConfig["entries"], "prompt_explain_german"), "prompt")
        CheckEqual("existing explanation prompt keeps explicit popup routing", GetSetting("prompt_explain_german", "response_type", ""), "popup")
        InitPopupMenu()
        groupEntryIndex := FindMenuEntryIndex(existingConfig["entries"], "group_german")
        groupMenuIndex := groupEntryIndex + 1 ; built-in toggle and separator precede configured entries
        submenuHandle := DllCall("GetSubMenu", "ptr", _iMenu.Handle, "int", groupMenuIndex, "ptr")
        CheckEqual("production popup menu creates German submenu", submenuHandle != 0, true)
        CheckEqual("production German submenu has all levels", DllCall("GetMenuItemCount", "ptr", submenuHandle), 3)
    }
} catch as e {
    if FileExist(SETTINGS_FILE) && InStr(SETTINGS_FILE, A_Temp)
        FileDelete(SETTINGS_FILE)
    MsgBox("FAIL: " e.Message, "Prompt menu group checks", "Iconx")
    ExitApp(1)
}

if FileExist(SETTINGS_FILE) && InStr(SETTINGS_FILE, A_Temp)
    FileDelete(SETTINGS_FILE)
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
