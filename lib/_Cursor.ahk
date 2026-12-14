; Source:   Serenity - https://autohotkey.com/board/topic/32608-changing-the-system-cursor/
; Modified: iseahound - https://www.autohotkey.com/boards/viewtopic.php?t=75867
; MIT - https://github.com/iseahound/SetSystemCursor

global _cursorOwned := false
global _suppressNextWaitCursor := false

SuppressNextWaitCursor(suppress := true) {
    global _suppressNextWaitCursor
    _suppressNextWaitCursor := !!suppress
}

IsSystemCursorOwned() {
    global _cursorOwned
    return _cursorOwned
}

SetSystemCursor(Cursor := "", cx := 0, cy := 0) {
    global _cursorOwned, _suppressNextWaitCursor

    if (_suppressNextWaitCursor) {
        _suppressNextWaitCursor := false
        return false
    }

    static SystemCursors := Map("APPSTARTING", 32650, "ARROW", 32512, "CROSS", 32515, "HAND", 32649, "HELP", 32651, "IBEAM", 32513, "NO", 32648,
                            "SIZEALL", 32646, "SIZENESW", 32643, "SIZENS", 32645, "SIZENWSE", 32642, "SIZEWE", 32644, "UPARROW", 32516, "WAIT", 32514)

    if (Cursor = "") {
       AndMask := Buffer(128, 0xFF), XorMask := Buffer(128, 0)
       applied := false

       for CursorName, CursorID in SystemCursors {
          CursorHandle := DllCall("CreateCursor", "ptr", 0, "int", 0, "int", 0, "int", 32, "int", 32, "ptr", AndMask, "ptr", XorMask, "ptr")
          if (CursorHandle) {
             if DllCall("SetSystemCursor", "ptr", CursorHandle, "int", CursorID) ; calls DestroyCursor on success
                applied := true
             else
                DllCall("DestroyCursor", "ptr", CursorHandle)
          }
       }
       if (applied)
          _cursorOwned := true
       return applied
    }

    if (Cursor ~= "^(IDC_)?(?i:AppStarting|Arrow|Cross|Hand|Help|IBeam|No|SizeAll|SizeNESW|SizeNS|SizeNWSE|SizeWE|UpArrow|Wait)$") {
       Cursor := RegExReplace(Cursor, "^IDC_")

       if !(CursorShared := DllCall("LoadCursor", "ptr", 0, "ptr", SystemCursors[StrUpper(Cursor)], "ptr"))
          throw Error("Error: Invalid cursor name")

       applied := false
       for CursorName, CursorID in SystemCursors {
          CursorHandle := DllCall("CopyImage", "ptr", CursorShared, "uint", 2, "int", cx, "int", cy, "uint", 0, "ptr")
          if (CursorHandle) {
             if DllCall("SetSystemCursor", "ptr", CursorHandle, "int", CursorID) ; calls DestroyCursor on success
                applied := true
             else
                DllCall("DestroyCursor", "ptr", CursorHandle)
          }
       }
       if (applied)
          _cursorOwned := true
       return applied
    }

    resolvedPath := Cursor
    if (!FileExist(resolvedPath) && FileExist(A_ScriptDir "\" Cursor))
       resolvedPath := A_ScriptDir "\" Cursor

    if FileExist(resolvedPath) {
       SplitPath resolvedPath,,, &Ext:="" ; auto-detect type
       if !(uType := (Ext = "ani" || Ext = "cur") ? 2 : (Ext = "ico") ? 1 : 0)
          throw Error("Error: Invalid file type")

       applied := false
       if (Ext = "ani") {
          for CursorName, CursorID in SystemCursors {
             CursorHandle := DllCall("LoadImage", "ptr", 0, "str", resolvedPath, "uint", uType, "int", cx, "int", cy, "uint", 0x10, "ptr")
             if (!CursorHandle)
                throw Error("Error: Corrupted file")
             if DllCall("SetSystemCursor", "ptr", CursorHandle, "int", CursorID) ; calls DestroyCursor on success
                applied := true
             else
                DllCall("DestroyCursor", "ptr", CursorHandle)
          }
       } else {
          if !(CursorShared := DllCall("LoadImage", "ptr", 0, "str", resolvedPath, "uint", uType, "int", cx, "int", cy, "uint", 0x8010, "ptr"))
             throw Error("Error: Corrupted file")

          for CursorName, CursorID in SystemCursors {
             CursorHandle := DllCall("CopyImage", "ptr", CursorShared, "uint", 2, "int", 0, "int", 0, "uint", 0, "ptr")
             if (CursorHandle) {
                if DllCall("SetSystemCursor", "ptr", CursorHandle, "int", CursorID) ; calls DestroyCursor on success
                   applied := true
                else
                   DllCall("DestroyCursor", "ptr", CursorHandle)
             }
          }
       }
       if (applied)
          _cursorOwned := true
       return applied
    }

    throw Error("Error: Invalid file path or cursor name")
 }

 RestoreCursor(force := false) {
    global _cursorOwned
    if (!force && !_cursorOwned)
       return false
    ok := DllCall("SystemParametersInfo", "uint", SPI_SETCURSORS := 0x57, "uint", 0, "ptr", 0, "uint", 0)
    _cursorOwned := false
    return !!ok
 }