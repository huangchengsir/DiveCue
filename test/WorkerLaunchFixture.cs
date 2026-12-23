using System;
using System.Diagnostics;
using System.IO;

internal static class WorkerLaunchFixture {
    static int Main(){
        var dir=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"net10");
        var key=Guid.NewGuid();
        foreach(bool session in new[]{false,true}){
            var info=Net10Worker.StartInfo(session,key);
            var args="\""+Path.Combine(dir,"DiveCueWorker.dll")+"\" "+
                (session?"--session":"--check")+" "+key.ToString("N")+" "+Process.GetCurrentProcess().Id;
            if(info.FileName!=Path.Combine(dir,"dotnet.exe") || info.WorkingDirectory!=dir ||
               info.Arguments!=args || info.UseShellExecute!=session ||
               info.Verb!=(session?"runas":"") || info.CreateNoWindow==session)return 1;
        }
        Console.WriteLine("Check and UAC launch target the same bundled .NET host and worker DLL");
        return 0;
    }
}
