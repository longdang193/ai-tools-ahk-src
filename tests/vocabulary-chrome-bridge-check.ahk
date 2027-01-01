#Requires AutoHotkey v2.0
#Include ..\lib\VocabularyChromeBridge.ahk
#Include ..\lib\_jxon.ahk
; Stub only the host controls for pure payload validation.
IsRequestOrCaptureBusy() => false
VocabShow(*) => 0
global _vocabModal := "", _vocabBusy := false
ok := Map("type", "mine", "sentence", "Er wurde verfolgt.", "expression", "verfolgt", "start", 9, "end", 17)
if !IsObject(VocabChromePayload(ok)) || VocabChromePayload(ok)["selected"] != "verfolgt"
    throw Error("Valid exact source rejected")
for bad in [Map("type", "mine"), Map("type", "mine", "sentence", "Er wurde verfolgt.", "expression", "verfolgen", "start", 9, "end", 17), Map("type", "mine", "sentence", "Er wurde verfolgt.", "expression", "verfolgt", "start", 0, "end", 8)] {
    if IsObject(VocabChromePayload(bad))
        throw Error("Invalid source accepted")
}
FileAppend("PASS Chrome payload validation`n", "*")

; Isolated registry and filesystem, never the real Chrome registration.
Check(condition, message) {
    if !condition
        throw Error(message)
}
NoCompile(*) {
    throw Error("Unexpected recompilation")
}
FailCompile(*) {
    throw Error("Synthetic compiler failure")
}
global testHostLock := 0
ReleaseTestHostLock(*) {
    global testHostLock
    if testHostLock {
        DllCall("CloseHandle", "ptr", testHostLock)
        testHostLock := 0
    }
}
CompileWithHostLock(mode, ctx, temp) {
    global testHostLock
    VocabChromeCompile(ctx, temp)
    ; Deny delete-sharing only on the scratch host, after compilation, so the
    ; actual atomic replacement encounters a real Windows file lock.
    testHostLock := DllCall("CreateFileW", "str", ctx["exe"], "uint", 0x80000000,
        "uint", 1, "ptr", 0, "uint", 3, "uint", 0, "ptr", 0, "ptr")
    if testHostLock = -1 {
        err := A_LastError
        testHostLock := 0
        throw OSError(err)
    }
    if mode = "transient"
        SetTimer(ReleaseTestHostLock, -500)
    else if mode = "startup"
        SetTimer(ReleaseTestHostLock, -3500)
    else if mode = "source-changed"
        SetTimer(() => FileAppend(Chr(10) "// changed during replacement" Chr(10), ctx["source"], "UTF-8-RAW"), -200)
}
global testStartupAttempts := 0
TestStartupEnable(ctx) {
    global testStartupAttempts
    testStartupAttempts++
    if testStartupAttempts=1
        VocabChromeEnable(ctx, CompileWithHostLock.Bind("startup"))
    else
        VocabChromeEnable(ctx)
}
TestPersistentStartupLock(ctx) {
    global testStartupAttempts
    testStartupAttempts++
    throw VocabChromeHostLockedError(32)
}
base := A_Temp "\vocab-chrome-managed-test-" DllCall("GetCurrentProcessId", "uint")
key := "HKCU\Software\AI-Tools\SubtitleMineTest-" DllCall("GetCurrentProcessId", "uint")
ctx := VocabChromeContext(base "\host", key, base "\NativeHost.cs")
DirCreate(base)
FileCopy(A_ScriptDir "\..\chrome-bridge\NativeHost.cs", ctx["source"])
try {
    Check(!VocabChromeRegistered(ctx) && !DirExist(ctx["root"]), "Disabled bridge has side effects")
    Check(VocabChromeEnsureInstalled(ctx), "First enable did not compile")
    Check(VocabChromeRegistered(ctx), "Bridge registration missing")
    hash := VocabChromeHash(ctx["exe"])
    expectedManifest := VocabChromeManifest(ctx)
    Check(FileRead(ctx["manifest"], "UTF-8") = expectedManifest, "Manifest mismatch")
    Check(!VocabChromeEnsureInstalled(ctx, NoCompile), "Warm enable did not reuse executable")
    Check(VocabChromeHash(ctx["exe"]) = hash, "Warm enable replaced exe")
    VocabChromeWriteAtomic(ctx["manifest"], "{}")
    Check(!VocabChromeEnsureInstalled(ctx, NoCompile), "Broken manifest caused unnecessary compile")
    Check(FileRead(ctx["manifest"], "UTF-8") = expectedManifest, "Manifest not repaired")
    FileAppend(Chr(10) "// test change" Chr(10), ctx["source"], "UTF-8-RAW")
    Check(VocabChromeEnsureInstalled(ctx), "Changed source was not rebuilt")
    Check(!VocabChromeEnsureInstalled(ctx, NoCompile), "Updated bridge rebuilt again")
    hash := VocabChromeHash(ctx["exe"])
    FileAppend(Chr(10) "// additional change" Chr(10), ctx["source"], "UTF-8-RAW")
    failed := false
    try VocabChromeEnsureInstalled(ctx, FailCompile)
    catch
        failed := true
    Check(failed, "Compiler failure not surfaced")
    Check(VocabChromeHash(ctx["exe"]) = hash && VocabChromeRegistered(ctx), "Failed compile damaged previous host")
    Check(VocabChromeEnsureInstalled(ctx), "Recovery did not compile source change")
    FileAppend(Chr(10) "// transient lock change" Chr(10), ctx["source"], "UTF-8-RAW")
    try {
        Check(VocabChromeEnsureInstalled(ctx, CompileWithHostLock.Bind("transient")), "Transient lock did not recover")
        Check(!testHostLock && !VocabChromeEnsureInstalled(ctx, NoCompile), "Bridge receipt not verified after lock recovery")
    } finally ReleaseTestHostLock()
    hash := VocabChromeHash(ctx["exe"])
    receiptText := FileRead(ctx["receipt"], "UTF-8")
    FileAppend(Chr(10) "// persistent lock change" Chr(10), ctx["source"], "UTF-8-RAW")
    failed := false, started := DllCall("GetTickCount64", "uint64")
    try VocabChromeEnsureInstalled(ctx, CompileWithHostLock.Bind("persistent"))
    catch as e
        failed := e is OSError
    finally ReleaseTestHostLock()
    elapsed := DllCall("GetTickCount64", "uint64") - started
    Check(failed && elapsed >= 2800 && elapsed < 15000, "Persistent lock did not fail within bounded retry")
    Check(VocabChromeHash(ctx["exe"]) = hash && FileRead(ctx["receipt"], "UTF-8") = receiptText,
        "Persistent lock damaged previous host or receipt")
    failed := false
    try VocabChromeEnsureInstalled(ctx, CompileWithHostLock.Bind("source-changed"))
    catch as e
        failed := InStr(e.Message, "AI Tools changed during the bridge build") != 0
    finally ReleaseTestHostLock()
    Check(failed && VocabChromeHash(ctx["exe"]) = hash && FileRead(ctx["receipt"], "UTF-8") = receiptText,
        "Changed source during replacement installed stale bridge or damaged receipt")
    Check(VocabChromeEnsureInstalled(ctx), "Repair after lock failure did not compile")
    FileAppend("PASS bounded native host replacement: transient recovery, permanent rollback, stale-build rejection" Chr(10), "*")
    ; A lock that outlasts the first three-second replacement attempt must
    ; not permanently strand startup. Exercise the real isolated file lock
    ; and one-shot timer, shortening only the production delay for CI.
    if !DllCall("FindWindowW", "str", "AutoHotkeyGUI", "str", "AI Tools Vocabulary Capture Bridge v1", "ptr") {
        hash := VocabChromeHash(ctx["exe"]), receiptText := FileRead(ctx["receipt"], "UTF-8")
        FileAppend(Chr(10) "// late startup lock recovery" Chr(10), ctx["source"], "UTF-8-RAW")
        testStartupAttempts := 0
        VocabChromeStartup(ctx,TestStartupEnable,1000)
        Check(testStartupAttempts=1 && IsObject(_vocabChromeStartupRetry) && !IsObject(_vocabChromeBridge),
            "Startup did not schedule exactly one delayed local repair")
        Check(VocabChromeHash(ctx["exe"])=hash && FileRead(ctx["receipt"], "UTF-8")=receiptText,
            "Startup lock damaged prior executable or receipt")
        deadline := DllCall("GetTickCount64","uint64")+8000
        while !IsObject(_vocabChromeBridge) && DllCall("GetTickCount64","uint64")<deadline
            Sleep(25)
        Check(testStartupAttempts=2 && IsObject(_vocabChromeBridge) && !IsObject(_vocabChromeStartupRetry),
            "Delayed startup repair did not recover")
        Check(!VocabChromeEnsureInstalled(ctx, NoCompile), "Delayed repair receipt not verified")
        VocabChromeDisable(ctx)
        RegWrite(ctx["manifest"], "REG_SZ", key)
        ; A permanently locked bridge retries once, then stops.
        testStartupAttempts := 0
        VocabChromeStartup(ctx,TestPersistentStartupLock,100)
        Sleep(350)
        Check(testStartupAttempts=2 && !IsObject(_vocabChromeStartupRetry) && !IsObject(_vocabChromeBridge),
            "Persistent startup lock retried more than once")
        ; Successful explicit repair cancels the queued attempt as well.
        testStartupAttempts := 0
        VocabChromeStartup(ctx,TestPersistentStartupLock,200)
        VocabChromeEnable(ctx,NoCompile)
        Sleep(300)
        Check(testStartupAttempts=1 && IsObject(_vocabChromeBridge) && !IsObject(_vocabChromeStartupRetry),
            "Manual repair did not cancel pending startup retry")
        VocabChromeDisable(ctx)
        RegWrite(ctx["manifest"], "REG_SZ", key)
        ; A user disable or a foreign registration must not be undone by
        ; a pending startup repair, even if it would otherwise succeed.
        testStartupAttempts := 0
        VocabChromeStartup(ctx,TestPersistentStartupLock,200)
        VocabChromeDisable(ctx)
        Sleep(300)
        Check(testStartupAttempts=1 && !VocabChromeRegistered(ctx) && !IsObject(_vocabChromeStartupRetry),
            "Disable did not cancel pending repair")
        RegWrite(ctx["manifest"], "REG_SZ", key)
        testStartupAttempts := 0
        VocabChromeStartup(ctx,TestPersistentStartupLock,200)
        RegWrite("C:\unrelated\host.json", "REG_SZ", key)
        Sleep(300)
        Check(testStartupAttempts=1 && RegRead(key)="C:\unrelated\host.json" && !IsObject(_vocabChromeStartupRetry),
            "Delayed repair touched unrelated registration")
        RegWrite(ctx["manifest"], "REG_SZ", key)
        FileAppend("PASS one-shot delayed startup repair, exhausted lock, disabled/foreign registration guards" Chr(10), "*")
    }
    VocabChromeWriteAtomic(ctx["receipt"], "[]")
    Check(VocabChromeEnsureInstalled(ctx), "Corrupt receipt not recovered")
    RegWrite("C:\unrelated\host.json", "REG_SZ", key)
    failed := false
    try VocabChromeEnsureInstalled(ctx, NoCompile)
    catch
        failed := true
    Check(failed && RegRead(key) = "C:\unrelated\host.json", "Foreign registration overwritten")
    RegWrite(ctx["manifest"], "REG_SZ", key)
    VocabChromeDisable(ctx)
    Check(!VocabChromeRegistered(ctx), "Disable did not remove registry registration")
    Check(FileExist(ctx["exe"]), "Disable removed reusable cache")
    ; Verify the actual settings callback when no other installed bridge is
    ; active. The app always uses the same fixed receiver title.
    if !DllCall("FindWindowW", "str", "AutoHotkeyGUI", "str", "AI Tools Vocabulary Capture Bridge v1", "ptr") {
        g := Gui("+ToolWindow", "Synthetic bridge settings test")
        controls := VocabChromeSettingsControls(g, ctx)
        g.Show("Hide")
        SendMessage(0xF5, 0, 0, controls["enable"].Hwnd)
        Sleep(100)
        Check(controls["status"].Text = "Chrome subtitle mining: Enabled", "Settings enable failed: " controls["status"].Text)
        Check(IsObject(_vocabChromeBridge), "Settings did not start receiver")
        SendMessage(0xF5, 0, 0, controls["disable"].Hwnd)
        Sleep(100)
        Check(controls["status"].Text = "Chrome subtitle mining: Disabled" && !IsObject(_vocabChromeBridge), "Settings disable failed")
        g.Destroy()
    }
    FileAppend("PASS managed bridge compile, reuse, repair, failure rollback, settings enable/disable" Chr(10), "*")
} finally {
    VocabChromeCancelStartupRetry()
    ReleaseTestHostLock()
    try RegDeleteKey(key)
    ; Generated fixture only.
    if DirExist(base)
        DirDelete(base, true)
}

ExitApp(0)