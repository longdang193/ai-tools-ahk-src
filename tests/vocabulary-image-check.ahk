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
#Include ..\lib\VocabularySelection.ahk
#Include ..\lib\VocabularyCore.ahk
#Include ..\lib\Vocabulary.ahk
#Include ..\lib\VocabularyChromeBridge.ahk

root := A_Temp "\vocab-image-" A_TickCount "-" DllCall("GetCurrentProcessId","uint")
DirCreate(root)
SETTINGS_FILE := root "\settings.ini"
DEBUG_LOG_FILE := root "\debug.log"
portFile := root "\port.txt"
DEFAULT_MAX_TOKENS := 1000
DEFAULT_TEMPERATURE := 0.7
DEFAULT_TOP_P := 1
DEFAULT_API_TIMEOUT := 5
DEFAULT_CONNECT_TIMEOUT := 1
DEFAULT_SEND_TIMEOUT := 1
HTTP_RESOLVE_TIMEOUT := 1000
WAIT_TOOLTIP_UPDATE_INTERVAL := 500
TOOLTIP_CLEAR_DELAY := 1000
MSGBOX_ERROR := 16
MIN_TEXT_LENGTH := 1
MAX_TEXT_LENGTH := 16000
checks := 0, pid := 0, exitCode := 0
try {
    Run('node "' A_ScriptDir '\vocabulary-image-mock.js" "' portFile '"', , "Hide", &pid)
    start := A_TickCount
    while !FileExist(portFile) {
        if A_TickCount-start > 10000
            throw Error("Mock server failed to start.")
        Sleep(25)
    }
    endpoint := "http://127.0.0.1:" Trim(FileRead(portFile))
    FileAppend("[settings]`ndefault_mode=mode_mock`ndefault_api_key=test-only-key`nmax_retries=0`n[mode_mock]`nmodel=fixture-default`nendpoint=" endpoint "/v1/chat/completions`n[vocabulary_capture]`nmodel=fixture-vision`n[mode_other]`nmodel=fixture-alternate`nendpoint=" endpoint "/v1/chat/completions`n", SETTINGS_FILE,"UTF-8-RAW")
    _vocabState := VocabNewState()
    _vocabState["autoGenerate"] := true
    _vocabState["deck"] := "Scratch", _vocabState["model"] := "Scratch Type", _vocabState["fields"] := ["Word","Meaning","Example","Translation"]
    route := VocabImageRoute()
    Check("effective vocabulary model override",route["model"],"fixture-vision")
    bmp := VocabImageBitmap.Blank(120,80)
    loop 120 {
        x:=A_Index-1
        loop 80
            DllCall("gdiplus\GdipBitmapSetPixel","ptr",bmp.ptr,"int",x,"int",A_Index-1,"uint",x<60?0xFFFF0000:0xFF0000FF)
    }
    Check("bitmap width",bmp.width,120)
    Check("bitmap height",bmp.height,80)
    png := bmp.Png()
    Check("PNG media type",png["mime"],"image/png")
    Check("PNG signature",SubStr(png["data"],1,11),"iVBORw0KGgo")
    ; Write only the synthetic two-color fixture to scratch, not a user image.
    count:=0
    DllCall("Crypt32\CryptStringToBinaryW","str",png["data"],"uint",0,"uint",1,"ptr",0,"uint*",&count,"ptr",0,"ptr",0)
    decoded:=Buffer(count)
    DllCall("Crypt32\CryptStringToBinaryW","str",png["data"],"uint",0,"uint",1,"ptr",decoded,"uint*",&count,"ptr",0,"ptr",0)
    fixture:=root "\synthetic.png", fixtureFile:=FileOpen(fixture,"w")
    fixtureFile.RawWrite(decoded,count), fixtureFile.Close()
    loaded:=VocabImageBitmap.FromFile(fixture)
    Check("actual image file loads",loaded.width,120)
    body := GetBodyGemini("mode_mock","vocabulary_capture","read","","")
    APIAttachImage(body,"gemini",png)
    Check("Gemini inline type",body["contents"][1]["parts"][2]["inline_data"]["mime_type"],"image/png")
    Check("Gemini exact payload",body["contents"][1]["parts"][2]["inline_data"]["data"],png["data"])
    CheckImageSerialization(body,png)
    ; The production image transport must receive the 307 without replaying
    ; a POST or credential on the distinctly bound loopback destination.
    redirectBody := GetBody("mode_mock","vocabulary_capture",VocabImagePrompt("German","English","",false),"","")
    APIAttachImage(redirectBody,"openai",png)
    redirectReq := APICreateTransport(endpoint "/redirect-image",true)
    redirectReq.SetTimeouts(1000,1000,1000,5000)
    redirectReq.SetRequestHeader("Content-Type","application/json")
    redirectReq.SetRequestHeader("Authorization","Bearer redirect-fixture-key")
    redirectReq.Send(APISerializeBody(redirectBody,true))
    start := A_TickCount
    while !APIRequestReady(redirectReq,true) {
        if A_TickCount-start > 10000
            throw Error("Image redirect fixture timed out.")
        Sleep(25)
    }
    Check("image transport rejects redirect",redirectReq.status,307)
    Check("configured endpoint received the image",Stats()["redirectSource"],1)
    Check("different endpoint received no redirect",Stats()["redirectTarget"],0)
    redirectReq := ""
    pan := VocabImageInspectRect(1080,1920,520,360,1000,1000)
    Check("inspect full resolution width",pan[3],520)
    Check("inspect full resolution height",pan[4],360)
    Check("horizontal pan reaches last pixel",pan[1]+pan[3],1080)
    Check("vertical pan reaches last pixel",pan[2]+pan[4],1920)
    rect := VocabImageCropRect(120,80,600,400,[600,400],[300,0])
    Check("reverse crop x",rect[1],60)
    Check("reverse crop height",rect[4],80)
    Check("reverse crop width",rect[3],60)
    rejected := false
    try VocabImageCropRect(120,80,600,400,[300,10],[300,10])
    catch
        rejected:=true
    Check("empty crop rejected",rejected,true)
    VocabShow(Map("sentence","Previous draft."),false,false,false)
    w:=_vocabWindow
    Check("image input button visible",w["imageButton"].Visible,true)
    ; Warm up GUI resources, then exercise only local open/render/close cycles.
    VocabImageOpen(), VocabImageSetBitmap(_vocabImageDialog,bmp), VocabImageClose(_vocabImageDialog)
    gdiBefore := GuiResources(0), userBefore := GuiResources(1)
    loop 10 {
        VocabImageOpen(), trial:=_vocabImageDialog, VocabImageSetBitmap(trial,bmp)
        VocabImageRenderPreview(trial,[10,10,90,60])
        VocabImageClose(trial)
        if IsObject(trial["frame"]) || IsObject(trial["frameSource"]) || IsObject(trial["bitmap"])
            throw Error("Closed picker retained image resources.")
        trial:=""
    }
    gdiAfter := GuiResources(0), userAfter := GuiResources(1)
    Check("repeat close has no accumulating GDI handles",gdiAfter<=gdiBefore+4,true)
    Check("repeat close has no accumulating USER handles",userAfter<=userBefore+4,true)
    FileAppend("Ten local open/render/close cycles: GDI " gdiBefore " -> " gdiAfter "; USER " userBefore " -> " userAfter ".`n","*")
    VocabImageOpen()
    data:=_vocabImageDialog
    Check("preview opened",IsObject(data),true)
    Check("empty image cannot generate",data["generate"].Enabled,false)
    VocabImageFile(data,fixture)
    Check("loaded image can generate",data["generate"].Enabled,true)
    ; Same outline should not rebuild a GDI+ canvas or replace the control
    ; bitmap. Changed outlines reuse the canvas but still render exact pixels.
    canvas := data["frame"].ptr, hwnd := data["picture"].Hwnd
    size := VocabImageClientSize(hwnd)
    fullOutline := [0,0,size[1]-1,size[2]-1]
    freq := 0, start := 0, finish := 0
    DllCall("QueryPerformanceFrequency","int64*",&freq)
    DllCall("QueryPerformanceCounter","int64*",&start)
    ; Reproduce the old presentation operation with the exact cached source.
    loop 60
        VocabImageSetPicture(hwnd,data["scaled"].Render([0,0,size[1],size[2]],size[1],size[2],fullOutline).HBitmap())
    DllCall("QueryPerformanceCounter","int64*",&finish)
    oldPreviewMs := 1000*(finish-start)/freq
    displayed := SendMessage(0x173,0,0,hwnd)
    DllCall("QueryPerformanceCounter","int64*",&start)
    loop 60
        VocabImageReset(data)
    DllCall("QueryPerformanceCounter","int64*",&finish)
    FileAppend("60 duplicate preview frames: old " Round(oldPreviewMs,2) " ms, reuse " Round(1000*(finish-start)/freq,2) " ms.`n","*")
    Check("60 unchanged previews reuse GDI canvas",data["frame"].ptr,canvas)
    Check("60 unchanged previews preserve displayed HBITMAP",SendMessage(0x173,0,0,hwnd),displayed)
    candidate := [60,0,60,80], size := VocabImageClientSize(hwnd)
    outline := [Round(60*size[1]/120),0,Round(60*size[1]/120)-1,size[2]-1]
    expected := data["scaled"].Render([0,0,size[1],size[2]],size[1],size[2],outline)
    VocabImageRenderPreview(data,candidate)
    Check("different outline reuses canvas",data["frame"].ptr,canvas)
    Check("different outline updates HBITMAP",SendMessage(0x173,0,0,hwnd)!=displayed,true)
    for x in [0,Floor(size[1]/2),size[1]-1] {
        for y in [0,Floor(size[2]/2),size[2]-1] {
            a:=0,b:=0
            DllCall("gdiplus\GdipBitmapGetPixel","ptr",data["frame"].ptr,"int",x,"int",y,"uint*",&a)
            DllCall("gdiplus\GdipBitmapGetPixel","ptr",expected.ptr,"int",x,"int",y,"uint*",&b)
            Check("reused preview exact pixel " x ":" y,a,b)
        }
    }
    expected := ""
    VocabImageReset(data)
    Check("no image sent by load",Stats()["images"],0)
    Check("alternate profile available in selector",data["routes"].Length,2)
    Check("alternate uses own model, not vocabulary override",data["routes"][2]["model"],"fixture-alternate")
    Check("configured default selected",data["modelChoice"].Value,1)
    VocabImageFile(data,root "\no-such-file.png")
    Check("invalid replacement disables upload",data["generate"].Enabled,false)
    Check("invalid replacement releases frame",IsObject(data["frame"]),false)
    Check("invalid replacement releases frame source",IsObject(data["frameSource"]),false)
    VocabImageFile(data,fixture)
    hwnd:=data["picture"].Hwnd
    VocabImageDown(0,0,0x201,hwnd),VocabImageUp(0,0,0x202,hwnd)
    Check("invalid crop cannot fall back to full image",data["generate"].Enabled,false)
    VocabImageGenerate(data)
    Check("invalid crop sent nothing",Stats()["images"],0)
    VocabImageReset(data)
    Check("explicit full image reset enabled",data["generate"].Enabled,true)
    size:=VocabImageClientSize(data["picture"].Hwnd)
    hwnd:=data["picture"].Hwnd
    VocabImageDown(0,Ceil(size[1]/2),0x201,hwnd)
    VocabImageUp(0,size[1]|(size[2]<<16),0x202,hwnd)
    Check("native preview crop x",data["rect"][1],60)
    VocabImageGenerate(data)
    WaitReview()
    Check("closed picker releases presentation canvas",IsObject(data["frame"]),false)
    Check("closed picker releases presentation source",IsObject(data["frameSource"]),false)
    Check("one image call",Stats()["images"],1)
    Check("no text call",Stats()["text"],0)
    Check("crop dimensions transmitted",Stats()["width"],60)
    Check("crop height transmitted",Stats()["height"],80)
    Check("only blue crop pixels sent",Stats()["firstPixel"],"0000ff")
    Check("effective model in actual request",Stats()["model"],"fixture-vision")
    Check("existing key reused",Stats()["auth"],"Bearer test-only-key")
    Check("review does not overwrite previous text",w["source"].Value,"Previous draft.")
    Check("review before export",w["rows"].Length,0)
    Check("no Anki writes",Stats()["adds"],0)
    ClickButton(_vocabModal,"Use original text")
    WaitClosed()
    original:="Das war nur 1 ihrer speziellen Freunde."
    Check("recognized source accepted",w["source"].Value,original)
    Check("existing rows accepted",w["rows"].Length,1)
    Check("exact example",w["rows"][1]["example"],original)
    Check("one call after user review",Stats()["images"],1)
    Check("no automatic text mining",Stats()["text"],0)
    VocabUseEditSelection(w["source"],w["request"])
    SendMessage(0xB1,StrLen(original)-8,StrLen(original)-1,w["source"].Hwnd)
    VocabUseEditSelection(w["source"],w["request"])
    Check("selected source expression",w["request"].Value,"Freunde")
    w["request"].Value:=""
    _vocabState["autoCorrectSource"]:=true
    VocabImageOpen(), data:=_vocabImageDialog, VocabImageSetBitmap(data,bmp), VocabImageGenerate(data)
    WaitReview()
    Check("correction still one image call",Stats()["images"],2)
    ClickButton(_vocabModal,"Use corrected text")
    WaitClosed()
    fixed:="Das war nur einer ihrer speziellen Freunde."
    Check("correction preserves transcription",w["source"].Value,original)
    Check("reviewed correction examples",w["rows"][1]["example"],fixed)
    Check("correction cached independently",w["preparedSource"]["corrected"],fixed)
    VocabGenerate(false)
    WaitIdle()
    Check("manual generate reuses approved correction",Stats()["text"],1)
    Check("corrected source mined as text",Stats()["lastSource"],fixed)
    Check("no repeated image call",Stats()["images"],2)
    Check("no Anki writes until explicit add",Stats()["adds"],0)
    w["list"].Modify(1,"Select Focus")
    VocabAddSelectedWith((action,params)=>VocabAnkiRequest(endpoint,action,params))
    Check("explicit export uses existing Anki path",Stats()["adds"],1)
    Check("mock Anki receives reviewed corrected text",InStr(Stats()["fields"]["Example"],"einer ihrer")>0,true)
    Check("export never includes raw image data",InStr(VocabJson(Stats()["fields"]),"base64,")=0,true)
    _vocabState["autoCorrectSource"]:=false
    VocabImageOpen(), data:=_vocabImageDialog, VocabImageFile(data,fixture)
    data["modelChoice"].Choose(2),VocabImageSelectModel(data)
    Check("alternate explicit selection",data["route"]["model"],"fixture-alternate")
    VocabImageGenerate(data),WaitReview()
    Check("alternate model actual wire request",Stats()["model"],"fixture-alternate")
    ClickButton(_vocabModal,"Cancel"),WaitClosed()
    Check("cancel review preserves previous source",w["source"].Value,original)
    Check("cancel review preserves previous rows",w["rows"][1]["example"],fixed)
    Check("cancel review no additional Anki add",Stats()["adds"],1)
    VocabImageOpen(), data:=_vocabImageDialog,VocabImageFile(data,fixture),VocabImageGenerate(data),WaitReview()
    for control in _vocabModal {
        if control.Type="Edit" {
            control.Value:="Das ist eine korrigierte Transkription."
            break
        }
    }
    ClickButton(_vocabModal,"Use original text"),WaitClosed()
    Check("edited transcription preserved",w["source"].Value,"Das ist eine korrigierte Transkription.")
    Check("stale image rows discarded after edit",w["rows"].Length,0)
    Check("source edit did not silently call provider",Stats()["text"],1)
    ; Exercise the actual review's large-crop inspect action without another
    ; network call while panning or returning to the review.
    large := VocabImageBitmap.Blank(1080,1920)
    VocabImageOpen(), data:=_vocabImageDialog,VocabImageSetBitmap(data,large),VocabImageGenerate(data),WaitReview()
    Check("large selected crop preserves transmitted width",Stats()["width"],1080)
    Check("large selected crop preserves transmitted height",Stats()["height"],1920)
    review := _vocabModal
    imagesBefore := Stats()["images"]
    ClickButton(review,"Inspect full crop...")
    start := A_TickCount
    while _vocabModal = review {
        if A_TickCount-start > 2000
            throw Error("Full crop inspect dialog did not open.")
        Sleep(20)
    }
    inspect := _vocabModal
    Check("full crop inspect title",WinGetTitle("ahk_id " inspect.Hwnd),"Vocabulary Capture - Inspect crop")
    for control in inspect {
        if control.Type="Picture" {
            handle := SendMessage(0x173,0,0,control.Hwnd)
            dims := Buffer(A_PtrSize=8?32:24,0)
            Check("read native inspect bitmap",!!DllCall("GetObjectW","ptr",handle,"int",dims.Size,"ptr",dims),true)
            Check("inspect image taller than thumbnail",Abs(NumGet(dims,8,"int"))>120,true)
            break
        }
    }
    ClickButton(inspect,"Back to review")
    start := A_TickCount
    while _vocabModal != review {
        if A_TickCount-start > 2000
            throw Error("Did not return to image review.")
        Sleep(20)
    }
    Check("local inspect does not submit another image",Stats()["images"],imagesBefore)
    ClickButton(review,"Cancel"),WaitClosed()
    large := ""
    VocabShow(Map("sentence","Ask mode"),true,false,false)
    Check("no image capture in Ask mode",w["imageButton"].Visible,false)
    malformed:=Map("original_source",original,"entries",[Map("expression","Freund","meaning","friend","example",original,"translation","Friend")],"corrected_sentence","Das war nur 2 ihrer speziellen Freunde.","corrected_entries",[])
    parsed:=VocabImageParse(VocabJson(malformed),"German",true)
    Check("changed number not accepted",IsObject(parsed["correction"]),false)
    Check("unsafe correction preserves original",parsed["entries"][1]["example"],original)
    malformed["entries"][1]["example"]:=fixed
    parsed:=VocabImageParse(VocabJson(malformed),"German",false)
    Check("invented source example rejected",parsed["entries"].Length,0)
    ; The image route uses the configured default, but an OCR mismatch
    ; must retain the crop and requested word without accepting stale rows.
    study := VocabStudyDraft(_vocabState)
    study["pairs"]["English"] := "English"
    study["mode"] := "Automatic", study["default"] := "English"
    _vocabState["study"] := study
    VocabShow(Map("sentence",""),false,false,false)
    imagesBefore := Stats()["images"], textBefore := Stats()["text"]
    VocabImageOpen(), data:=_vocabImageDialog, VocabImageSetBitmap(data,bmp)
    data["expression"].Value := "Freund"
    VocabImageGenerate(data),WaitReview()
    Check("OCR mismatch retains explicit original review",WinGetTitle("ahk_id " _vocabModal.Hwnd),"Vocabulary Capture - Review image text")
    Check("mismatch made exactly one image request",Stats()["images"],imagesBefore+1)
    Check("mismatch accepts no stale vocabulary before confirmation",w["rows"].Length,0)
    ClickButton(_vocabModal,"Use original text"),WaitClosed()
    Check("different language rejects image vocabulary",w["rows"].Length,0)
    Check("selected expression preserved in reviewed text",w["request"].Value,"Freund")
    VocabGenerate(false),WaitIdle()
    Check("first text-only request preserves expression",Stats()["lastRequested"],"Freund")
    Check("empty result leaves retry scope",w["rows"].Length,0)
    VocabGenerate(false),WaitIdle()
    Check("second text-only request preserves expression",Stats()["lastRequested"],"Freund")
    Check("detected German after image default English",w["resultLanguage"],"German")
    Check("success releases targeted retry scope",w["imageRetry"],"")
    Check("no repeat image upload",Stats()["images"],imagesBefore+1)
    Check("two manual text-only calls",Stats()["text"],textBefore+2)
    _vocabState.Delete("study")
    ; Configured DeepSeek vision model can be selected without a network call.
    IniWrite("https://api.deepseek.com/chat/completions",SETTINGS_FILE,"mode_mock","endpoint")
    IniWrite("deepseek-flash",SETTINGS_FILE,"vocabulary_capture","model")
    IniWrite("test-deepseek-only",SETTINGS_FILE,"settings","default_api_key_deepseek")
    ReloadSettingsCache()
    Check("DeepSeek Flash vision route",VocabImageRoute()["provider"],"deepseek")
    deep:=GetBody("mode_mock","vocabulary_capture","read","","")
    APIAttachImage(deep,"deepseek",png)
    Check("DeepSeek Flash model",deep["model"],"deepseek-flash")
    Check("DeepSeek image content",deep["messages"][1]["content"][2]["type"],"image_url")
    Check("DeepSeek thinking unchanged",deep["reasoning_effort"],"none")
    for alias in ["deepseek-v4-flash","deepseek-v4-flash-vision-exp"] {
        IniWrite(alias,SETTINGS_FILE,"vocabulary_capture","model")
        ReloadSettingsCache()
        Check("documented DeepSeek vision alias retained",VocabImageRoute()["model"],alias)
    }
    IniWrite("deepseek-v4-pro",SETTINGS_FILE,"vocabulary_capture","model")
    ReloadSettingsCache()
    rejected:=false
    try VocabImageRoute()
    catch
        rejected:=true
    Check("unverified DeepSeek Pro vision blocked",rejected,true)
    options:=VocabImageRoutes(&notice)
    Check("unsupported default not silently replaced",IsObject(options["routes"][1]),false)
    Check("other configured model remains available",options["routes"][2]["model"],"fixture-alternate")
    FileAppend("PASS " checks " native image capture checks (mock provider).","*")
} catch as e {
    FileAppend("FAIL: " e.Message " (" e.Line ") " e.Stack,"**")
    exitCode:=1
} finally {
    if IsObject(_vocabImageDialog)
        try VocabImageClose(_vocabImageDialog)
    if IsObject(_vocabModal)
        try _vocabModal.Destroy()
    if IsObject(_vocabWindow)
        try _vocabWindow["gui"].Destroy()
    if pid
        try ProcessClose(pid)
    loaded:="",bmp:=""
    for _,path in [SETTINGS_FILE,DEBUG_LOG_FILE,portFile,VocabStatePath(),root "\synthetic.png"] {
        if FileExist(path)
            try FileDelete(path)
    }
    try DirDelete(root)
}
ExitApp(exitCode)

