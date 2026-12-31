global _vocabChromeBridge := ""

; Local one-shot bridge, no network listener, clipboard or AI actions.
VocabRegisterChromeBridge() {
    global _vocabChromeBridge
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
    return Map("sentence", sentence, "selected", expression, "verified", false, "prefill", true)
}

VocabChromeCopyData(wParam, lParam, msg, hwnd) {
    global _vocabChromeBridge, _vocabModal, _vocabBusy
    if !IsObject(_vocabChromeBridge) || hwnd != _vocabChromeBridge.Hwnd
        return
    Critical("On")
    if !lParam || NumGet(lParam, 0, "UPtr") != 0x56434D31
        return 0
    size := NumGet(lParam, A_PtrSize, "UInt")
    ptr := NumGet(lParam, 2*A_PtrSize, "Ptr")
    if !ptr || size < 4 || size > 65536 || Mod(size, 2) || NumGet(ptr, size-2, "UShort") != 0
        return 0
    if _vocabBusy || IsRequestOrCaptureBusy() || IsObject(_vocabModal)
        return 2
    try {
        json := StrGet(ptr, size//2-1, "UTF-16")
        payload := VocabChromePayload(Jxon_Load(&json))
        if !IsObject(payload)
            return 0
        ; Keep Chrome focused so Space resumes playback immediately.
        VocabShow(payload, false, false, false)
        return 1
    } catch {
        return 0
    }
}
