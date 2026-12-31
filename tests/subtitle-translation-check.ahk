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
#Include ..\lib\VocabularyCore.ahk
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

; Strict exact-count recovery for common compatible-envelope variants.
ExpectStatus(data, provider, count, status) {
    actual := ""
    try VocabChromeTranslationParse(VocabJson(data), provider, count)
    catch as err
        actual := err is ValueError ? err.Extra : "unexpected"
    Check(actual = status, "Expected " status ", got " actual)
}
OpenAiFixture(content, reason := "stop") {
    return Map("choices", [Map("message", Map("content", content), "finish_reason", reason)])
}
wrapped := VocabJson(Map("translations", ["One", "Two"]))
for content in [wrapped, [Map("type", "reasoning", "text", "hidden"), Map("type", "text", "text", "["), Map("type", "output_text", "text", '"One","Two"]')]] {
    result := VocabChromeTranslationParse(VocabJson(OpenAiFixture(content)), "openai", 2)
    Check(result.Length = 2 && result[1] = "One" && result[2] = "Two", "Compatible final text rejected")
}
result := VocabChromeTranslationParse(VocabJson(OpenAiFixture('"One"')), "openai", 1)
Check(result.Length = 1 && result[1] = "One", "Unambiguous quoted single translation rejected")
ExpectStatus(OpenAiFixture('"One"'), "openai", 2, "invalid_json")
ExpectStatus(OpenAiFixture('One'), "openai", 1, "invalid_json")
ExpectStatus(OpenAiFixture('["One"'), "openai", 1, "invalid_json")
ExpectStatus(OpenAiFixture('{"translations":["One"]'), "openai", 1, "invalid_json")
ExpectStatus(OpenAiFixture('["One"]'), "openai", 2, "translation_count_mismatch")
ExpectStatus(OpenAiFixture('["One",""]'), "openai", 2, "invalid_translation")
ExpectStatus(OpenAiFixture('["One",false]'), "openai", 2, "invalid_translation")
ExpectStatus(OpenAiFixture(''), "openai", 1, "empty_response")
ExpectStatus(OpenAiFixture([Map("type", "reasoning", "text", '["hidden"]')]), "openai", 1, "empty_response")
ExpectStatus(OpenAiFixture('["One"]', "length"), "openai", 1, "response_truncated")
ExpectStatus(OpenAiFixture('["One"]', "content_filter"), "openai", 1, "provider_refused")
ExpectStatus(OpenAiFixture([Map("type", "refusal", "refusal", "hidden")]), "openai", 1, "provider_refused")
ExpectStatus(Map("promptFeedback", Map("blockReason", "SAFETY")), "gemini", 1, "provider_refused")
ExpectStatus(Map("candidates", []), "gemini", 1, "empty_response")
ExpectStatus(Map("error", Map("message", "not exposed")), "openai", 1, "provider_error")
for pair in [[400,"provider_rejected"],[401,"provider_auth"],[403,"provider_auth"],[404,"provider_model"],[429,"rate_limited"],[503,"provider_server_error"]]
    Check(VocabChromeTranslationHttpStatus(pair[1]) = pair[2], "HTTP status mismatch")

; Native and provider boundaries must preserve strings exactly; JSON in the
; model's text may itself contain escaped Unicode, including surrogate pairs.
escaped := '["\u4F60\u597D","\u0111\u1EB9p","\uD83D\uDE00","true","false","\\u4F60","a\u0001b"]'
expected := ["你好", "đẹp", "😀", "true", "false", "\u4F60", "a" Chr(1) "b"]
openai := Map("choices", [Map("message", Map("content", escaped), "finish_reason", "stop")])
gemini := Map("candidates", [Map("content", Map("parts", [Map("text", escaped)]), "finishReason", "STOP")])
for fixture in [[openai, "openai"], [gemini, "gemini"]] {
    result := VocabChromeTranslationParse(VocabJson(fixture[1]), fixture[2], expected.Length)
    reply := VocabChromeTranslationReplyJson(Map("status", "ok", "texts", result))
    roundtrip := Jxon_Load(&reply)["texts"]
    for i, value in expected
        Check(Type(roundtrip[i]) = "String" && StrCompare(roundtrip[i], value, true) = 0, "Unicode/string round trip " fixture[2] " item " i)
}
Check(InStr(reply, '"true","false"') > 0, "literal translations serialized as booleans")
; Escapes can also appear directly in the outer provider envelope.
outer := '{"choices":[{"message":{"content":"[\"\u4F60\u597D\",\"\u1EB9\",\"\uD83D\uDE00\"]"}}]}'
result := VocabChromeTranslationParse(outer, "openai", 3)
Check(result[1] = "你好" && result[2] = "ẹ" && result[3] = "😀", "outer Unicode escapes corrupted")
for malformed in ['["\uD83D"]','["\uDE00"]','["\uD83D\u0041"]','["\u0000"]','["\uZZZZ"]'] {
    openai["choices"][1]["message"]["content"] := malformed
    Reject(openai, "openai", 1)
}

