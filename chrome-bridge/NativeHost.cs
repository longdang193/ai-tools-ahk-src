// One message in, one response out. No sockets, commands or logging.
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;

internal static class NativeHost {
    private const string Origin = "chrome-extension://jmndlcenklhmlgfgdidiebglicgnaocj/";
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
    private static string Mine(string json) {
        var serializer=new JavaScriptSerializer {MaxJsonLength=65536, RecursionLimit=8};
        Dictionary<string,object> payload=serializer.Deserialize<Dictionary<string,object>>(json);
        if (!Valid(payload)) return "invalid";
        IntPtr hwnd=FindWindow("AutoHotkeyGUI","AI Tools Vocabulary Capture Bridge v1");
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
        string status="invalid";
        try {
            if (args.Length==0 || (args[0]!=Origin && args[0]!=Origin.TrimEnd('/'))) status="unauthorized";
            else {
                Stream input=Console.OpenStandardInput();
                int size=BitConverter.ToInt32(ReadExactly(input,4),0);
                if (size>0 && size<=65536) status=Mine(new UTF8Encoding(false,true).GetString(ReadExactly(input,size)));
            }
        } catch { status="invalid"; }
        byte[] response=Encoding.UTF8.GetBytes("{\"status\":\""+status+"\"}");
        Stream output=Console.OpenStandardOutput();
        output.Write(BitConverter.GetBytes(response.Length),0,4);
        output.Write(response,0,response.Length);
        output.Flush();
    }
}
