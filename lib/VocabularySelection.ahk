; VocabularySelection.ahk - bounded, read-only Windows UI Automation capture.
; Interface contracts: Microsoft UIAutomationClient.h; reference:
; https://github.com/Descolada/UIA-v2 (MIT, commit 2846a9b10518a95cf26a6c43671a9512b231ccb7).
; Only selection/range reads are used. No global screen-reader toggle or input injection.

VocabUiaPtr(ptr) {
    return ptr ? ComValue(13, ptr, 1) : ""
}

VocabUiaText(range, limit) {
    ComCall(12, range, "int", limit, "ptr*", &bstr := 0)
    if !bstr
        return ""
    try return StrGet(bstr, "UTF-16")
    finally DllCall("oleaut32\SysFreeString", "ptr", bstr)
}

VocabUiaClone(range) {
    ComCall(3, range, "ptr*", &ptr := 0)
    return VocabUiaPtr(ptr)
}

VocabReadSelection(targetHwnd) {
    ; Scope to the original foreground process; never capture a password control.
    if !targetHwnd || !WinActive("ahk_id " targetHwnd)
        return Map("blocked", true)
    pid := WinGetPID("ahk_id " targetHwnd)
    ; IUIAutomation2 allows per-call timeouts without changing OS settings.
    static automation := ""
    try {
        if !IsObject(automation) {
            automation := ComObject("{e22ad333-b25f-460c-83d0-0581107395c9}", "{34723aff-0c9d-49d0-9896-7ab52df8cd8a}")
            ComCall(61, automation, "int", 300)
            ComCall(63, automation, "int", 300)
        }
        ComCall(8, automation, "ptr*", &ptr := 0)
        el := VocabUiaPtr(ptr)
        if !IsObject(el)
            return Map()
        ComCall(35, el, "int*", &isPassword := 0)
        if isPassword
            return Map("blocked", true)
        ComCall(16, automation, "ptr*", &ptr := 0)
        walker := VocabUiaPtr(ptr)
        started := A_TickCount
        loop 5 {
            if A_TickCount - started > 900 || !IsObject(el)
                break
            ComCall(20, el, "int*", &elPid := 0)
            if elPid != pid
                break
            ComCall(35, el, "int*", &isPassword := 0)
            if isPassword
                return Map("blocked", true)
            pattern := ""
            try {
                ; UIA_TextPatternId = 10014; IUIAutomationElement::GetCurrentPattern.
                ComCall(16, el, "int", 10014, "ptr*", &ptr := 0)
                pattern := VocabUiaPtr(ptr)
            }
            if IsObject(pattern) {
                try {
                    ComCall(5, pattern, "ptr*", &ptr := 0)
                    ranges := VocabUiaPtr(ptr)
                    if IsObject(ranges) {
                        ComCall(3, ranges, "int*", &length := 0)
                        if length > 1
                            return Map()
                        if length = 1 {
                            ComCall(4, ranges, "int", 0, "ptr*", &ptr := 0)
                            range := VocabUiaPtr(ptr)
                            selected := VocabUiaText(range, 4001)
                            if StrLen(selected) > 4000
                                return Map("blocked", true)
                            if Trim(selected) != "" {
                                ; Clone (not Select) and read the nearby text. Limit the
                                ; retrieved input independent of the document's size.
                                before := VocabUiaClone(range)
                                after := VocabUiaClone(range)
                                ComCall(15, before, "int", 1, "ptr", ComObjValue(range), "int", 0)
                                ComCall(15, after, "int", 0, "ptr", ComObjValue(range), "int", 1)
                                ComCall(14, before, "int", 0, "int", 0, "int", -700, "int*", &leftMoved := 0)
                                ComCall(14, after, "int", 1, "int", 0, "int", 700, "int*", &rightMoved := 0)
                                left := VocabUiaText(before, 2001)
                                right := VocabUiaText(after, 2001)
                                if !WinActive("ahk_id " targetHwnd)
                                    return Map("blocked", true)
                                if StrLen(left) > 2000 || StrLen(right) > 2000
                                    return Map("selected", selected, "sentence", Trim(selected), "verified", false)
                                return VocabSentenceAt(left, selected, right, Abs(leftMoved) < 700, Abs(rightMoved) < 700)
                            }
                        }
                    }
                }
            }
            if !IsObject(walker)
                break
            ComCall(3, walker, "ptr", ComObjValue(el), "ptr*", &ptr := 0)
            el := VocabUiaPtr(ptr)
        }
    }
    return Map()
}

