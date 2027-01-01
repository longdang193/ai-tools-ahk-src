#Include %A_LineFile%\..\Appearance.ahk

global _vocabChromeBridge := ""
global _vocabChromeManaging := false
global _vocabChromeStartupRetry := ""
global _vocabChromeTranslator := "", _vocabChromeTranslationCancel := ""

; Local one-shot bridge, no network listener or clipboard. Online translation is separate.
VocabRegisterChromeBridge() {
    global _vocabChromeBridge
    if IsObject(_vocabChromeBridge)
        return
    _vocabChromeBridge := Gui("+ToolWindow", "AI Tools Vocabulary Capture Bridge v1")
    OnMessage(0x4A, VocabChromeCopyData)
}

VocabChromePayload(payload) {
    if !(payload is Map) || payload.Count != 5 || payload.Get("type", "") != "mine"
        return ""
    sentence := payload.Get("sentence", ""), expression := payload.Get("expression", "")
    start := payload.Get("start", -1), end := payload.Get("end", -1)
    if Type(sentence) != "String" || Type(expression) != "String" || Type(start) != "Integer" || Type(end) != "Integer"
        return ""
    if Trim(sentence) = "" || Trim(expression) = "" || StrLen(sentence) > 4000 || StrLen(expression) > 300
        return ""
    if start < 0 || end <= start || end > StrLen(sentence) || StrCompare(SubStr(sentence, start+1, end-start), expression, true) != 0
        return ""
    return Map("sentence", sentence, "selected", expression, "verified", false, "prefill", true, "captionVerified", true)
}

