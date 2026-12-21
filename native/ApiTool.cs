using System;
using System.IO;
using System.Diagnostics;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Collections.Generic;
using System.Web.Script.Serialization;

namespace SkydiveBridge {
internal sealed class ApiTool {
#if TOOL_UI
    [STAThread]
    static void Main(string[] args){
        if(args.Length==1 && args[0]=="--query"){RunQuery();return;}
        if(args.Length==1 && args[0]=="--studio"){Studio();return;}
        if(args.Length==0){
            var dir=AppDomain.CurrentDomain.BaseDirectory;
            Process.Start(new ProcessStartInfo(Path.Combine(dir,"RelayConsole.exe"),"--studio"){
                WorkingDirectory=dir,UseShellExecute=false});
        }
    }
#endif
    public string Name {get;set;}
    public string Url {get;set;}
    public string Headers {get;set;}
    public string Field {get;set;}
#if RECORD_FIXTURE
    static readonly string Root=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"fixture","tools");
#else
    static readonly string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"SkydiveRelay","tools");
#endif
    internal static string Location(string name){
        if(!Regex.IsMatch(name,@"\A[a-z][a-z0-9_-]{0,31}\z"))throw new InvalidDataException("工具名称仅限小写字母、数字、下划线和短横线，首位为字母。");
        return Path.Combine(Root,"tool-"+name+".bin");
    }
    internal void Save(){
        Directory.CreateDirectory(Root);
        var data=Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(this));
        var file=Location(Name);
        var temp=file+"."+Guid.NewGuid().ToString("N")+".tmp";
        try{
            File.WriteAllBytes(temp,ProtectedData.Protect(data,null,DataProtectionScope.CurrentUser));
            if(File.Exists(file))File.Replace(temp,file,null);
            else File.Move(temp,file);
        }finally{if(File.Exists(temp))File.Delete(temp);}
    }
    [ScriptIgnore]
    public string Revision {get;private set;}
    internal sealed class ChangedException : Exception {}
    internal static ApiTool Load(string name,string expected=null){
        var bytes=File.ReadAllBytes(Location(name));
        string revision;
        using(var sha=SHA256.Create())revision=BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-","").ToLowerInvariant();
        if(expected!=null && expected!=revision)throw new ChangedException();
        var data=ProtectedData.Unprotect(bytes,null,DataProtectionScope.CurrentUser);
        var tool=new JavaScriptSerializer().Deserialize<ApiTool>(Encoding.UTF8.GetString(data));
        tool.Revision=revision;
        if(tool.Name!=name)throw new InvalidDataException();
        return tool;
    }
    internal sealed class Result { internal string Body,Value,Status; internal bool Success; }
    internal Result Send(string method,string value,string body){
        if(!Regex.IsMatch(value,@"\A[A-Za-z0-9_-]{1,64}\z"))throw new InvalidDataException("参数限 1 至 64 个字母、数字、下划线或短横线。");
        Uri uri;
        if(!Uri.TryCreate(Url.Replace("{value}",value),UriKind.Absolute,out uri)||
           (uri.Scheme!="https" && !(uri.Scheme=="http" && uri.IsLoopback))||
           uri.UserInfo.Length!=0||uri.Fragment.Length!=0)throw new InvalidDataException("仅支持 HTTPS 或本机回环 HTTP，地址中不能带账户和片段。");
        if(Url.Contains("{value}")){
            int path=Url.IndexOf('/',Url.IndexOf("://",StringComparison.Ordinal)+3);
            if(path<0 || Url.IndexOf("{value}",StringComparison.Ordinal)<path ||
               uri.Authority!=new Uri(Url.Replace("{value}","sentinel")).Authority ||
               uri.Authority!=new Uri(Url.Replace("{value}","second")).Authority)
                throw new InvalidDataException("参数只能放在路径或查询字符串。");
        }
        var req=(HttpWebRequest)WebRequest.Create(uri);
        req.Method=method;req.Timeout=9000;req.ReadWriteTimeout=9000;req.AllowAutoRedirect=false;
        req.UseDefaultCredentials=false;req.AutomaticDecompression=DecompressionMethods.GZip|DecompressionMethods.Deflate;
        if(uri.IsLoopback)req.Proxy=null;
        foreach(var raw in Headers.Split('\n')){
            var line=raw.Trim();if(line=="")continue;
            int at=line.IndexOf(':');
            if(at<=0)throw new InvalidDataException("每行请求头格式为 Name: value");
            string key=line.Substring(0,at).Trim(),val=line.Substring(at+1).Trim();
            if(String.Equals(key,"Accept",StringComparison.OrdinalIgnoreCase))req.Accept=val;
            else if(String.Equals(key,"Content-Type",StringComparison.OrdinalIgnoreCase))req.ContentType=val;
            else req.Headers.Add(key,val);
        }
        if(method!="GET" && body.Length>0){
            var bytes=Encoding.UTF8.GetBytes(body);req.ContentLength=bytes.Length;
            if(String.IsNullOrEmpty(req.ContentType))req.ContentType="application/json";
            using(var stream=req.GetRequestStream())stream.Write(bytes,0,bytes.Length);
        }
        HttpWebResponse response;
        try{response=(HttpWebResponse)req.GetResponse();}
        catch(WebException e){response=e.Response as HttpWebResponse;if(response==null)throw;}
        using(response)
        using(var reader=new StreamReader(response.GetResponseStream(),Encoding.UTF8)){
            var data=new char[131073];
            var count=reader.ReadBlock(data,0,data.Length);
            if(count==data.Length)throw new InvalidDataException("响应超过 128K 字符。");
            var result=new Result{Body=new string(data,0,count),Status="HTTP "+(int)response.StatusCode,
                Success=(int)response.StatusCode>=200 && (int)response.StatusCode<300};
            if(result.Success && Regex.IsMatch(Field,@"\A[\w-]+(\.[\w-]+)*\z")){
                object field;
                try{field=new JavaScriptSerializer().DeserializeObject(result.Body);}catch(Exception){return result;}
                foreach(string part in Field.Split('.')){
                    var obj=field as Dictionary<string,object>;
                    if(obj==null||!obj.TryGetValue(part,out field))return result;
                }
                if(field is string||field is ValueType){
                    string s=Convert.ToString(field);
                    if(s.Length>0 && s.Length<=240 && !Regex.IsMatch(s,@"\p{Cc}"))result.Value=s;
                }
            }
            return result;
        }
    }