; Shared bounded sentence-boundary scan for capture and source validation.
VocabNextSentenceBoundary(context, &pos, reviewedSource := false) {
    ; Reviewed text permits semicolon-delimited excerpts, including without
    ; a following space; automatic UIA capture still keeps the whole sentence.
    ; Both paths recognize German quotation marks and paired closers.
    pattern := "(*UCP)(?:[.!?…]+[”’»“‘«\x22\x27)\]}]*(?=\s|$)|\R+" (reviewedSource ? "|;" : "") ")"
    while (mPos := RegExMatch(context, pattern, &m, pos)) {
        end := mPos + m.Len - 1
        pos := end + 1
        if SubStr(m[0], 1, 1) = "." {
            prefix := SubStr(context, 1, mPos)
            if RegExMatch(prefix, "i)(?:\b(?:Dr|Prof|Mr|Mrs|Ms|St|Nr|bzw|ca|etc|usw|z|B|d|h|u|a|S|Abs|Abb)\.|(?:\b\p{L}\.){2,})$")
                continue
            ; A numbered German date is not a sentence boundary. Restrict
            ; this exception to an actual day number and a full month name;
            ; numbers at the end of real sentences still terminate normally.
            if RegExMatch(prefix, "(?:^|\D)(?:0?[1-9]|[12]\d|3[01])\.$")
                && RegExMatch(SubStr(context, end + 1), "i)^\s+(?:Januar|Februar|März|April|Mai|Juni|Juli|August|September|Oktober|November|Dezember)\b")
                continue
        }
        return end
    }
    return 0
}

; The passage is already explicitly reviewed. Record both ends of each
; constituent source segment once, excluding only surrounding whitespace.
VocabSourceSentenceBounds(source) {
    starts := Map(), ends := Map()
    pos := 1, start := 1, len := StrLen(source)
    loop {
        boundary := VocabNextSentenceBoundary(source, &pos, true)
        end := boundary ? boundary : len
        segment := SubStr(source, start, end - start + 1)
        trimmed := Trim(segment, " `t`r`n")
        if trimmed != "" {
            first := start + StrLen(segment) - StrLen(LTrim(segment, " `t`r`n"))
            starts[first] := true
            ends[first + StrLen(trimmed) - 1] := true
            ; A colon may introduce a new full sentence. In reviewed text only,
            ; permit that exact suffix as an additional start, not a new end.
            ; Require a sentence-like capitalized multiword beginning, a
            ; lowercase word and a real terminal punctuation mark/semicolon.
            ; This is intentionally conservative, not a grammatical parser.
            ; Don't split times, URLs, mid-token labels or trailing fragments.
            if boundary && RegExMatch(trimmed, "[.!?;]+[\x{201D}\x{201C}\x{00AB}\x{00BB}\x22\x27)\]}]*$") {
                colonPos := 1
                while (colon := RegExMatch(trimmed, "(*UCP)(?<=\p{L}):[ \t]+(?=[\x{201E}\x{201C}\x{00AB}\x{00BB}\x22]?\p{Lu}[\p{L}\p{M}]*[ \t]+\p{L})", &sep, colonPos)) {
                    colonPos := colon + sep.Len
                    if RegExMatch(SubStr(trimmed, colonPos), "(*UCP)[ \t]+\p{Ll}")
                        starts[first + colonPos - 1] := true
                }
            }
            ; The separator can be retained or excluded at the end of an
            ; exact source excerpt. Do not invent a replacement punctuation mark.
            if boundary && SubStr(trimmed, -1) = ";" {
                clauseText := RTrim(SubStr(trimmed, 1, -1), " `t`r`n")
                if clauseText != ""
                    ends[first + StrLen(clauseText) - 1] := true
            }
        }
        if !boundary || boundary >= len
            break
        start := boundary + 1
    }
    return Map("starts", starts, "ends", ends)
}

; The selected span is anchored by the UIA range endpoints, not a string search.
; Conservative boundaries: paragraph breaks or terminal punctuation followed by
; whitespace/end. Abbreviations are skipped. Uncertain fragments require review.
VocabSentenceAt(left, selected, right, leftEdge := false, rightEdge := false) {
    context := left selected right
    start := 1
    finish := StrLen(context)
    selStart := StrLen(left) + 1
    selEnd := selStart + StrLen(selected) - 1
    leftKnown := leftEdge
    rightKnown := false
    multiSentence := false
    pos := 1
    while (end := VocabNextSentenceBoundary(context, &pos)) {
        if end < selStart {
            start := end + 1
            leftKnown := true
        } else if end < selEnd {
            multiSentence := true
        } else if end >= selEnd {
            finish := end
            rightKnown := true
            break
        }
    }
    sentence := Trim(SubStr(context, start, finish - start + 1), " `t`r`n")
    ; A selected multi-sentence passage is not silently shortened or auto-sent.
    if sentence = "" || !InStr(sentence, Trim(selected), true) || StrLen(sentence) > 4000
        return Map("selected", selected, "sentence", Trim(selected), "verified", false)
    verified := !multiSentence && leftKnown && rightKnown && VocabLooksComplete(sentence)
    return Map("selected", Trim(selected), "sentence", sentence, "verified", !!verified)
}

VocabLooksComplete(text) {
    text := Trim(text, " `t`r`n")
    ; An isolated word or an unpunctuated fragment is not a verified sentence.
    return !!(StrLen(text) <= 4000 && RegExMatch(text, "(*UCP)\p{L}.*\s+\p{L}") && RegExMatch(text, "[.!?…]+[”’»\x22\x27)\]]*$"))
}
