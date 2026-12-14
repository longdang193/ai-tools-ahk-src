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
_viewerChecks := Map("selection", false, "selectAll", false, "noSelection", false)
clipboardSnapshot := ClipboardAll()
responseGui := ShowResponseWindow("marker_alpha selectable_word`nmarker_omega")
if !IsObject(responseGui)
    ExitApp(1)

try {
    browser := responseGui["IE"].Value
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
} finally {
    CloseResponseWindow(responseGui)
    A_Clipboard := clipboardSnapshot
}

passed := _viewerChecks["selection"] && _viewerChecks["selectAll"] && _viewerChecks["noSelection"]
ExitApp(passed ? 0 : 1)
