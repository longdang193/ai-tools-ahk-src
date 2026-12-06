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

HotIfWinActive("ahk_id " responseGui.Hwnd)
HotKey("^F9", SetClipboardSentinel)
HotKey("^F10", CheckSelectedCopy)
HotKey("^F11", CheckSelectAllCopy)
HotKey("^F12", CheckNoSelectionCopy)
HotIfWinActive()

try {
    WinWaitClose("ahk_id " responseGui.Hwnd)
} finally {
    HotIfWinActive("ahk_id " responseGui.Hwnd)
    HotKey("^F9", "Off")
    HotKey("^F10", "Off")
    HotKey("^F11", "Off")
    HotKey("^F12", "Off")
    HotIfWinActive()
    A_Clipboard := clipboardSnapshot
}

passed := _viewerChecks["selection"] && _viewerChecks["selectAll"] && _viewerChecks["noSelection"]
ExitApp(passed ? 0 : 1)

SetClipboardSentinel(*) {
    A_Clipboard := "__response_viewer_clipboard_sentinel__"
    ToolTip("No-selection check armed: click blank response space, press Ctrl+C, then Ctrl+F12.")
    SetTimer(() => ToolTip(), -5000)
}

CheckSelectedCopy(*) {
    global _viewerChecks
    copied := A_Clipboard
    _viewerChecks["selection"] := InStr(copied, "marker_alpha") && !InStr(copied, "marker_omega")
    ToolTip(_viewerChecks["selection"] ? "Selected-text copy passed." : "Selected-text copy failed.")
    SetTimer(() => ToolTip(), -2000)
}

CheckSelectAllCopy(*) {
    global _viewerChecks
    copied := A_Clipboard
    _viewerChecks["selectAll"] := InStr(copied, "marker_alpha") && InStr(copied, "marker_omega")
    ToolTip(_viewerChecks["selectAll"] ? "Select-all copy passed." : "Select-all copy failed.")
    SetTimer(() => ToolTip(), -2000)
}

CheckNoSelectionCopy(*) {
    global _viewerChecks
    _viewerChecks["noSelection"] := A_Clipboard == "__response_viewer_clipboard_sentinel__"
    ToolTip(_viewerChecks["noSelection"] ? "No-selection clipboard check passed." : "No-selection clipboard check failed.")
    SetTimer(() => ToolTip(), -2000)
}
