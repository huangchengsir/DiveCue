using System;
using System.IO;
using System.IO.Pipes;
using System.Text;
using System.Threading;
using System.Diagnostics;
class CheckFixture {
    static int Main(string[] args) {
        if(args.Length!=3 || args[0]!="--check") return 2;
        string mode=File.ReadAllText("scenario.txt").Trim();
        if(mode=="engine")return unchecked((int)0x80131506);
        if(mode=="exit")return unchecked((int)0xE0434352);
        if(mode=="slow")Thread.Sleep(7200);
        if(mode=="hang")Thread.Sleep(60000);
        using(var pipe=new NamedPipeClientStream(".","DiveCueCheck-"+args[1],PipeDirection.InOut)){
            pipe.Connect(3000);
            if(mode=="disconnect")return 0;
            using(var input=new StreamReader(pipe,new UTF8Encoding(false,true)))
            using(var output=new StreamWriter(pipe,new UTF8Encoding(false)){AutoFlush=true}){
                for(int i=0;i<3;i++){
                    string line=input.ReadLine();
                    if(line==null)return 1;
                    if(mode=="bad") {output.WriteLine("invalid");return 0;}
                    if(mode=="late" && i==0)Thread.Sleep(4200);
                    output.WriteLine("OK "+line.Substring(3)+" "+Process.GetCurrentProcess().Id+" 10.0.16");
                }
            }
        }
        return 0;
    }
}