; Actual provider settings lookup with no live config and no HTTP dispatch.
SETTINGS_FILE := A_Temp "\subtitle-model-check-" DllCall("GetCurrentProcessId", "UInt") ".ini"
DEFAULT_MAX_TOKENS := 1000, DEFAULT_TEMPERATURE := 0.7, DEFAULT_TOP_P := 1.0
_settingsCache := Map(
    "settings.default_mode", "fixture", "fixture.endpoint", "http://127.0.0.1:1234/v1/chat/completions",
    "fixture.api_key", "mock-key", "fixture.model", "expensive-default", "fixture.max_tokens", "1800",
    "vocabulary_capture.model", "cheaper-override", "vocabulary_capture.prompt_system", "MINING SYSTEM",
    "subtitle_translation.model", "ignored-translation-model", "subtitle_translation.prompt_system", "TRANSLATION SYSTEM")
p["texts"] := ["true","false","你好"]
prepared := VocabChromeTranslationPrepare(p)
body := prepared["body"]
Check(body["model"] = "cheaper-override" && body["max_tokens"] = 1800, "OpenAI effective model/budget mismatch")
Check(body["messages"][1]["content"] = "TRANSLATION SYSTEM" && !InStr(body["messages"][2]["content"], "MINING SYSTEM"), "mining prompt leaked")
Check(InStr(body["messages"][2]["content"], '["true","false","你好"]'), "source strings corrupted")
_settingsCache["fixture.endpoint"] := "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
prepared := VocabChromeTranslationPrepare(p)
Check(prepared["endpoint"] = "https://generativelanguage.googleapis.com/v1beta/models/cheaper-override:generateContent", "Gemini effective model mismatch")
Check(InStr(prepared["body"]["contents"][1]["parts"][1]["text"], "TRANSLATION SYSTEM") && !InStr(prepared["body"]["contents"][1]["parts"][1]["text"], "MINING SYSTEM"), "Gemini mining prompt leaked")
_settingsCache.Delete("vocabulary_capture.model")
prepared := VocabChromeTranslationPrepare(p)
Check(InStr(prepared["endpoint"], "/expensive-default:"), "missing model override did not fall back")

; An independent subtitle route must use only its own endpoint, credentials and model.
_settingsCache["settings.default_mode"] := "custom"
_settingsCache["custom.endpoint"] := "http://127.0.0.1:1234/v1/chat/completions"
_settingsCache["custom.api_key"] := "custom-key"
_settingsCache["custom.model"] := "custom-model"
_settingsCache["vocabulary_capture.mode"] := "fixture"
_settingsCache["vocabulary_capture.model"] := "vocab-model"
_settingsCache["subtitle_translation.mode"] := "custom"
_settingsCache["subtitle_translation.model"] := "subtitle-model"
prepared := VocabChromeTranslationPrepare(p)
Check(prepared["provider"] = "openai" && prepared["endpoint"] = _settingsCache["custom.endpoint"], "independent endpoint mismatch")
Check(prepared["apiKey"] = "custom-key" && prepared["body"]["model"] = "subtitle-model", "independent model/key mismatch")
Check(GetBodyParams("fixture", "vocabulary_capture")["model"] = "vocab-model", "vocabulary override accidentally changed")
Check(GetBodyParams("custom", "prompt_example")["model"] = "custom-model", "general default accidentally changed")
_settingsCache.Delete("subtitle_translation.model")
prepared := VocabChromeTranslationPrepare(p)
Check(prepared["body"]["model"] = "custom-model", "independent profile model did not fall back")
_settingsCache["subtitle_translation.mode"] := "fixture"
_settingsCache["subtitle_translation.model"] := "separate-gemini"
prepared := VocabChromeTranslationPrepare(p)
Check(prepared["provider"] = "gemini" && InStr(prepared["endpoint"], "/separate-gemini:") && prepared["apiKey"] = "mock-key", "independent Gemini route mismatch")
_settingsCache["subtitle_translation.mode"] := ""
prepared := VocabChromeTranslationPrepare(p)
Check(InStr(prepared["endpoint"], "/vocab-model:"), "empty translation mode did not inherit vocabulary")
_settingsCache["subtitle_translation.mode"] := "missing-profile"
rejected := false
try VocabChromeTranslationPrepare(p)
catch
    rejected := true
Check(rejected, "invalid translation route silently used another provider")