#if TOOL_UI
    static void RunQuery(){
        var json=new JavaScriptSerializer();
        string answer=null,error=null;
        try{
            using(var input=new StreamReader(Console.OpenStandardInput(),new UTF8Encoding(false,true))){
                var p=json.Deserialize<Dictionary<string,string>>(input.ReadToEnd());
                if(!Regex.IsMatch(p["revision"],@"\A[a-f0-9]{64}\z"))throw new InvalidDataException();
                var response=Load(p["tool"],p["revision"]).Send("GET",p["value"],"");
                answer=response.Value;
                if(answer==null)error=response.Success?"field_missing":"http_"+response.Status.Substring(5);
            }
        }catch(ChangedException){error="tool_changed";}
        catch(FileNotFoundException){error="tool_changed";}
        catch(DirectoryNotFoundException){error="tool_changed";}
        catch(WebException ex){error=ex.Status==WebExceptionStatus.Timeout?"timeout":"network";}
        catch(Exception){error="invalid_config";}
        using(var output=new StreamWriter(Console.OpenStandardOutput(),new UTF8Encoding(false)))
            output.Write(json.Serialize(new{value=answer,error=error}));
    }
    // Only successful GETs can issue a short-lived save ticket. Bind the exact
    // tested configuration without returning previously stored headers to Flutter.
    static readonly byte[] Purpose=Encoding.UTF8.GetBytes("Relay.Studio.TestedGet.v1");
    static object Handle(Dictionary<string,string> input,JavaScriptSerializer json){
        Func<string,string> get=k=>input.ContainsKey(k)?input[k]??"":"";
        string command=get("command"),name=get("name");
        if(command=="list"){
            var names=new List<string>();
            if(Directory.Exists(Root))foreach(string file in Directory.GetFiles(Root,"tool-*.bin")){
                var key=Path.GetFileNameWithoutExtension(file).Substring(5);
                if(Regex.IsMatch(key,@"\A[a-z][a-z0-9_-]{0,31}\z"))names.Add(key);
            }
            names.Sort(StringComparer.Ordinal);
            return new{names=names};
        }
        if(command=="load"||command=="delete"){
            var saved=Load(name,command=="delete"?get("revision"):null);
            if(command=="delete"){File.Delete(Location(name));return new{deleted=true};}
            return new{name=name,url=saved.Url,field=saved.Field,revision=saved.Revision,hasHeaders=saved.Headers.Length>0};
        }
        if(command=="save"){
            var bytes=ProtectedData.Unprotect(Convert.FromBase64String(get("ticket")),Purpose,DataProtectionScope.CurrentUser);
            var ticket=json.Deserialize<Dictionary<string,string>>(Encoding.UTF8.GetString(bytes));
            var tool=json.Deserialize<ApiTool>(ticket["config"]);
            if(tool.Name!=name||DateTime.UtcNow.Ticks>long.Parse(ticket["until"]))throw new InvalidDataException("验证已过期，请重新测试。");
            if(File.Exists(Location(name))){
                if(get("revision")=="")throw new InvalidDataException("此名称已存在，请先载入配置或使用新名称。");
                Load(name,get("revision"));
            }else if(get("revision")!="")throw new ChangedException();
            tool.Save();
            return new{revision=Load(name).Revision,hasHeaders=tool.Headers.Length>0};
        }
        if(command!="send")throw new InvalidDataException("未知操作");
        string method=get("method");
        if(!Regex.IsMatch(method,@"\A(GET|POST|PUT|PATCH|DELETE)\z"))throw new InvalidDataException("请求方法无效");
        var current=new ApiTool{Name=name,Url=get("url"),Field=get("field"),Headers=get("headers")};
        if(get("reuse")=="yes"){
            var prior=Load(name,get("revision"));
            if(current.Url!=prior.Url||method!="GET")throw new InvalidDataException("地址或请求方式变化，请重新填入请求头。");
            current.Headers=prior.Headers;
        }
        var timer=Stopwatch.StartNew();
        var result=current.Send(method,get("value"),get("body"));
        string proof=null;
        if(method=="GET" && result.Success && result.Value!=null && Regex.IsMatch(name,@"\A[a-z][a-z0-9_-]{0,31}\z")){
            var payload=json.Serialize(new{config=json.Serialize(current),until=DateTime.UtcNow.AddMinutes(10).Ticks.ToString()});
            proof=Convert.ToBase64String(ProtectedData.Protect(Encoding.UTF8.GetBytes(payload),Purpose,DataProtectionScope.CurrentUser));
        }
        return new{status=result.Status,body=result.Body,value=result.Value,ticket=proof,ok=result.Success,elapsed=timer.ElapsedMilliseconds};
    }
    static void Studio(){
        var json=new JavaScriptSerializer();
        object output;
        try{
            using(var input=new StreamReader(Console.OpenStandardInput(),new UTF8Encoding(false,true))){
                output=Handle(json.Deserialize<Dictionary<string,string>>(input.ReadToEnd()),json);
            }
        }catch(ChangedException){output=new{error="配置已变化，请重新载入。"};}
        catch(InvalidDataException e){output=new{error=e.Message};}
        catch(WebException e){output=new{error=e.Status==WebExceptionStatus.Timeout?"请求超时，请检查接口。":"连接失败，请检查地址和网络。"};}
        catch(Exception){output=new{error="操作失败，请检查工具配置、名称和请求格式。"};}
        using(var stream=new StreamWriter(Console.OpenStandardOutput(),new UTF8Encoding(false)))
            stream.Write(json.Serialize(output));
    }
#endif
}
}
