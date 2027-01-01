// One message in, one response out. No sockets, commands or logging.
using System;
using System.IO;
using System.Diagnostics;
using System.Threading;
using System.IO.Pipes;
using System.Linq;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;

internal static class NativeHost {
    private const string Origin = "chrome-extension://jmndlcenklhmlgfgdidiebglicgnaocj/";
    private const string Receiver = "AI Tools Vocabulary Capture Bridge v1";
    [StructLayout(LayoutKind.Sequential)] private struct CopyData {
        public IntPtr Tag;
        public int Size;
        public IntPtr Data;
    }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    private static extern IntPtr FindWindow(string cls, string name);
    [DllImport("user32.dll", SetLastError=true)]
    private static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr wp, ref CopyData lp, uint flags, uint ms, out IntPtr result);

    private static byte[] ReadExactly(Stream stream, int length) {
        byte[] bytes = new byte[length];
        for (int n=0; n<length;) {
            int read=stream.Read(bytes,n,length-n);
            if (read==0) throw new EndOfStreamException();
            n+=read;
        }
        return bytes;
    }
    private static bool Valid(Dictionary<string,object> payload) {
        object type,s,e,a,b;
        if (payload==null || payload.Count!=5 || !payload.TryGetValue("type",out type) || !Equals(type,"mine")
            || !payload.TryGetValue("sentence",out s) || !payload.TryGetValue("expression",out e)
            || !payload.TryGetValue("start",out a) || !payload.TryGetValue("end",out b)
            || !(s is string) || !(e is string) || !(a is int) || !(b is int)) return false;
        string sentence=(string)s,expression=(string)e; int start=(int)a,end=(int)b;
        return !String.IsNullOrWhiteSpace(sentence) && !String.IsNullOrWhiteSpace(expression)
            && sentence.Length<=4000 && expression.Length<=300 && sentence.IndexOf('\0')<0 && expression.IndexOf('\0')<0
            && start>=0 && end>start && end<=sentence.Length
            && !Char.IsLowSurrogate(sentence[start]) && !Char.IsHighSurrogate(sentence[end-1])
            && String.Equals(sentence.Substring(start,end-start),expression,StringComparison.Ordinal);
    }
    private static bool ValidTranslation(Dictionary<string,object> payload) {
        object type,source,target,items;
        if (payload==null || payload.Count!=4 || !payload.TryGetValue("type",out type) || !Equals(type,"translate")
            || !payload.TryGetValue("source",out source) || !payload.TryGetValue("target",out target)
            || !payload.TryGetValue("texts",out items) || !(source is string) || !(target is string)) return false;
        string[] langs="en de vi es fr it pt nl ja ko zh ru pl ar tr".Split(' ');
        if (!langs.Contains((string)source) || !langs.Contains((string)target) || Equals(source,target)) return false;
        var texts=items as System.Collections.IList;
        if (texts==null || texts.Count<1 || texts.Count>8) return false;
        int total=0;
        foreach (object item in texts) {
            var text=item as string;
            if (String.IsNullOrWhiteSpace(text) || text.Length>2000 || text.IndexOf('\0')>=0) return false;
            total+=text.Length;
        }
        return total<=6000;
    }
    private static bool ValidSmartText(object value, int max) {
        var text=value as string;
        if (text==null || text.Length>max) return false;
        for (int i=0; i<text.Length; i++) {
            char ch=text[i];
            if ((Char.IsControl(ch) && ch!='\t' && ch!='\r' && ch!='\n') || Char.IsLowSurrogate(ch)) return false;
            if (Char.IsHighSurrogate(ch) && (i+1>=text.Length || !Char.IsLowSurrogate(text[++i]))) return false;
        }
        return true;
    }
    private static bool ValidSmartFingerprint(object value) {
        var text=value as string;
        return text!=null && text.Length==32 && text.All(ch => (ch>='0' && ch<='9') || (ch>='a' && ch<='f'));
    }
    private static bool ValidSmartMerge(Dictionary<string,object> payload) {
        object type, fingerprint, language, context, items;
        if (payload==null || !payload.TryGetValue("type",out type)) return false;
        if (Equals(type,"smart_merge_context")) return payload.Count==1;
        if (!Equals(type,"smart_merge") || payload.Count!=5 || !payload.TryGetValue("fingerprint",out fingerprint)
            || !ValidSmartFingerprint(fingerprint) || !payload.TryGetValue("language",out language) || !(language is string)
            || !"en de vi es fr it pt nl ja ko zh ru pl ar tr".Split(' ').Contains((string)language)
            || !payload.TryGetValue("context",out context) || !ValidSmartText(context,1000)
            || !payload.TryGetValue("items",out items)) return false;
        var rows=items as System.Collections.IList;
        if (rows==null || rows.Count<1 || rows.Count>8) return false;
        int total=((string)context).Length;
        var ids=new HashSet<int>();
        foreach (object row in rows) {
            var item=row as Dictionary<string,object>;
            object id,primary,support;
            if (item==null || item.Count!=3 || !item.TryGetValue("id",out id) || !(id is int) || (int)id<0 || !ids.Add((int)id)
                || !item.TryGetValue("primary",out primary) || !item.TryGetValue("support",out support)
                || !ValidSmartText(primary,1200) || !ValidSmartText(support,1200)
                || (String.IsNullOrWhiteSpace((string)primary) && String.IsNullOrWhiteSpace((string)support))) return false;
            total+=((string)primary).Length+((string)support).Length;
        }
        return total<=6000;
    }
    private static string Reply(string status) { return "{\"status\":\""+status+"\"}"; }
    // AHK creates its receiver asynchronously after configuration/startup and
    // any bridge repair. A context receipt is local and never sends captions
    // to the provider, so only this preflight may briefly wait for startup.
    // Never retry WM_COPYDATA or wait for a restarted receiver on paid requests.
    private static IntPtr FindReceiver(bool waitForStartup) {
        IntPtr hwnd=FindWindow("AutoHotkeyGUI",Receiver);
        if (hwnd!=IntPtr.Zero || !waitForStartup) return hwnd;
        const int timeoutMs=2000;
        var timer=Stopwatch.StartNew();
        while (timer.ElapsedMilliseconds<timeoutMs) {
            int remaining=timeoutMs-(int)timer.ElapsedMilliseconds;
            if (remaining<=0) break;
            Thread.Sleep(Math.Min(50,remaining));
            hwnd=FindWindow("AutoHotkeyGUI",Receiver);
            if (hwnd!=IntPtr.Zero) return hwnd;
        }
        return IntPtr.Zero;
    }
    private static string SubtitleOperation(Dictionary<string,object> payload, JavaScriptSerializer serializer, string rawSmartJson=null) {
        bool smart=rawSmartJson!=null;
        if (!(smart?ValidSmartMerge(payload):ValidTranslation(payload))) return Reply("invalid");
        IntPtr hwnd=FindReceiver(smart && Equals(payload["type"],"smart_merge_context"));
        if (hwnd==IntPtr.Zero) return Reply("not_running");
        string token=Guid.NewGuid().ToString("N");
        var security=new PipeSecurity();
        security.SetAccessRuleProtection(true,false);
        security.AddAccessRule(new PipeAccessRule(WindowsIdentity.GetCurrent().User,PipeAccessRights.FullControl,AccessControlType.Allow));
        using (var pipe=new NamedPipeServerStream("AI-Tools-Subtitle-"+token,PipeDirection.In,1,
                PipeTransmissionMode.Byte,PipeOptions.Asynchronous,65536,65536,security)) {
            var connection=pipe.BeginWaitForConnection(null,null);
            string canonical;
            if (smart) {
                // Preserve the exact request JSON until the stricter AHK
                // decoder checks it; dictionary serialization would otherwise
                // erase duplicate keys or permissively parsed primitive types.
                string raw=rawSmartJson.Trim();
                if (!raw.StartsWith("{") || !raw.EndsWith("}")) return Reply("invalid");
                canonical=raw.Substring(0,raw.Length-1)+",\"reply\":\""+token+"\"}";
            } else {
                payload["reply"]=token;
                canonical=serializer.Serialize(payload);
            }
            if ((canonical.Length+1)*2>65536) return Reply("invalid");
            IntPtr pointer=Marshal.StringToCoTaskMemUni(canonical);
            try {
                var data=new CopyData { Tag=new IntPtr(0x56434D32), Size=(canonical.Length+1)*2, Data=pointer };
                IntPtr reply;
                if (SendMessageTimeout(hwnd,0x4A,IntPtr.Zero,ref data,2,4000,out reply)==IntPtr.Zero)
                    return Reply("unavailable");
                if (reply.ToInt64()!=1) return Reply(reply.ToInt64()==2?"busy":"rejected");
            } finally { Marshal.FreeCoTaskMem(pointer); }
            if (!connection.AsyncWaitHandle.WaitOne(28000)) return Reply("timeout");
            pipe.EndWaitForConnection(connection);
            byte[] chunk=new byte[4096];
            using (var buffer=new MemoryStream()) {
                var deadline=DateTime.UtcNow.AddSeconds(3);
                while (true) {
                    var read=pipe.BeginRead(chunk,0,chunk.Length,null,null);
                    int left=(int)(deadline-DateTime.UtcNow).TotalMilliseconds;
                    if (left<=0 || !read.AsyncWaitHandle.WaitOne(left)) return Reply("timeout");
                    int n=pipe.EndRead(read);
                    if (n==0) break;
                    if (buffer.Length+n>65536) return Reply("response_too_large");
                    buffer.Write(chunk,0,n);
                }
                var answer=serializer.Deserialize<Dictionary<string,object>>(new UTF8Encoding(false,true).GetString(buffer.ToArray()));
                string encoded=serializer.Serialize(answer);
                return Encoding.UTF8.GetByteCount(encoded)>65536 ? Reply("response_too_large") : encoded;
            }
        }
    }
    private static string Mine(string json) {
        var serializer=new JavaScriptSerializer {MaxJsonLength=65536, RecursionLimit=8};
        Dictionary<string,object> payload=serializer.Deserialize<Dictionary<string,object>>(json);
        if (!Valid(payload)) return "invalid";
        IntPtr hwnd=FindWindow("AutoHotkeyGUI",Receiver);
        if (hwnd==IntPtr.Zero) return "not_running";
        string canonical=serializer.Serialize(payload);
        IntPtr pointer=Marshal.StringToCoTaskMemUni(canonical);
        try {
            var data=new CopyData { Tag=new IntPtr(0x56434D31), Size=(canonical.Length+1)*2, Data=pointer };
            IntPtr reply;
            if (SendMessageTimeout(hwnd,0x4A,IntPtr.Zero,ref data,2,4000,out reply)==IntPtr.Zero) return "unavailable";
            return reply.ToInt64()==1 ? "ok" : reply.ToInt64()==2 ? "busy" : "rejected";
        } finally { Marshal.FreeCoTaskMem(pointer); }
    }
    public static void Main(string[] args) {
        string status="invalid", responseJson=null;
        try {
            if (args.Length==0 || (args[0]!=Origin && args[0]!=Origin.TrimEnd('/'))) status="unauthorized";
            else {
                Stream input=Console.OpenStandardInput();
                int size=BitConverter.ToInt32(ReadExactly(input,4),0);
                if (size>0 && size<=65536) {
                    string json=new UTF8Encoding(false,true).GetString(ReadExactly(input,size));
                    var serializer=new JavaScriptSerializer {MaxJsonLength=65536,RecursionLimit=8};
                    var payload=serializer.Deserialize<Dictionary<string,object>>(json);
                    object type;
                    if (payload!=null && payload.TryGetValue("type",out type) && Equals(type,"translate"))
                        responseJson=SubtitleOperation(payload,serializer);
                    else if (payload!=null && payload.TryGetValue("type",out type) && (Equals(type,"smart_merge") || Equals(type,"smart_merge_context")))
                        responseJson=SubtitleOperation(payload,serializer,json);
                    else status=Mine(json);
                }
            }
        } catch { status="invalid"; }
        byte[] response=Encoding.UTF8.GetBytes(responseJson??Reply(status));
        Stream output=Console.OpenStandardOutput();
        output.Write(BitConverter.GetBytes(response.Length),0,4);
        output.Write(response,0,response.Length);
        output.Flush();
    }
}
