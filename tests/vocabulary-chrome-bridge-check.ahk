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
    try RegDeleteKey(key)
    ; Generated fixture only.
    if DirExist(base)
        DirDelete(base, true)
}

ExitApp(0)