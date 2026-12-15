#Requires AutoHotkey v2.0
#Include ..\lib\_MD2HTML.ahk

options := {css:"", font_name:"Segoe UI", font_size:16, font_weight:400, line_height:"1.6"}
markdown := "<script>alert(1)</script>`n[bad](javascript:alert(1))`n[quoted](https://example.test/`" onmouseover=`"alert(1))`n[safe](https://example.test/page)`n![remote](https://example.test/image.png)`n![bad](javascript:alert(1))`n![sized](https://example.test/sized.png)(width=40 onerror=`"alert(1))`n# heading`" onclick=`"alert(1)`n- [ ] <img src=x onerror=alert(1)>`n--- [opacity:0`" onmouseover=`"alert(1)]"
html := make_html(markdown, options, false)
navHtml := make_html("<nav|<img src=x onerror=alert(1)>=javascript:alert(1)>`n`n", options, false)
failedCheck := ""

Check("raw script markup is escaped", !InStr(html, "<script>") && InStr(html, "&lt;script&gt;"))
Check("script body remains visible text", InStr(html, "alert(1)") > 0)
Check("javascript link does not become an anchor", !RegExMatch(html, "i)<a\b[^>]*javascript:"))
Check("raw event attributes are not emitted", !RegExMatch(html, "i)<[^>]+\s(?:onerror|onmouseover)\s*="))
Check("HTTPS Markdown images remain supported", InStr(html, '<img src="https://example.test/image.png"') > 0)
Check("javascript Markdown image does not become a resource", !RegExMatch(html, "i)<img\b[^>]*src\s*=\s*javascript:"))
Check("HTTPS Markdown links remain supported", InStr(html, 'href="https://example.test/') > 0)
Check("unsafe image dimensions do not add attributes", !RegExMatch(html, "i)<img\b[^>]*\sonerror\s*="))
Check("unsafe navigation URLs do not become links", !RegExMatch(navHtml, "i)<a\b[^>]*javascript:"))
Check("navigation labels are escaped", !RegExMatch(navHtml, "i)<img\b[^>]*\sonerror\s*="))
if (failedCheck != "") {
    FileAppend("FAIL: Markdown output safety check failed: " failedCheck "`n", A_ScriptDir "\markdown-output-safety-check.result")
    ExitApp(1)
}
ExitApp(0)

Check(name, condition) {
    global failedCheck
    if (!condition && failedCheck == "")
        failedCheck := name
}
