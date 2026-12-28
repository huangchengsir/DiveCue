using System;
using System.IO;
using System.Diagnostics;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Net;
using System.Web.Script.Serialization;
using System.Collections.Generic;
using System.Windows.Forms;

// Shared by the dashboard, the unprivileged check and the one-time UAC launch.
// Both modes always use this package's host and assembly, never PATH or task input.
internal static class Net10Worker {
    static readonly string Folder=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"net10");
    static readonly string Host=Path.Combine(Folder,"dotnet.exe");
    static readonly string AssemblyPath=Path.Combine(Folder,"DiveCueWorker.dll");
    internal static bool Available {
        get {
            return File.Exists(Host) && File.Exists(AssemblyPath) &&
                File.Exists(Path.Combine(Folder,"DiveCueWorker.runtimeconfig.json")) &&
                File.Exists(Path.Combine(Folder,"DiveCueWorker.deps.json"));
        }
    }
    internal static ProcessStartInfo StartInfo(bool session,Guid id){
        if(!Available)throw new FileNotFoundException();
        return new ProcessStartInfo{
            FileName=Host,WorkingDirectory=Folder,
            Arguments="\""+AssemblyPath+"\" "+(session?"--session ":"--check ")+id.ToString("N")+" "+Process.GetCurrentProcess().Id,
            UseShellExecute=session,Verb=session?"runas":"",
            CreateNoWindow=!session,WindowStyle=ProcessWindowStyle.Hidden
        };
    }
}

