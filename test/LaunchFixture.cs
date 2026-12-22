using System;
using System.IO;
using System.Security.Principal;
using System.Threading;
using System.Diagnostics;

internal static class LaunchFixture {
    static void Check(bool ok,string msg){if(!ok)throw new Exception(msg);}
    static int Main(string[] args){
        try{
            bool start;
            if(args.Length!=0){
                if(args.Length!=1||(args[0]!="--standard-start"&&args[0]!="--standard-console"))return 2;
                Check(StandardLaunch.Route(args,out start),"child routing");
                Check(!StandardLaunch.NeedsReduction(),"child privileges");
                using(var user=WindowsIdentity.GetCurrent())
                using(var self=Process.GetCurrentProcess()){
                    string file=start?"service.ok":"console.ok";
                    File.WriteAllText(file+".tmp",user.User.Value+" "+self.SessionId);
                    File.Move(file+".tmp",file);
                }
                return 0;
            }
            Check(!StandardLaunch.Route(new[]{"--start","other"},out start),"extra args");
            Check(!StandardLaunch.Route(new[]{"--other"},out start),"unknown argument");
            if(!StandardLaunch.NeedsReduction()){
                Check(StandardLaunch.Route(new[]{"--start-net10"},out start)&&start,"net10 service");
                Check(StandardLaunch.Route(new[]{"--standard-net10"},out start)&&start,"net10 reduced service");
                Check(!StandardLaunch.Route(new[]{"--start-net10","alternate.exe"},out start),"net10 fixed path");
                Check(StandardLaunch.Route(new string[0],out start)&&!start,"normal console");
                Check(StandardLaunch.Route(new[]{"--start"},out start)&&start,"normal service");
            }else{
                bool blocked=false;
                try{StandardLaunch.Route(new[]{"--standard-start"},out start);}
                catch(InvalidOperationException){blocked=true;}
                Check(blocked,"restart loop guard");
            }
            Console.WriteLine("Launcher routing OK. Elevated parent = "+StandardLaunch.NeedsReduction());
            using(var user=WindowsIdentity.GetCurrent())
            using(var self=Process.GetCurrentProcess()){
                foreach(bool service in new[]{false,true}){
                    string file=service?"service.ok":"console.ok";
                    Check(!File.Exists(file),"fixture must run in a fresh directory");
                    if(StandardLaunch.NeedsReduction()){
                        Check(!StandardLaunch.Route(service?new[]{"--start"}:new string[0],out start),"must relaunch");
                    }else StandardLaunch.Restart(service);
                    for(int i=0;i<100&&!File.Exists(file);i++)Thread.Sleep(100);
                    Check(File.Exists(file),"missing child receipt "+file);
                    Check(File.ReadAllText(file)==user.User.Value+" "+self.SessionId,"identity or session changed");
                    Console.WriteLine(file+" same user, same session, standard rights");
                }
            }
            return 0;
        }catch(Exception error){
            Console.Error.WriteLine(error);
            return 1;
        }
    }
}