; Test both provider body shapes and the actual serializer with a synthetic
; 2 MiB base64 value; timing is diagnostic, not a flaky threshold.
CheckImageSerialization(gemini,png) {
    fixture := "A slash /, quote " Chr(34) ", backslash \, newline`n, tab`t, control " Chr(1) " · Größe 中文"
    body := GetBody("mode_mock","vocabulary_capture",fixture,"","")
    APIAttachImage(body,"openai",png)
    for payload in [gemini,body] {
        legacy := Jxon_dump(payload), compact := APISerializeBody(payload,true)
        old := Jxon_Load(&legacy), roundtrip := Jxon_Load(&compact)
        Check("image JSON roundtrip identical",StrCompare(Jxon_dump(old),Jxon_dump(roundtrip),true)=0,true)
        Check("default legacy JSON unchanged",APISerializeBody(payload),legacy)
    }
    big := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    loop 15
        big .= big
    sample := Map("messages",[Map("content",[Map("type","text","text",fixture),Map("type","image_url","image_url",Map("url","data:image/png;base64," big))])])
    freq := 0, start := 0, finish := 0, legacyTotal := 0, compactTotal := 0
    DllCall("QueryPerformanceFrequency","int64*",&freq)
    loop 3 {
        DllCall("QueryPerformanceCounter","int64*",&start)
        legacy := Jxon_dump(sample)
        DllCall("QueryPerformanceCounter","int64*",&finish)
        legacyTotal += finish-start
        DllCall("QueryPerformanceCounter","int64*",&start)
        compact := APISerializeBody(sample,true)
        DllCall("QueryPerformanceCounter","int64*",&finish)
        compactTotal += finish-start
    }
    Check("large image JSON avoids one escaped slash per repeated block",StrLen(legacy)-StrLen(compact),32770)
    parsed := Jxon_Load(&compact)
    Check("large data URI intact",StrCompare(parsed["messages"][1]["content"][2]["image_url"]["url"],"data:image/png;base64," big,true)=0,true)
    Check("large JSON preserves escaped prompt",StrCompare(parsed["messages"][1]["content"][1]["text"],fixture,true)=0,true)
    FileAppend("Image JSON 2 MiB synthetic: legacy " Round(1000*legacyTotal/freq/3,2) " ms, compact " Round(1000*compactTotal/freq/3,2) " ms; " StrLen(legacy) " -> " StrLen(compact) " characters.`n","*")
}