internal static class RelayClient {
    static readonly byte[] OutputPurpose=Encoding.UTF8.GetBytes("DiveCue.saved-output.v1");
    static bool ConfirmMcp(string message){
        if(!Environment.UserInteractive)return false;
        using(var dialog=new Form()){
            dialog.Text="DiveCue · 允许本次 MCP 操作？";
            dialog.Width=620;dialog.Height=460;dialog.MinimumSize=dialog.Size;
            dialog.StartPosition=FormStartPosition.CenterScreen;
            dialog.MinimizeBox=false;dialog.MaximizeBox=false;
            var info=new Label{Dock=DockStyle.Top,Height=48,Padding=new Padding(12),
                Text="仅允许你刚刚请求且核对过的操作。下方内容来自 MCP 客户端。"};
            var detail=new TextBox{Dock=DockStyle.Fill,Multiline=true,ReadOnly=true,ScrollBars=ScrollBars.Vertical,
                TabStop=false,Text=message.Replace("\r","").Replace("\n","\r\n")};
            var buttons=new FlowLayoutPanel{Dock=DockStyle.Bottom,Height=56,Padding=new Padding(8),
                FlowDirection=FlowDirection.RightToLeft};
            var deny=new Button{Text="拒绝",DialogResult=DialogResult.Cancel,Width=110,Height=32};
            var allow=new Button{Text="仅允许本次",DialogResult=DialogResult.OK,Width=120,Height=32};
            buttons.Controls.Add(deny);buttons.Controls.Add(allow);
            dialog.Controls.Add(detail);dialog.Controls.Add(info);dialog.Controls.Add(buttons);
            dialog.CancelButton=deny;
            using(var countdown=new System.Windows.Forms.Timer{Interval=250}){
                var clock=Stopwatch.StartNew();
                dialog.Shown+=delegate{
                    deny.Focus();dialog.Activate();countdown.Start();
                };
                countdown.Tick+=delegate{
                    int left=50-(int)clock.Elapsed.TotalSeconds;
                    info.Text="仅允许你已核对的请求。 "+Math.Max(0,left)+" 秒后自动拒绝，超时不会提交。";
                    if(left<=0){countdown.Stop();dialog.Close();}
                };
                bool ok=dialog.ShowDialog()==DialogResult.OK;
                if(clock.Elapsed.TotalSeconds>=50)throw new PayloadException("approval_timeout");
                return ok;
            }
        }
    }
    static readonly JavaScriptSerializer Json=new JavaScriptSerializer();
    static string url,key,control;
    // Read-only and scoped to this interactive session. No UI automation or elevation.
    internal static string ProbeSkydive(){
        try{
            int session;
            using(var self=Process.GetCurrentProcess())session=self.SessionId;
            bool found=false,uncertain=false;
            foreach(var p in Process.GetProcessesByName("Skydive")){
                using(p){
                    try{if(p.SessionId==session)found=true;}
                    catch(InvalidOperationException){} // Exited during enumeration.
                    catch(System.ComponentModel.Win32Exception){uncertain=true;}
                }
            }
            return found?"running":uncertain?"unknown":"missing";
        }catch(InvalidOperationException){return "unknown";}
        catch(System.ComponentModel.Win32Exception){return "unknown";}
        catch(UnauthorizedAccessException){return "unknown";}
    }
    static void Connect(){
        var file=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "SkydiveRelay","session-"+Process.GetCurrentProcess().SessionId+".bin");
        var data=ProtectedData.Unprotect(File.ReadAllBytes(file),null,DataProtectionScope.CurrentUser);
        var parts=Encoding.UTF8.GetString(data).Split('\n');
        if((parts.Length!=2&&parts.Length!=3) || !Regex.IsMatch(parts[0],@"\Ahttp://127\.0\.0\.1:\d{1,5}\z") ||
            !Regex.IsMatch(parts[1],@"\A[a-f0-9]{64}\z"))throw new InvalidDataException();
        url=parts[0];key=parts[1];
        control=parts.Length==3?parts[2]:null;
    }
    internal static string Request(string path,string body=null){
        Connect();
        return Http(path,body,"ui");
    }
    sealed class PayloadException:Exception {
        internal PayloadException(string code):base(code){}
    }
    // Flutter sends the UTF-8 byte count, never the payload, in argv.
    // Dart's Windows pipe may not signal EOF after a multi-buffer write.
    // CLI callers that pipe plain JSON still use the bounded EOF protocol.
    [System.Runtime.InteropServices.DllImport("kernel32.dll")]
    static extern IntPtr GetStdHandle(int handle);
    internal static string ReadPayload(string[] args,int limit){
        int size=limit+1;
        bool framed=args.Length==2;
        if(framed){
            if(!int.TryParse(args[1],System.Globalization.NumberStyles.None,
                System.Globalization.CultureInfo.InvariantCulture,out size)||size<1)
                throw new PayloadException("invalid_length");
            if(size>limit)throw new PayloadException("http_413");
        }
        var bytes=new byte[size];
        int used=0;
        // ConsoleStream waits on the pipe handle before each read. Anonymous
        // Dart pipes can have buffered data without signalling that wait.
        using(var handle=new Microsoft.Win32.SafeHandles.SafeFileHandle(GetStdHandle(-10),false))
        using(var input=new FileStream(handle,FileAccess.Read,4096,false)){
            while(used<size){
                int n=input.Read(bytes,used,size-used);
                if(n==0)break;
                used+=n;
            }
        }
        if(used>limit)throw new PayloadException("http_413");
        if(used==0 || (framed&&used!=size))throw new EndOfStreamException();
        int start=!framed&&used>=3&&bytes[0]==239&&bytes[1]==187&&bytes[2]==191?3:0;
        return new UTF8Encoding(false,true).GetString(bytes,start,used-start);
    }
    internal static string ErrorCode(Exception error){
        if(error is EndOfStreamException)return "stdin_truncated";
        if(error is DecoderFallbackException)return "invalid_utf8";
        if(error is PayloadException)return error.Message;
        var web=error as WebException;
        if(web==null)return error is FileNotFoundException || error is DirectoryNotFoundException?"offline":"client_error";
        var response=web.Response as HttpWebResponse;
        if(response==null)return web.Status==WebExceptionStatus.Timeout?"timeout":"offline";
        using(response){
            string code="http_"+(int)response.StatusCode;
            try{
                using(var reader=new StreamReader(response.GetResponseStream())){
                    var data=Json.Deserialize<Dictionary<string,object>>(reader.ReadToEnd());
                    object detail;
                    if(data.TryGetValue("error",out detail) && Regex.IsMatch(detail as string??"",@"\A[a-z_]{1,48}\z"))code+=" "+detail;
                }
            }catch(Exception){}
            return code;
        }
    }
    static string Http(string path,string body=null,string channel=null){
        var req=(HttpWebRequest)WebRequest.Create(url+path);
        req.Proxy=null;req.AllowAutoRedirect=false;req.Timeout=5000;req.ReadWriteTimeout=5000;
        req.Headers["Authorization"]="Bearer "+key;
        if(path=="/dashboard"||path=="/control"||path=="/desktop"||path=="/library"){
            if(control==null)throw new InvalidDataException();
            req.Headers["X-Relay-Control"]=control;
        }
        if(channel!=null)req.Headers["X-Relay-Client"]=channel;
        if(body!=null){
            req.Method="POST";req.ContentType="application/json";
            var bytes=Encoding.UTF8.GetBytes(body);
            req.ContentLength=bytes.Length;
            using(var stream=req.GetRequestStream())stream.Write(bytes,0,bytes.Length);
        }
        using(var response=req.GetResponse())
        using(var reader=new StreamReader(response.GetResponseStream(),Encoding.UTF8))return reader.ReadToEnd();
    }
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll", ExactSpelling=true)]
    static extern bool WTSQuerySessionInformationW(IntPtr server, uint session, int info, out IntPtr data, out int bytes);
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll", ExactSpelling=true)]
    static extern void WTSFreeMemory(IntPtr data);
    // A disconnected RDP session can still have a running Skydive process.
    // Report only a positive disconnect. A failed query is not proof of one.
    internal static bool SessionDisconnected(){
        const int WTSConnectState=8, WTSDisconnected=4;
        IntPtr data;
        int bytes;
        if(!WTSQuerySessionInformationW(IntPtr.Zero,uint.MaxValue,WTSConnectState,out data,out bytes))return false;
        try{return bytes>=4 && data!=IntPtr.Zero && System.Runtime.InteropServices.Marshal.ReadInt32(data)==WTSDisconnected;}
        finally{WTSFreeMemory(data);}
    }
