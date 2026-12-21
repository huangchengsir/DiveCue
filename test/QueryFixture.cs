using System;
using System.IO;
using System.Text.RegularExpressions;

namespace SkydiveBridge {
internal static class QueryFixture {
    static void Main(string[] args){
        if(args.Length!=1||!Regex.IsMatch(args[0],@"\A[0-9]{1,5}\z"))throw new InvalidDataException();
        foreach(string name in new[]{"orders","shipping","denied"}){
            var tool=new ApiTool{Name=name,Url="http://127.0.0.1:"+args[0]+"/"+name+"/{value}",
                Headers="X-Fixture: local",Field="data.result"};
            tool.Save();
            Console.WriteLine(ApiTool.Load(name).Revision);
        }
    }
}
}
