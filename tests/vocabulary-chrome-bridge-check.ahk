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
ExitApp(0)