#if TRAY
#elif LAUNCHER
    [STAThread]
    static void Main(string[] args){
        try{
            bool start;
            if(!StandardLaunch.Route(args,out start))return;
            var dir=AppDomain.CurrentDomain.BaseDirectory;
            if(!start){
                Process.Start(new ProcessStartInfo(Path.Combine(dir,"RelayConsole.exe")){UseShellExecute=false,WorkingDirectory=dir});
                return;
            }
            bool net10=args[0]=="--start-net10" || args[0]=="--standard-net10";
            Mutex current;
            if(Mutex.TryOpenExisting(@"Local\SkydiveRelay.Tray",out current)){
                current.Dispose();
                Connect();
                var currentStatus=Json.Deserialize<Dictionary<string,object>>(Http("/health"));
                if(net10 && (!currentStatus.ContainsKey("workerRuntime") || !Object.Equals(currentStatus["workerRuntime"],"net10")))
                    throw new Exception("已有中转正在运行，请退出中转后再测试 .NET 10。");
                return;
            }
            var portable=File.Exists(Path.Combine(dir,"tray.mjs"));
            var node=portable?Path.Combine(dir,"node.exe"):File.ReadAllText(Path.Combine(dir,"node-path.txt")).Trim();
            var source=portable?dir:File.ReadAllText(Path.Combine(dir,"source-path.txt")).Trim();
            if(!Path.IsPathRooted(node)||!File.Exists(node)||!File.Exists(Path.Combine(source,"tray.mjs")))
                throw new Exception("请检查 Node.js 和中转源码路径，或重新构建。");
            using(var child=Process.Start(new ProcessStartInfo(node,net10?"tray.mjs --net10":"tray.mjs"){
                WorkingDirectory=source,UseShellExecute=false,CreateNoWindow=true,WindowStyle=ProcessWindowStyle.Hidden
            })){
                for(int i=0;i<160;i++){
                    if(child.WaitForExit(900)){
                        if(child.ExitCode==20)throw new Exception("执行记录正在被另一个中转实例使用。请检查托盘或其他登录会话。");
                        if(child.ExitCode==21)throw new Exception("无法打开执行记录。请检查本机存档目录、权限和磁盘空间。");
                        if(net10)throw new Exception(".NET 10 工作进程未启动。请在「连接与设置」中运行自检，并核对 Windows 授权结果。");
                        throw new Exception("服务已退出。请检查 Skydive 是否可用，并确认 UAC。");
                    }
                    try{
                        Connect();
                        var status=Json.Deserialize<Dictionary<string,object>>(Http("/health"));
                        if((string)status["state"]=="ready"||(string)status["state"]=="paused")return;
                    }catch(IOException){}catch(WebException){}
                }
                throw new Exception("等待授权超时，请检查托盘状态。");
            }
        }catch(Exception e){MessageBox.Show(e.Message,"DiveCue",MessageBoxButtons.OK,MessageBoxIcon.Warning);}
    }
