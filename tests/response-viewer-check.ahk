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

RESPONSE_WINDOW_WIDTH := 800
RESPONSE_WINDOW_HEIGHT := 480
RESPONSE_BUTTON_WIDTH := 80
RESPONSE_BUTTON_OFFSET := 40
RESPONSE_GUI_MARGIN_RIGHT := 30
RESPONSE_GUI_MARGIN_BOTTOM := 55
MSGBOX_ERROR := 16
_activeWin := 0
_debug := false
DEBUG_LOG_FILE := A_ScriptDir "\response-viewer-check.log"
_viewerChecks := Map(
    "selection", false,
    "fontSize", false,
    "selectAll", false,
    "noSelection", false,
    "multiWindow", false,
    "idempotentClose", false,
    "partialFailure", false,
    "repeatedCycles", false,
    "cssCache", false,
    "cursorOptIn", false
)
clipboardSnapshot := ClipboardAll()
responseGui := ""
responseGui2 := ""

try {
    ; Verify cache invalidation before supplying the application's stylesheet.
    css1 := GetResponseCSS()
    InvalidateResponseCSSCache()
    css2 := GetResponseCSS()
    _viewerChecks["cssCache"] := (css1 == css2) && (!FileExist(A_ScriptDir "\res\style.css") || StrLen(css1) > 0)
    _responseCssCache := FileRead(A_ScriptDir "\..\res\style.css")

    responseGui := CreateResponseViewer("marker_alpha selectable_word`nmarker_omega")
    if !IsObject(responseGui)
        throw Error("Failed to create primary response viewer")
    if (GetActiveResponseViewerCount() != 1 || GetResponseHotkeyRefCount("^a") != 1 || GetResponseHotkeyRefCount("^c") != 1)
        throw Error("Expected 1 active viewer and refcount 1 for ^a/^c")

    browser := responseGui["IE"].Value
    actualFontSize := browser.document.body.currentStyle.fontSize
    expectedFontSize := RESPONSE_FONT_SIZE "px"
    _viewerChecks["fontSize"] := actualFontSize == expectedFontSize
    if !_viewerChecks["fontSize"]
        throw Error("Response text font size expected " expectedFontSize ", got " actualFontSize)
    range := browser.document.body.createTextRange()
    range.findText("marker_alpha")
    range.select()
    CopyResponseSelection(browser)
    _viewerChecks["selection"] := A_Clipboard == "marker_alpha"

    SelectResponseText(browser)
    CopyResponseSelection(browser)
    _viewerChecks["selectAll"] := InStr(A_Clipboard, "marker_alpha") && InStr(A_Clipboard, "marker_omega")

    A_Clipboard := "__response_viewer_clipboard_sentinel__"
    range := browser.document.body.createTextRange()
    range.collapse(true)
    range.select()
    CopyResponseSelection(browser)
    _viewerChecks["noSelection"] := A_Clipboard == "__response_viewer_clipboard_sentinel__"

    ; Multiple independent response windows
    responseGui2 := CreateResponseViewer("second_window_marker")
    if !IsObject(responseGui2)
        throw Error("Failed to create second independent response viewer")
    if (GetActiveResponseViewerCount() != 2 || GetResponseHotkeyRefCount("^a") != 2 || GetResponseHotkeyRefCount("^c") != 2)
        throw Error("Expected 2 active viewers and refcount 2")
    browser2 := responseGui2["IE"].Value
    SelectResponseText(browser2)
    CopyResponseSelection(browser2)
    secondOk := InStr(A_Clipboard, "second_window_marker") && !InStr(A_Clipboard, "marker_alpha")

    CloseResponseWindow(responseGui)
    responseGui := ""
    if (GetActiveResponseViewerCount() != 1 || GetResponseHotkeyRefCount("^a") != 1 || GetResponseHotkeyRefCount("^c") != 1)
        throw Error("Closing first viewer corrupted second viewer tracking")
    if (GetPooledResponseViewerCount() != 1)
        throw Error("Closed viewer was not returned to the reuse pool")
    _viewerChecks["multiWindow"] := secondOk

    ; Partial init failure while another viewer is active must leave existing viewer intact
    threw := false
    try {
        CreateResponseViewer("partial fail with sibling", Map("failAt", "hotkey_c"))
    } catch {
        threw := true
    }
    if (!threw || GetActiveResponseViewerCount() != 1 || GetResponseHotkeyRefCount("^a") != 1 || GetResponseHotkeyRefCount("^c") != 1)
        throw Error("Partial init failure affected sibling viewer resources")

    CloseResponseWindow(responseGui2)
    ; Idempotent second close must not throw
    CloseResponseWindow(responseGui2)
    responseGui2 := ""
    _viewerChecks["idempotentClose"] := (GetActiveResponseViewerCount() == 0 && GetPooledResponseViewerCount() == 2 && GetResponseHotkeyRefCount("^a") == 0 && GetResponseHotkeyRefCount("^c") == 0)

    ; Partial initialization failures across every acquisition stage
    for _, stage in ["gui", "activex", "prepare_document", "write", "before_hotkeys", "hotkey_a", "hotkey_c", "show"] {
        stageThrew := false
        try {
            CreateResponseViewer("fail at " stage, Map("failAt", stage))
        } catch {
            stageThrew := true
        }
        if (!stageThrew)
            throw Error("Expected failure at stage " stage)
        if (GetActiveResponseViewerCount() != 0 || GetResponseHotkeyRefCount("^a") != 0 || GetResponseHotkeyRefCount("^c") != 0)
            throw Error("Leaked viewer resources after partial failure at stage " stage)
        if (GetPooledResponseViewerCount() != 2)
            throw Error("Partial failure grew the pool beyond peak active viewers")
    }
    _viewerChecks["partialFailure"] := true

    ; Repeated open/close cycles must not accumulate registered viewers or hotkey refcounts
    userObjectsBeforeCycles := GetGuiResourceCount(1)
    loop 30 {
        g := CreateResponseViewer("cycle " A_Index)
        cycleText := g["IE"].Value.document.body.innerText
        if !InStr(cycleText, "cycle " A_Index)
            throw Error("Reused viewer did not render current response at cycle " A_Index)
        if (InStr(cycleText, "marker_alpha") || InStr(cycleText, "second_window_marker"))
            throw Error("Reused viewer retained a prior response after Close")
        if (A_Index > 1 && InStr(cycleText, "cycle " (A_Index - 1)))
            throw Error("Reused viewer retained prior response content at cycle " A_Index)
        if (GetActiveResponseViewerCount() != 1)
            throw Error("Expected 1 active viewer during cycle " A_Index)
        CloseResponseWindow(g)
        if (GetActiveResponseViewerCount() != 0 || GetResponseHotkeyRefCount("^a") != 0 || GetResponseHotkeyRefCount("^c") != 0)
            throw Error("Resources remained after closing cycle " A_Index)
        if (GetPooledResponseViewerCount() != 2)
            throw Error("Repeated close grew the viewer pool after warm-up")
    }
    Sleep 100
    userObjectsAfterCycles := GetGuiResourceCount(1)
    if (userObjectsAfterCycles > userObjectsBeforeCycles)
        throw Error("Closed ActiveX viewers leaked USER objects: before=" userObjectsBeforeCycles ", after=" userObjectsAfterCycles)
    _viewerChecks["repeatedCycles"] := true

    ; Cursor ownership safety
    if (IsSystemCursorOwned() || RestoreCursor() != false)
        throw Error("RestoreCursor should be a no-op when cursor is not owned")
    SuppressNextWaitCursor(true)
    if (SetSystemCursor("wait") != false || IsSystemCursorOwned())
        throw Error("Suppressed wait cursor must not modify or claim ownership")
    _viewerChecks["cursorOptIn"] := true
} catch as e {
    FileAppend("FAIL: " e.Message "`n", A_ScriptDir "\response-viewer-check.result")
    if IsObject(responseGui)
        try CloseResponseWindow(responseGui)
    if IsObject(responseGui2)
        try CloseResponseWindow(responseGui2)
    CloseAllResponseWindows()
    A_Clipboard := clipboardSnapshot
    ExitApp(1)
} finally {
    if IsObject(responseGui)
        try CloseResponseWindow(responseGui)
    if IsObject(responseGui2)
        try CloseResponseWindow(responseGui2)
    CloseAllResponseWindows()
    A_Clipboard := clipboardSnapshot
}

if (GetActiveResponseViewerCount() != 0 || GetPooledResponseViewerCount() != 0) {
    FileAppend("FAIL: application shutdown left active or pooled viewers`n", A_ScriptDir "\response-viewer-check.result")
    ExitApp(1)
}

passed := true
failedChecks := []
for name, ok in _viewerChecks {
    passed := passed && ok
    if !ok
        failedChecks.Push(name)
}
if (!passed)
    FileAppend("FAIL: viewer checks returned false: " JoinArray(failedChecks, ", ") "`n", A_ScriptDir "\response-viewer-check.result")
else if FileExist(A_ScriptDir "\response-viewer-check.result")
    FileDelete(A_ScriptDir "\response-viewer-check.result")
ExitApp(passed ? 0 : 1)

GetGuiResourceCount(resourceType) {
    processHandle := DllCall("GetCurrentProcess", "Ptr")
    return DllCall("GetGuiResources", "Ptr", processHandle, "UInt", resourceType, "UInt")
}