VocabChromeCopyData(wParam, lParam, msg, hwnd) {
    global _vocabChromeBridge, _vocabChromeManaging, _vocabModal, _vocabBusy, _vocabChromeTranslator, _vocabCaptureDispatch
    if !IsObject(_vocabChromeBridge) || hwnd != _vocabChromeBridge.Hwnd
        return
    Critical("On")
    if !lParam
        return 0
    tag := NumGet(lParam, 0, "UPtr")
    if tag != 0x56434D31 && tag != 0x56434D32
        return 0
    size := NumGet(lParam, A_PtrSize, "UInt")
    ptr := NumGet(lParam, 2*A_PtrSize, "Ptr")
    if !ptr || size < 4 || size > 65536 || Mod(size, 2) || NumGet(ptr, size-2, "UShort") != 0
        return 0
    if tag = 0x56434D32 {
        try {
            json := StrGet(ptr, size//2-1, "UTF-16")
            return IsObject(_vocabChromeTranslator) ? _vocabChromeTranslator.Call(Jxon_Load(&json,"strict",true)) : 0
        } catch
            return 0
    }
    if _vocabChromeManaging || (IsSet(_vocabCaptureDispatch) && _vocabCaptureDispatch) || _vocabBusy || IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return 2
    try {
        json := StrGet(ptr, size//2-1, "UTF-16")
        payload := VocabChromePayload(Jxon_Load(&json))
        if !IsObject(payload)
            return 0
        ; Keep Chrome focused so Space resumes playback immediately.
        VocabShow(payload, false, true, false)
        return 1
    } catch {
        return 0
    }
}

; The registry registration is the single opt-in flag. No separate INI, update
; script, service or polling. Disabled installations do no compile/file I/O.
VocabChromeContext(root := "", key := "", source := "") {
    if root = "" {
        localDir := EnvGet("LOCALAPPDATA")
        if localDir = ""
            throw Error("Windows local application data folder is unavailable.")
        root := localDir "\AI-Tools\SubtitleMineBridge"
    }
    if key = ""
        key := "HKCU\Software\Google\Chrome\NativeMessagingHosts\io.vocabularycapture.subtitle_mine"
    if source = ""
        source := A_ScriptDir "\chrome-bridge\NativeHost.cs"
    return Map("root", root, "key", key, "source", source,
        "exe", root "\SubtitleMineBridge.exe", "manifest", root "\host.json", "receipt", root "\host.receipt.json")
}

VocabChromeRegistered(ctx := "") {
    if !IsObject(ctx)
        ctx := VocabChromeContext()
    return StrCompare(RegRead(ctx["key"], "", ""), ctx["manifest"], false) = 0
}

VocabChromeHash(path) {
    ; These are small local application files, not user data. SHA-256 also
    ; catches a corrupt or replaced executable, independent of file times.
    bytes := FileRead(path, "RAW"), digest := Buffer(32), algorithm := 0
    if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "ptr*", &algorithm, "wstr", "SHA256", "ptr", 0, "uint", 0, "int")
        throw Error("Windows could not initialize SHA-256.")
    try {
        if DllCall("bcrypt\BCryptHash", "ptr", algorithm, "ptr", 0, "uint", 0,
            "ptr", bytes.Ptr, "uint", bytes.Size, "ptr", digest.Ptr, "uint", digest.Size, "int")
            throw Error("Windows could not verify the bridge file.")
    } finally DllCall("bcrypt\BCryptCloseAlgorithmProvider", "ptr", algorithm, "uint", 0)
    hex := ""
    Loop digest.Size
        hex .= Format("{:02x}", NumGet(digest, A_Index-1, "UChar"))
    return hex
}

VocabChromeWriteAtomic(path, text) {
    temp := path "." DllCall("GetCurrentProcessId", "uint") ".tmp"
    try {
        f := FileOpen(temp, "w", "UTF-8-RAW")
        try f.Write(text)
        finally f.Close()
        if !DllCall("MoveFileExW", "str", temp, "str", path, "uint", 9, "int")
            throw OSError(A_LastError)
    } finally {
        if FileExist(temp)
            try FileDelete(temp)
    }
}

VocabChromeManifest(ctx) {
    return Jxon_Dump(Map("name", "io.vocabularycapture.subtitle_mine",
        "description", "Subtitle Mine to AI Tools Vocabulary Capture",
        "path", ctx["exe"], "type", "stdio",
        "allowed_origins", ["chrome-extension://jmndlcenklhmlgfgdidiebglicgnaocj/"]))
}

VocabChromeCompile(ctx, temp) {
    compiler := A_WinDir "\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    if !FileExist(compiler)
        compiler := A_WinDir "\Microsoft.NET\Framework\v4.0.30319\csc.exe"
    if !FileExist(compiler)
        throw Error("Windows .NET Framework compiler is unavailable.")
    ; Only fixed local application paths; never pass captured text or a shell.
    q := Chr(34)
    exitCode := RunWait(q compiler q " /nologo /target:exe /optimize+ /r:System.Web.Extensions.dll /out:" q temp q " " q ctx["source"] q, , "Hide")
    if exitCode != 0 || !FileExist(temp)
        throw Error("Chrome bridge compilation failed. The previous bridge was not replaced.")
}

; Distinguish an exhausted replacement-lock wait from unrelated I/O errors.
class VocabChromeHostLockedError extends OSError {
}

VocabChromeReplaceExe(ctx, temp, sourceHash) {
    ; Windows can report access denied (5) for a running native host, even
    ; though replacement succeeds immediately when it exits. A cost-free
    ; context preflight may now wait locally for startup before exiting.
    ; Bound this repair wait; never replace the previous executable with an
    ; unverified/stale build or delete it on failure.
    deadline := DllCall("GetTickCount64", "uint64") + 3000
    loop {
        if VocabChromeHash(ctx["source"]) != sourceHash
            throw Error("AI Tools changed during the bridge build. Retry after updating.")
        if DllCall("MoveFileExW", "str", temp, "str", ctx["exe"], "uint", 9, "int")
            return
        err := A_LastError
        remaining := deadline - DllCall("GetTickCount64", "uint64")
        if err != 5 && err != 32 && err != 33
            throw OSError(err)
        if remaining <= 0
            throw VocabChromeHostLockedError(err)
        Sleep(Min(50, remaining))
    }
}

VocabChromeEnsureInstalled(ctx := "", compile := VocabChromeCompile) {
    if !IsObject(ctx)
        ctx := VocabChromeContext()
    registration := RegRead(ctx["key"], "", "")
    if registration != "" && StrCompare(registration, ctx["manifest"], false) != 0
        throw Error("A different Chrome bridge registration exists. It was not overwritten.")
    if !FileExist(ctx["source"])
        throw Error("Chrome bridge source is missing. Update AI Tools from its repository.")
    sourceHash := VocabChromeHash(ctx["source"])
    manifest := VocabChromeManifest(ctx)
    receipt := ""
    if FileExist(ctx["receipt"]) {
        try {
            json := FileRead(ctx["receipt"], "UTF-8")
            receipt := Jxon_Load(&json)
        }
    }
    current := receipt is Map && receipt.Get("source", "") = sourceHash
        && FileExist(ctx["exe"]) && FileGetSize(ctx["exe"]) > 0 && FileGetSize(ctx["exe"]) <= 1048576
        && receipt.Get("exe", "") = VocabChromeHash(ctx["exe"])
    if !current {
        DirCreate(ctx["root"])
        temp := ctx["root"] "\bridge-" DllCall("GetCurrentProcessId", "uint") ".exe"
        try {
            compile.Call(ctx, temp)
            if !FileExist(temp) || FileGetSize(temp) = 0
                throw Error("Chrome bridge build produced no executable.")
            exeHash := VocabChromeHash(temp)
            VocabChromeReplaceExe(ctx, temp, sourceHash)
            VocabChromeWriteAtomic(ctx["receipt"], Jxon_Dump(Map("source", sourceHash, "exe", exeHash)))
        } finally {
            if FileExist(temp)
                try FileDelete(temp)
        }
    }
    if !FileExist(ctx["manifest"]) || StrCompare(FileRead(ctx["manifest"], "UTF-8"), manifest, true) != 0
        VocabChromeWriteAtomic(ctx["manifest"], manifest)
    if !VocabChromeRegistered(ctx)
        RegWrite(ctx["manifest"], "REG_SZ", ctx["key"])
    return !current
}

VocabChromeCancelStartupRetry() {
    global _vocabChromeStartupRetry
    if IsObject(_vocabChromeStartupRetry)
        SetTimer(_vocabChromeStartupRetry, 0)
    _vocabChromeStartupRetry := ""
}

VocabChromeEnable(ctx := "", compile := VocabChromeCompile) {
    global _vocabChromeManaging
    if _vocabChromeManaging
        throw Error("Chrome integration is already being updated.")
    _vocabChromeManaging := true
    try {
        VocabChromeEnsureInstalled(ctx, compile)
        VocabRegisterChromeBridge()
        VocabChromeCancelStartupRetry()
    } finally _vocabChromeManaging := false
}

VocabChromeDisable(ctx := "") {
    global _vocabChromeBridge, _vocabChromeManaging, _vocabChromeTranslationCancel
    if _vocabChromeManaging
        throw Error("Chrome integration is already being updated.")
    _vocabChromeManaging := true
    try {
        if !IsObject(ctx)
            ctx := VocabChromeContext()
        if VocabChromeRegistered(ctx)
            RegDeleteKey(ctx["key"])
        VocabChromeCancelStartupRetry()
        if IsObject(_vocabChromeTranslationCancel)
            _vocabChromeTranslationCancel.Call()
        if IsObject(_vocabChromeBridge) {
            OnMessage(0x4A, VocabChromeCopyData, 0)
            _vocabChromeBridge.Destroy()
            _vocabChromeBridge := ""
        }
    } finally _vocabChromeManaging := false
}

VocabChromeStartup(ctx := "", enable := VocabChromeEnable, retryMs := 30000) {
    global _vocabChromeBridge, _vocabChromeManaging, _vocabChromeStartupRetry
    ; Existing releases with an installed bridge are automatically adopted.
    ; No registration means disabled: do not create files or a receiver.
    ; A completed manual repair or disable also cancels a pending retry.
    if _vocabChromeManaging || IsObject(_vocabChromeBridge)
        return
    try {
        if VocabChromeRegistered(ctx)
            enable.Call(ctx)
    } catch as e {
        if (e is VocabChromeHostLockedError) && retryMs>0 {
            ; An old native helper can run until its pipe deadline (~28s).
            ; Try local installation once after that deadline, not a paid
            ; operation. Recheck registration and receiver at execution.
            VocabChromeCancelStartupRetry()
            _vocabChromeStartupRetry := VocabChromeStartupRetry.Bind(ctx,enable)
            SetTimer(_vocabChromeStartupRetry,-retryMs)
        } else
            TrayTip("Chrome subtitle mining could not start. Repair it in Vocabulary Capture Settings.", "AI Tools")
    }
}

VocabChromeStartupRetry(ctx,enable) {
    global _vocabChromeStartupRetry
    _vocabChromeStartupRetry := ""
    VocabChromeStartup(ctx,enable,0)
}

VocabChromeSettingsStatus(ctx := "") {
    global _vocabChromeBridge
    registered := VocabChromeRegistered(ctx)
    if IsObject(_vocabChromeBridge) && registered
        return "Chrome subtitle mining: Enabled"
    if registered
        return "Chrome subtitle mining: Repair needed"
    return "Chrome subtitle mining: Disabled"
}

VocabChromeSettingsAction(enable, status, ctx := "") {
    try {
        if enable
            VocabChromeEnable(ctx)
        else
            VocabChromeDisable(ctx)
        status.Text := VocabChromeSettingsStatus(ctx)
    } catch as e
        status.Text := "Chrome bridge: " e.Message
}

; One shared settings control group, available inside Vocabulary Capture and
; directly from the existing AI Tools tray menu without contacting Anki.
VocabChromeSettingsControls(gui, ctx := "") {
    status := gui.AddText("xm w480 h36", VocabChromeSettingsStatus(ctx))
    enable := gui.AddButton("xm w230", "Enable / repair Chrome integration")
    disable := gui.AddButton("x+8 w160", "Disable integration")
    enable.OnEvent("Click", (*) => VocabChromeSettingsAction(true, status, ctx))
    disable.OnEvent("Click", (*) => VocabChromeSettingsAction(false, status, ctx))
    return Map("status", status, "enable", enable, "disable", disable)
}

VocabChromeSettingsDialog(*) {
    static g := "", controls := ""
    if !IsObject(g) {
        g := Gui("+AlwaysOnTop +ToolWindow", "AI Tools - Chrome subtitle mining")
        g.SetFont("s10", "Segoe UI")
        g.AddText("xm w480", "Connect Subtitle Mine for Chrome to your existing Vocabulary Capture. Changes apply immediately.")
        controls := VocabChromeSettingsControls(g)
        g.AddButton("xm w100 Default", "Close").OnEvent("Click", (*) => g.Hide())
        g.OnEvent("Close", (*) => (g.Hide(), 1))
        g.OnEvent("Escape", (*) => (g.Hide(), 1))
    }
    controls["status"].Text := VocabChromeSettingsStatus()
    UIThemeApply(g)
    g.Show()
}