; DeepSeek shares Chat Completions, not OpenAI's credentials or reasoning controls.
_settingsCache["mode_deepseek_flash.endpoint"] := "https://api.deepseek.com/chat/completions"
_settingsCache["mode_deepseek_flash.model"] := "deepseek-flash"
_settingsCache["mode_deepseek_flash.reasoning_effort"] := "none"
_settingsCache["settings.default_api_key"] := "mock-openai-only"
_settingsCache["settings.default_api_key_gemini"] := "mock-gemini-only"
_settingsCache["settings.default_api_key_deepseek"] := "mock-deepseek-only"
_settingsCache["subtitle_translation.mode"] := "mode_deepseek_flash"
_settingsCache.Delete("subtitle_translation.model")
prepared := VocabChromeTranslationPrepare(p)
Check(prepared["provider"] = "deepseek" && prepared["endpoint"] = "https://api.deepseek.com/chat/completions", "DeepSeek endpoint routing")
Check(prepared["body"]["model"] = "deepseek-flash" && prepared["body"]["reasoning_effort"] = "none", "DeepSeek Flash request body")
Check(prepared["apiKey"] = "mock-deepseek-only" && GetProviderAuthHeaders("deepseek", prepared["apiKey"])["Authorization"] = "Bearer mock-deepseek-only", "DeepSeek dedicated key/auth")
Check(!GetBody("custom", "prompt_example", "prompt", "", "").Has("reasoning_effort"), "DeepSeek reasoning leaked to another provider")
Check(DetectProvider("https://api.deepseek.com.evil.example/chat/completions") = "openai", "Lookalike host classified as DeepSeek")
Check(DetectProvider("https://other.example/api.deepseek.com/chat/completions") = "openai", "Path classified as DeepSeek")
Check(DetectProvider("https://api.deepseek.com@other.example/chat/completions") = "openai", "Userinfo classified as DeepSeek")
Check(GetProviderKeyField("openai") = "default_api_key" && GetProviderKeyField("gemini") = "default_api_key_gemini", "Other provider key routing changed")
_settingsCache["mode_deepseek_flash.api_key"] := "mock-mode-key"
Check(VocabChromeTranslationPrepare(p)["apiKey"] = "mock-mode-key", "Mode-specific DeepSeek key not respected")
_settingsCache.Delete("mode_deepseek_flash.api_key")
_settingsCache.Delete("settings.default_api_key_deepseek")
rejected := false
try VocabChromeTranslationPrepare(p)
catch
    rejected := true
Check(rejected, "DeepSeek request reused another provider's credential")
_settingsCache["settings.default_api_key_deepseek"] := "mock-deepseek-only"
_settingsCache["subtitle_translation.model"] := "deepseek-v4-pro"
_settingsCache["subtitle_translation.reasoning_effort"] := "high"
prepared := VocabChromeTranslationPrepare(p)
Check(prepared["body"]["model"] = "deepseek-v4-pro" && prepared["body"]["reasoning_effort"] = "high", "Task-specific Pro/effort override not respected")
_settingsCache["subtitle_translation.reasoning_effort"] := "bogus"
rejected := false
try VocabChromeTranslationPrepare(p)
catch
    rejected := true
Check(rejected, "Invalid DeepSeek effort accepted")
result := VocabChromeTranslationParse(VocabJson(Map("choices", [Map("message", Map("reasoning_content", "ignore me", "content", '["One","Two"]'), "finish_reason", "stop")])), "deepseek", 2)
Check(result.Length = 2 && result[1] = "One" && result[2] = "Two", "DeepSeek final answer parsing or reasoning leak")
_settingsCache.Clear()

; Provider raw byte cap is separate from the UTF-8 encoded pipe cap.
zh := ""
Loop 3000
    zh .= "中"
rows := []
Loop 8
    rows.Push(zh)
reply := VocabChromeTranslationReplyJson(Map("status", "ok", "texts", rows))
Check(reply = '{"status":"response_too_large"}', "oversized encoded reply not explicitly rejected")
rows.Pop()
reply := VocabChromeTranslationReplyJson(Map("status", "ok", "texts", rows))
Check(Jxon_Load(&reply)["status"] = "ok" && StrPut(reply, "UTF-8")-1 <= SUBTITLE_PIPE_MAX_BYTES, "valid reply below byte cap rejected")
large := ""
Loop SUBTITLE_PROVIDER_MAX_BYTES//3+1
    large .= "中"
try {
    VocabChromeTranslationParse(large, "openai", 1)
    throw Error("Oversized raw response accepted")
} catch as err {
    Check(err is ValueError && err.Extra = "response_too_large", "raw response parsed before size check")
}


; Completed/cancelled requests release their callback cycle and HTTP handle.
class FixtureSubtitleRequest {
    readyState := 4
    aborted := false
    abort() {
        this.aborted := true
    }
}
for state in [4, 3] {
    fake := FixtureSubtitleRequest()
    fake.readyState := state
    active := Map("payload", p, "req", fake, "timer", "")
    active["timer"] := VocabChromeTranslationPoll.Bind(active)
    _subtitleTranslation := active
    VocabChromeTranslationFinish(active, state = 4 ? "ok" : "cancelled")
    Check(!IsObject(active["timer"]) && !IsObject(active["req"]) && !IsObject(_subtitleTranslation), "completed request retains resource cycle")
    Check(fake.aborted = (state != 4), "abort ownership mismatch")
}

FileAppend("PASS online subtitle validation and OpenAI/Gemini provider parsing" Chr(10), "*")
ExitApp(0)
