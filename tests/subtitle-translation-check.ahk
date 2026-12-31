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
#Include ..\lib\SubtitleTranslation.ahk

Check(ok, message) {
    if !ok
        throw Error(message)
}
Reject(data, provider, count) {
    rejected := false
    try VocabChromeTranslationParse(Jxon_Dump(data), provider, count)
    catch
        rejected := true
    Check(rejected, "Invalid provider response accepted")
}
token := "0123456789abcdef0123456789abcdef"
p := Map("type", "translate", "source", "de", "target", "en", "texts", ["Guten Tag.", "Bis bald."], "reply", token)
Check(VocabChromeTranslationValid(p), "valid request rejected")
for kv in [["source", "invalid"], ["target", "de"], ["reply", "..\invalid"], ["texts", []], ["texts", [12]], ["texts", [" "]], ["extra", "secret"]] {
    bad := p.Clone()
    bad[kv[1]] := kv[2]
    Check(!VocabChromeTranslationValid(bad), "invalid request accepted")
}
expected := ["Good day.", "See you soon."]
json := Jxon_Dump(expected)
openai := Map("choices", [Map("message", Map("content", json), "finish_reason", "stop")])
result := VocabChromeTranslationParse(Jxon_Dump(openai), "openai", 2)
Check(result[1] = expected[1] && result[2] = expected[2], "OpenAI order not preserved")
gemini := Map("candidates", [Map("content", Map("parts", [Map("thought", true, "text", "hidden"), Map("text", json)]), "finishReason", "STOP")])
result := VocabChromeTranslationParse(Jxon_Dump(gemini), "gemini", 2)
Check(result[1] = expected[1] && result[2] = expected[2], "Gemini thought leaked")
Reject(openai, "openai", 1)
openai["choices"][1]["finish_reason"] := "length"
Reject(openai, "openai", 2)
gemini["candidates"][1]["finishReason"] := "MAX_TOKENS"
Reject(gemini, "gemini", 2)
for wrong in [Jxon_Dump(["ok", 1]), Jxon_Dump(["ok", ""]), Jxon_Dump(Map("text", "ok"))] {
    openai["choices"][1]["finish_reason"] := "stop"
    openai["choices"][1]["message"]["content"] := wrong
    Reject(openai, "openai", 2)
}
FileAppend("PASS online subtitle validation and OpenAI/Gemini provider parsing" Chr(10), "*")
ExitApp(0)
