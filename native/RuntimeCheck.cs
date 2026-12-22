using System;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Text;
using System.Threading;

namespace SkydiveBridge {
internal static class RuntimeCheck {
#if NET10_0_OR_GREATER
    // The independent check has no path to RunWorker or desktop commands.
    internal static int Respond(string[] args,string trayPath){
        if(!Guid.TryParseExact(args[1],"N",out var key) || !int.TryParse(args[2],out int pid))return 2;
        using var timer=new Timer(_=>Environment.Exit(9),null,12000,Timeout.Infinite);
        using var pipe=new NamedPipeClientStream(".","DiveCueCheck-"+key.ToString("N"),PipeDirection.InOut,
            PipeOptions.None,System.Security.Principal.TokenImpersonationLevel.Anonymous);
        pipe.Connect(5000);
        if(!GetNamedPipeServerProcessId(pipe.SafePipeHandle,out uint server) || server!=pid)return 3;
        using var parent=Process.GetProcessById(pid);
        if(!string.Equals(parent.MainModule.FileName,trayPath,StringComparison.OrdinalIgnoreCase) ||
            parent.SessionId!=Process.GetCurrentProcess().SessionId)return 3;
        using var input=new StreamReader(pipe,new UTF8Encoding(false,true));
        using var output=new StreamWriter(pipe,new UTF8Encoding(false)){AutoFlush=true};
        UIA.IUIAutomation ui=new UIA.CUIAutomation();
        if(ui.CreateTrueCondition()==null || Environment.Version.Major!=10 || !Environment.Is64BitProcess)return 4;
        for(int i=0;i<3;i++){
            string request=input.ReadLine();
            if(request==null || !request.StartsWith("检查 ",StringComparison.Ordinal) ||
               !Guid.TryParseExact(request.Substring(3),"N",out var id))return 5;
            output.WriteLine("OK "+id.ToString("N")+" "+Environment.ProcessId+" "+Environment.Version);
        }
        return 0;
    }
    [System.Runtime.InteropServices.DllImport("kernel32.dll",SetLastError=true)]
    static extern bool GetNamedPipeServerProcessId(Microsoft.Win32.SafeHandles.SafePipeHandle handle,out uint pid);
#else
    [System.Runtime.InteropServices.DllImport("kernel32.dll",SetLastError=true)]
    static extern bool GetNamedPipeClientProcessId(Microsoft.Win32.SafeHandles.SafePipeHandle handle,out uint pid);
    internal static int Run(string exe){
        string key=Guid.NewGuid().ToString("N");
        try{
            using(var pipe=new NamedPipeServerStream("DiveCueCheck-"+key,PipeDirection.InOut,1,PipeTransmissionMode.Byte,PipeOptions.Asynchronous))
            using(var child=Process.Start(new ProcessStartInfo(exe,"--check "+key+" "+Process.GetCurrentProcess().Id){
                UseShellExecute=false,WorkingDirectory=Path.GetDirectoryName(exe),CreateNoWindow=true
            })){
                try{
                    var connect=pipe.BeginWaitForConnection(null,null);
                    if(!connect.AsyncWaitHandle.WaitOne(6500))return 6;
                    pipe.EndWaitForConnection(connect);
                    uint sender;
                    if(!GetNamedPipeClientProcessId(pipe.SafePipeHandle,out sender) || sender!=child.Id)return 3;
                    using(var input=new StreamReader(pipe,new UTF8Encoding(false,true)))
                    using(var output=new StreamWriter(pipe,new UTF8Encoding(false)){AutoFlush=true}){
                        for(int i=0;i<3;i++){
                            string id=Guid.NewGuid().ToString("N");
                            output.WriteLine("检查 "+id);
                            var response=input.ReadLineAsync();
                            if(!response.Wait(3000) || response.Result==null)return 6;
                            var fields=response.Result.Split(' ');
                            Version version;
                            if(fields.Length!=4 || fields[0]!="OK" || fields[1]!=id || fields[2]!=sender.ToString() ||
                               !Version.TryParse(fields[3],out version) || version.Major!=10)return 7;
                        }
                    }
                    return child.WaitForExit(2000) && child.ExitCode==0 ? 0 : 8;
                }finally{if(!child.HasExited)child.Kill();}
            }
        }catch(Exception){return 1;}
    }
#endif
}
}
