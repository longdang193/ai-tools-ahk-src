;;;; AHK v2 - https://github.com/TheArkive/JXON_ahk2
;MIT License
;Copyright (c) 2021 TheArkive
;Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
;The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
;THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
;
; Example ===================================================================================
; ===========================================================================================

; Msgbox "The idea here is to create several nested arrays, save to text with jxon_dump(), and then reload the array with jxon_load().  The resulting array should be the same.`r`n`r`nThis is what this example shows."
; a := Map(), b := Map(), c := Map(), d := Map(), e := Map(), f := Map() ; Object() is more technically correct than {} but both will work.

; d["g"] := 1, d["h"] := 2, d["i"] := ["purple","pink","pippy red"]
; e["g"] := 1, e["h"] := 2, e["i"] := Map("1","test1","2","test2","3","test3")
; f["g"] := 1, f["h"] := 2, f["i"] := [1,2,Map("a",1.0009,"b",2.0003,"c",3.0001)]

; a["test1"] := "test11", a["d"] := d
; b["test3"] := "test33", b["e"] := e
; c["test5"] := "test55", c["f"] := f

; myObj := Map()
; myObj["a"] := a, myObj["b"] := b, myObj["c"] := c, myObj["test7"] := "test77", myObj["test8"] := "test88"

; g := ["blue","green","red"], myObj["h"] := g ; add linear array for testing

; q := Chr(34)
; textData2 := Jxon_dump(myObj,4) ; ===> convert array to JSON
; msgbox "JSON output text:`r`n===========================================`r`n(Should match second output.)`r`n`r`n" textData2

; newObj := Jxon_load(&textData2) ; ===> convert json back to array

; textData3 := Jxon_dump(newObj,4) ; ===> break down array into 2D layout again, should be identical
; msgbox "Second output text:`r`n===========================================`r`n(should be identical to first output)`r`n`r`n" textData3

; msgbox "textData2 = textData3:  " ((textData2=textData3) ? "true" : "false")

; ===========================================================================================
; End Example ; =============================================================================
; ===========================================================================================

; originally posted by user coco on AutoHotkey.com
; https://github.com/cocobelgica/AutoHotkey-JSON