#else
    static readonly string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"SkydiveRelay");
    static readonly string RunKey=@"Software\Microsoft\Windows\CurrentVersion\Run";
    static string StartupCommand(){return "\""+Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"SkydiveRelay.exe")+"\" --start";}
    static void LocalStatus(Dictionary<string,object> data){
        data["sessionDisconnected"]=SessionDisconnected();
        var dir=AppDomain.CurrentDomain.BaseDirectory;
        data["recording"]=!File.Exists(Path.Combine(Root,"recording.off"));
        data["desktopRecording"]=File.Exists(Path.Combine(Root,"desktop-recording.on"));
        data["net10Available"]=Net10Worker.Available;
        data["encoder"]=File.Exists(Path.Combine(dir,"PanelEncoder.exe"));
        data["remote"]=SystemInformation.TerminalServerSession;
        data["autostart"]=Object.Equals(Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\"+RunKey,"SkydiveRelay",""),StartupCommand());
        if(!data.ContainsKey("skydiveStatus")){
            var detection=ProbeSkydive();
            data["skydiveStatus"]=detection;
            data["skydive"]=detection=="running";
        }
        if(!data.ContainsKey("rows")){
            string file=Path.Combine(Root,"history","history.json");
            if(File.Exists(file)){
                try{
                    using(var input=new FileStream(file,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
                    using(var reader=new StreamReader(input,Encoding.UTF8))
                        data["rows"]=Json.DeserializeObject(reader.ReadToEnd());
                }catch(Exception){data["archiveUnreadable"]=true;}
            }
        }
    }
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern uint GetClipboardSequenceNumber();
    delegate bool WindowCallback(IntPtr window,IntPtr data);
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern bool EnumWindows(WindowCallback callback,IntPtr data);
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern bool IsWindowVisible(IntPtr window);
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr window,out int pid);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
    static extern int GetWindowText(IntPtr window,StringBuilder title,int capacity);
    // Only return a selected, tagged scalar. No clipboard reads during baseline collection.
    static object ReadResult(Dictionary<string,string> spec){
        if(SessionDisconnected())throw new PayloadException("capture_unavailable");
        string prefix=spec["prefix"];
        if(String.IsNullOrWhiteSpace(prefix)||prefix.Length>80)throw new PayloadException("capture_invalid");
        if(spec["type"]=="clipboard"){
            uint sequence=GetClipboardSequenceNumber();
            if(sequence==0)throw new PayloadException("capture_unavailable");
            if(!spec.ContainsKey("before"))return new {stamp=sequence.ToString()};
            if(spec["before"]==sequence.ToString())return new {error="capture_unchanged"};
            string raw=Clipboard.GetText(TextDataFormat.UnicodeText);
            if(sequence!=GetClipboardSequenceNumber()||!raw.StartsWith(prefix,StringComparison.Ordinal))
                return new {error="capture_missing"};
            return new {value=raw.Substring(prefix.Length).Trim()};
        }
        if(spec["type"]!="window")throw new PayloadException("capture_invalid");
        int session=Process.GetCurrentProcess().SessionId;
        var ids=new HashSet<int>();
        foreach(var p in Process.GetProcessesByName(spec["app"])){
            using(p){try{if(p.SessionId==session)ids.Add(p.Id);}catch(InvalidOperationException){}}
        }
        var matches=new List<string>();
        EnumWindows(delegate(IntPtr w,IntPtr data){
            int pid;
            GetWindowThreadProcessId(w,out pid);
            if(!ids.Contains(pid)||!IsWindowVisible(w))return true;
            var title=new StringBuilder(2048);
            int count=GetWindowText(w,title,title.Capacity);
            string raw=title.ToString();
            if(raw.StartsWith(prefix,StringComparison.Ordinal)){
                string value=raw.Substring(prefix.Length);
                int pos=value.IndexOf(" - ",StringComparison.Ordinal);
                if(pos>=0)value=value.Substring(0,pos);
                if(count>=title.Capacity-1)matches.Add("");
                matches.Add(value.Trim());
            }
            return true;
        },IntPtr.Zero);
        if(matches.Count>1)return new {error="capture_ambiguous"};
        return new {value=matches.Count==1?matches[0]:null};
    }
    [STAThread]
    static int Main(string[] args){
        Console.OutputEncoding=new UTF8Encoding(false);
        try{
            if(args.Length==2 && args[0]=="read-result"){
                var spec=Json.Deserialize<Dictionary<string,string>>(ReadPayload(args,4096));
                Console.WriteLine(Json.Serialize(ReadResult(spec)));return 0;
            }
            if(args.Length==2 && args[0]=="seal-output"){
                var payload=Encoding.UTF8.GetBytes(ReadPayload(args,32768));
                var bytes=ProtectedData.Protect(payload,OutputPurpose,DataProtectionScope.CurrentUser);
                using(var stream=Console.OpenStandardOutput())stream.Write(bytes,0,bytes.Length);
                return 0;
            }
            if(args.Length==2 && args[0]=="saved-output"){
                Guid key;
                if(!Guid.TryParseExact(args[1],"D",out key)||key.ToString("D")!=args[1])return 2;
                var file=Path.Combine(Root,"history","output-"+args[1]+".bin");
                if(!File.Exists(file)||new FileInfo(file).Length>65536)return 2;
                var bytes=ProtectedData.Unprotect(File.ReadAllBytes(file),OutputPurpose,DataProtectionScope.CurrentUser);
                var data=Json.Deserialize<Dictionary<string,object>>(new UTF8Encoding(false,true).GetString(bytes));
                if(!Object.Equals(data["key"],args[1]))return 2;
                Console.WriteLine(Json.Serialize(new{output=data["output"]}));return 0;
            }
            if(args.Length==2 && args[0]=="mcp-confirm"){
                var message=ReadPayload(args,262144);
                var approved=!SessionDisconnected()&&ConfirmMcp(message);
                Console.WriteLine(Json.Serialize(new{approved}));return 0;
            }
            if(args.Length==1 && (args[0]=="autostart-on"||args[0]=="autostart-off")){
                using(var run=Microsoft.Win32.Registry.CurrentUser.CreateSubKey(RunKey)){
                    if(args[0]=="autostart-on")run.SetValue("SkydiveRelay",StartupCommand());
                    else if(Object.Equals(run.GetValue("SkydiveRelay"),StartupCommand()))run.DeleteValue("SkydiveRelay",false);
                }
                Console.WriteLine("{}");return 0;
            }
            if(args.Length==1 && (args[0]=="desktop-record-on"||args[0]=="desktop-record-off")){
                Directory.CreateDirectory(Root);
                var flag=Path.Combine(Root,"desktop-recording.on");
                if(args[0]=="desktop-record-on")File.WriteAllText(flag,"on");else File.Delete(flag);
                Console.WriteLine("{}");return 0;
            }
            if(args.Length==1 && (args[0]=="record-on"||args[0]=="record-off")){
                Directory.CreateDirectory(Root);
                var file=Path.Combine(Root,"recording.off");
                if(args[0]=="record-on")File.Delete(file);else File.WriteAllText(file,"off");
                Console.WriteLine("{}");return 0;
            }
            if(args.Length==2 && args[0]=="play"){
                if(!Regex.IsMatch(args[1],@"\A[0-9a-f]{32}\.mp4\z"))return 2;
                var video=Path.Combine(Root,"history",args[1]);
                if(!File.Exists(video))throw new FileNotFoundException();
                Process.Start(new ProcessStartInfo(video){UseShellExecute=true});
                Console.WriteLine("{}");return 0;
            }
            if(args.Length==1 && args[0]=="history"){
                string file=Path.Combine(Root,"history","index.html");
                if(!File.Exists(file))throw new FileNotFoundException();
                Process.Start(new ProcessStartInfo(file){UseShellExecute=true});
                Console.WriteLine("{}");return 0;
            }
            if(args.Length==1 && args[0]=="skydive"){
                var detection=ProbeSkydive();
                Console.WriteLine(Json.Serialize(new {skydiveStatus=detection,skydive=detection=="running"}));
                return 0;
            }
            if(args.Length==1 && args[0]=="check-net10"){
                var dir=AppDomain.CurrentDomain.BaseDirectory;
                using(var check=Process.Start(new ProcessStartInfo(Path.Combine(dir,"DiveCueHost.exe"),"--check-net10"){
                    WorkingDirectory=dir,UseShellExecute=false,CreateNoWindow=true
                })){
                    if(!check.WaitForExit(38000)){
                        check.Kill();
                        Console.WriteLine(Json.Serialize(new {ok=false,code=16}));
                        return 0;
                    }
                    Console.WriteLine(Json.Serialize(new {ok=check.ExitCode==0,code=check.ExitCode}));
                    return 0;
                }
            }
            if(args.Length==1 && args[0]=="dashboard"){
                var data=new Dictionary<string,object>();
                try{
                    Connect();
                    data=Json.Deserialize<Dictionary<string,object>>(Http(control==null?"/health":"/dashboard"));
                    if(control==null)data["legacy"]=true;
                    data["endpoint"]=url;
                }catch(Exception e){
                    data["state"]=ErrorCode(e)=="offline"?"offline":"unreachable";
                }
                LocalStatus(data);
                Console.WriteLine(Json.Serialize(data));return 0;
            }
            Connect();
            if((args.Length==1||args.Length==2) && args[0]=="trigger-json"){
                Console.WriteLine(Http("/trigger",ReadPayload(args,4096)));return 0;
            }
            if(args.Length==2 && args[0]=="request" && Regex.IsMatch(args[1],@"\A[a-zA-Z0-9_-]{1,40}\z")){
                Console.WriteLine(Http("/requests/"+args[1]));return 0;
            }
            if(args.Length==2 && args[0]=="trigger" && Regex.IsMatch(args[1],@"\A[a-f0-9]{24}\z")){
                Console.WriteLine(Http("/trigger",Json.Serialize(new {id=args[1]})));return 0;
            }
            if((args.Length==1||args.Length==2) && (args[0]=="library" || args[0]=="control")){
                Console.WriteLine(Http("/"+args[0],ReadPayload(args,args[0]=="library"?131072:4096)));
                return 0;
            }
            if(args.Length==1 && args[0]=="health"){Console.WriteLine(Http("/health"));return 0;}
            if((args.Length==1||args.Length==2) && (args[0]=="submit-json"||args[0]=="submit-ui"||args[0]=="desktop")){
                Console.WriteLine(Http(args[0]=="desktop"?"/desktop":"/tasks",ReadPayload(args,4096),args[0]=="submit-ui"?"ui":"mcp"));
                return 0;
            }
            if(args.Length==2 && args[0]=="get" && Regex.IsMatch(args[1],@"\A[\w-]{1,40}\z")){
                Console.WriteLine(Http("/tasks/"+args[1]));return 0;
            }
            Console.Error.WriteLine("relay health | skydive | trigger <template-id> | desktop < JSON-on-stdin | get <id>");return 2;
        }catch(Exception e){Console.Error.WriteLine("RELAY_ERROR "+ErrorCode(e));return 1;}
    }
#endif
}
