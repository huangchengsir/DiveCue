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
        using var timer=new Timer(_=>Environment.Exit(9),null,25000,Timeout.Infinite);
        int stage=20;
        try {
            using var pipe=new NamedPipeClientStream(".","DiveCueCheck-"+key.ToString("N"),PipeDirection.InOut,
                PipeOptions.None,System.Security.Principal.TokenImpersonationLevel.Anonymous);
            pipe.Connect(15000);
            stage=21;
            if(!GetNamedPipeServerProcessId(pipe.SafePipeHandle,out uint server) || server!=pid)return 3;
            using var parent=Process.GetProcessById(pid);
            if(!string.Equals(parent.MainModule.FileName,trayPath,StringComparison.OrdinalIgnoreCase) ||
                parent.SessionId!=Process.GetCurrentProcess().SessionId)return 3;
            using var input=new StreamReader(pipe,new UTF8Encoding(false,true));
            using var output=new StreamWriter(pipe,new UTF8Encoding(false)){AutoFlush=true};
            stage=22;
            UIA.IUIAutomation ui=new UIA.CUIAutomation();
            if(ui.CreateTrueCondition()==null || Environment.Version.Major!=10 || !Environment.Is64BitProcess)return 4;
            stage=23;
            for(int i=0;i<3;i++){
                string request=input.ReadLine();
                if(request==null || !request.StartsWith("检查 ",StringComparison.Ordinal) ||
                   !Guid.TryParseExact(request.Substring(3),"N",out var id))return 5;
                output.WriteLine("OK "+id.ToString("N")+" "+Environment.ProcessId+" "+Environment.Version);
            }
            return 0;
        } catch(Exception){return stage;}
    }
    [System.Runtime.InteropServices.DllImport("kernel32.dll",SetLastError=true)]
    static extern bool GetNamedPipeServerProcessId(Microsoft.Win32.SafeHandles.SafePipeHandle handle,out uint pid);
#else
    [System.Runtime.InteropServices.DllImport("kernel32.dll",SetLastError=true)]
    static extern bool GetNamedPipeClientProcessId(Microsoft.Win32.SafeHandles.SafePipeHandle handle,out uint pid);
    // Only the child we launched may answer. Preserve startup failures (including
    // .NET host HRESULTs) instead of waiting for a pipe it will never open.
    static int EarlyExit(Process child,int fallback){
        if(!child.WaitForExit(400))return fallback;
        return child.ExitCode==0?15:child.ExitCode;
    }
    internal static int Run(string exe){
        if(!File.Exists(exe))return 10;
        string key=Guid.NewGuid().ToString("N");
        try{
            using(var pipe=new NamedPipeServerStream("DiveCueCheck-"+key,PipeDirection.InOut,1,PipeTransmissionMode.Byte,PipeOptions.Asynchronous))
            using(var child=Process.Start(new ProcessStartInfo(exe,"--check "+key+" "+Process.GetCurrentProcess().Id){
                UseShellExecute=false,WorkingDirectory=Path.GetDirectoryName(exe),CreateNoWindow=true
            })){
                try{
                    var connect=pipe.BeginWaitForConnection(null,null);
                    var clock=Stopwatch.StartNew();
                    var ready=connect.AsyncWaitHandle;
                    while(!ready.WaitOne(100)){
                        if(child.HasExited || clock.ElapsedMilliseconds>=15000)return EarlyExit(child,12);
                    }
                    pipe.EndWaitForConnection(connect);
                    ready.Dispose();
                    uint sender;
                    if(!GetNamedPipeClientProcessId(pipe.SafePipeHandle,out sender) || sender!=child.Id)return 3;
                    using(var input=new StreamReader(pipe,new UTF8Encoding(false,true)))
                    using(var output=new StreamWriter(pipe,new UTF8Encoding(false)){AutoFlush=true}){
                        for(int i=0;i<3;i++){
                            string id=Guid.NewGuid().ToString("N");
                            output.WriteLine("检查 "+id);
                            var response=input.ReadLineAsync();
                            if(!response.Wait(i==0?10000:3000))return EarlyExit(child,i==0?13:14);
                            if(response.Result==null)return EarlyExit(child,15);
                            var fields=response.Result.Split(' ');
                            Version version;
                            if(fields.Length!=4 || fields[0]!="OK" || fields[1]!=id || fields[2]!=sender.ToString() ||
                               !Version.TryParse(fields[3],out version) || version.Major!=10)return 7;
                        }
                    }
                    return child.WaitForExit(2000)?child.ExitCode:8;
                }catch(IOException){return EarlyExit(child,15);}
                catch(AggregateException){return EarlyExit(child,15);}
                finally{if(!child.HasExited)child.Kill();}
            }
        }catch(System.ComponentModel.Win32Exception){return 11;}
        catch(Exception){return 1;}
    }
#endif
}
}