Jxon_Load(&src, args*) {
    ; Opt-in strict parsing for bounded bridge contracts. Existing callers
    ; retain their legacy compatibility behaviour. The primitive-only mode
    ; also rejects booleans/null/floats rather than coercing them to IDs/text.
    strict := args.Length >= 1 && args[1] = "strict"
    primitiveOnly := strict && args.Length >= 2 && args[2]
	key := "", is_key := false
	stack := [ tree := [] ]
	next := '"{[01234567890-tfn'
	pos := 0
	
	while ( (ch := SubStr(src, ++pos, 1)) != "" ) {
		if InStr(" `t`n`r", ch)
			continue
		if !InStr(next, ch, true) {
			testArr := StrSplit(SubStr(src, 1, pos), "`n")
			
			ln := testArr.Length
			col := pos - InStr(src, "`n",, -(StrLen(src)-pos+1))

			msg := Format("{}: line {} col {} (char {})"
			,   (next == "")      ? ["Extra data", ch := SubStr(src, pos)][1]
			  : (next == "'")     ? "Unterminated string starting at"
			  : (next == "\")     ? "Invalid \escape"
			  : (next == ":")     ? "Expecting ':' delimiter"
			  : (next == '"')     ? "Expecting object key enclosed in double quotes"
			  : (next == '"}')    ? "Expecting object key enclosed in double quotes or object closing '}'"
			  : (next == ",}")    ? "Expecting ',' delimiter or object closing '}'"
			  : (next == ",]")    ? "Expecting ',' delimiter or array closing ']'"
			  : [ "Expecting JSON value(string, number, [true, false, null], object or array)"
			    , ch := SubStr(src, pos, (SubStr(src, pos)~="[\]\},\s]|$")-1) ][1]
			, ln, col, pos)

			throw Error(msg, -1, ch)
		}
		
		obj := stack[1]
        is_array := (obj is Array)
		
		if i := InStr("{[", ch) { ; start new object / map?
			val := (i = 1) ? Map() : Array()	; ahk v2
            if strict && stack.Length > 12
                throw Error("JSON nesting limit exceeded")
            if strict && !is_array && obj.Has(key)
                throw Error("Duplicate JSON property")
			is_array ? obj.Push(val) : obj[key] := val
			stack.InsertAt(1,val)
			
			next := '"' ((is_key := (ch == "{")) ? "}" : "{[]0123456789-tfn")
		} else if InStr("}]", ch) {
			stack.RemoveAt(1)
            next := (stack[1]==tree) ? "" : (stack[1] is Array) ? ",]" : ",}"
		} else if InStr(",:", ch) {
			is_key := (!is_array && ch == ",")
			next := is_key ? '"' : '"{[0123456789-tfn'
		} else { ; string | number | true | false | null
			if (ch == '"') { ; string
				i := pos
				while i := InStr(src, '"',, i+1) {
					val := StrReplace(SubStr(src, pos+1, i-pos-1), "\\", "\u005C")
					if (SubStr(val, -1) != "\")
						break
				}
				if !i ? (pos--, next := "'") : 0
					continue

                if strict {
                    rawString := SubStr(src, pos+1, i-pos-1)
                    if !RegExMatch(rawString, '\A(?:[^"\\\x00-\x1F]++|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*+\z')
                        throw Error("Invalid JSON string")
                }
				pos := i ; update pos

				val := StrReplace(val, "\/", "/")
				val := StrReplace(val, '\"', '"')
				, val := StrReplace(val, "\b", "`b")
				, val := StrReplace(val, "\f", "`f")
				, val := StrReplace(val, "\n", "`n")
				, val := StrReplace(val, "\r", "`r")
				, val := StrReplace(val, "\t", "`t")

				cursor := 1, decoded := ""
				while i := InStr(val, "\",, cursor) {
					if SubStr(val, i+1, 1) != "u"
						throw Error("Invalid JSON escape")

					hex := SubStr(val, i+2, 4)
					if !RegExMatch(hex, "i)^[0-9a-f]{4}$")
						throw Error("Invalid JSON Unicode escape")
					code := Integer("0x" hex), consumed := 6
					; A supplementary character is one escaped UTF-16 surrogate pair.
					if (code >= 0xD800 && code <= 0xDBFF) {
						lowHex := SubStr(val, i+8, 4)
						if SubStr(val, i+6, 2) != "\u" || !RegExMatch(lowHex, "i)^[0-9a-f]{4}$")
							throw Error("Invalid JSON surrogate pair")
						low := Integer("0x" lowHex)
						if (low < 0xDC00 || low > 0xDFFF)
							throw Error("Invalid JSON surrogate pair")
						code := 0x10000 + ((code - 0xD800) << 10) + low - 0xDC00
						consumed := 12
					} else if (code = 0 || (code >= 0xDC00 && code <= 0xDFFF)) {
						; AHK strings cannot faithfully store a NUL or a lone surrogate.
						throw Error("Unsupported JSON Unicode character")
					}
					decoded .= SubStr(val, cursor, i-cursor) . Chr(code)
					cursor := i+consumed
				}
				val := decoded . SubStr(val, cursor)
				
				if is_key {
					key := val, next := ":"
					continue
				}
			} else { ; number | true | false | null
				val := SubStr(src, pos, i := RegExMatch(src, "[\]\},\s]|$",, pos)-pos)
                if strict {
                    pattern := primitiveOnly ? "^-?(?:0|[1-9][0-9]*)$" : "^(?:true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)$"
                    if !RegExMatch(val,pattern)
                        throw Error("Invalid JSON primitive")
                }
                if IsInteger(val)
                    val += 0
                else if IsFloat(val)
                    val += 0
                else if (val == "true" || val == "false")
                    val := (val == "true")
                else if (val == "null")
                    val := ""
                else if is_key {
                    pos--, next := "#"
                    continue
                }
				
				pos += i-1
			}
			
            if strict && !is_array && obj.Has(key)
                throw Error("Duplicate JSON property")
			is_array ? obj.Push(val) : obj[key] := val
			next := obj == tree ? "" : is_array ? ",]" : ",}"
		}
	}
	
    if strict && (stack.Length != 1 || next != "" || tree.Length != 1)
        throw Error("Incomplete JSON document")
	return tree[1]
}

Jxon_Dump(obj, indent:="", lvl:=1, escapeSlashes:=true) {
	if IsObject(obj) {
        If !(obj is Array || obj is Map || obj is String || obj is Number)
			throw Error("Object type not supported.", -1, Format("<Object at 0x{:p}>", ObjPtr(obj)))
		
		if IsInteger(indent)
		{
			if (indent < 0)
				throw Error("Indent parameter must be a postive integer.", -1, indent)
			spaces := indent, indent := ""
			
			Loop spaces ; ===> changed
				indent .= " "
		}
		indt := ""
		
		Loop indent ? lvl : 0
			indt .= indent
        
        is_array := (obj is Array)
        
		lvl += 1
		outParts := []  ; Use array for efficient concatenation
		for k, v in obj {
			if IsObject(k) || (k == "")
				throw Error("Invalid object key.", -1, k ? Format("<Object at 0x{:p}>", ObjPtr(obj)) : "<blank>")
			
			if !is_array ;// key ; ObjGetCapacity([k], 1)
				outParts.Push((ObjGetCapacity([k]) ? Jxon_Dump(k, "", 1, escapeSlashes) : escape_str(k, escapeSlashes)) (indent ? ": " : ":"))
			
			outParts.Push(Jxon_Dump(v, indent, lvl, escapeSlashes))
			outParts.Push(indent ? ",`n" . indt : ",")
		}

		out := ""
		if (outParts.Length > 0) {
			; Join array and trim trailing comma
			out := ""
			for i, part in outParts
				out .= part
			
			out := Trim(out, ",`n" . indent)
			if (indent != "")
				out := "`n" . indt . out . "`n" . SubStr(indt, StrLen(indent)+1)
		}
		
		return is_array ? "[" . out . "]" : "{" . out . "}"
	
    } Else If (obj is Number)
        return obj
    
    Else { ; String

		if(obj == "true") 
			return "true"

		if(obj == "false")
			return "false"
		
        return escape_str(obj, escapeSlashes)
	}
	
    escape_str(obj, escapeSlashes) {
        ; Preserve all legacy escaping by default. Image requests omit only
        ; the optional forward-slash escape (RFC 8259).
        obj := StrReplace(obj,"\","\\")
        obj := StrReplace(obj,"`t","\t")
        obj := StrReplace(obj,"`r","\r")
        obj := StrReplace(obj,"`n","\n")
        obj := StrReplace(obj,"`b","\b")
        obj := StrReplace(obj,"`f","\f")
        if escapeSlashes
            obj := StrReplace(obj,"/","\/")
        obj := StrReplace(obj,'"','\"')
        
        while RegExMatch(obj, "[\x01-\x1F]", &control)
            obj := SubStr(obj, 1, control.Pos-1) . Format("\u{:04X}", Ord(control[0])) . SubStr(obj, control.Pos+1)
        return '"' obj '"'
    }
}