GuiResources(kind) => DllCall("GetGuiResources","ptr",DllCall("GetCurrentProcess","ptr"),"uint",kind,"uint")

Check(name,actual,expected) {
    global checks
    if actual != expected
        throw Error(name ": expected " expected ", got " actual)
    checks++
}
Stats() {
    global endpoint
    return VocabAnkiRequest(endpoint,"testStats")
}
WaitReview() {
    global _running,_vocabModal,_vocabWindow
    start:=A_TickCount
    while _running || !IsObject(_vocabModal) {
        if A_TickCount-start>10000
            throw Error("Image review timed out: " _vocabWindow["status"].Text)
        Sleep(20)
    }
}
WaitClosed() {
    global _vocabModal
    start:=A_TickCount
    while IsObject(_vocabModal) {
        if A_TickCount-start>2000
            throw Error("Review did not close")
        Sleep(20)
    }
}
WaitIdle() {
    global _running,_vocabBusy,_vocabWindow
    start:=A_TickCount
    while _running || _vocabBusy || _vocabWindow.Get("pending",false) {
        if A_TickCount-start>10000
            throw Error("Request timed out")
        Sleep(20)
    }
}
ClickButton(g,label) {
    for control in g {
        if control.Type="Button" && control.Text=label {
            PostMessage(0xF5,0,0,control.Hwnd)
            return
        }
    }
    throw Error("Button not found: " label)
}
