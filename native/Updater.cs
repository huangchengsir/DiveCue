using System;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Text;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal static class Updater {
    const string Repo="huangchengsir/DiveCue", Asset="DiveCue-win-x64.zip";
    const int MaxDownload=400*1024*1024;
    static readonly JavaScriptSerializer Json=new JavaScriptSerializer();
    internal sealed class Release {
        public string tag_name {get;set;}
        public bool draft {get;set;}
        public bool prerelease {get;set;}
        public FileInfoDto[] assets {get;set;}
    }
    internal sealed class FileInfoDto {
        public string name {get;set;}
        public string digest {get;set;}
        public string browser_download_url {get;set;}
        public int size {get;set;}
    }
    [System.Runtime.InteropServices.DllImport("kernel32.dll")]
    static extern IntPtr GetStdHandle(int handle);
    static FileStream Pipe(int id,FileAccess access){
        return new FileStream(new Microsoft.Win32.SafeHandles.SafeFileHandle(GetStdHandle(id),false),access,4096,false);
    }
    static void Say(object value){
        var bytes=Encoding.UTF8.GetBytes(Json.Serialize(value)+"\n");
        using(var output=Pipe(-11,FileAccess.Write))output.Write(bytes,0,bytes.Length);
    }
    static void Require(bool ok){if(!ok)throw new InvalidDataException();}
    static HttpWebResponse Open(string url){
        var uri=new Uri(url);
        for(int i=0;i<6;i++){
            Require(uri.Scheme=="https" && uri.IsDefaultPort && uri.UserInfo.Length==0 &&
                (uri.Host=="api.github.com" || uri.Host=="github.com" ||
                 uri.Host=="release-assets.githubusercontent.com" || uri.Host=="objects.githubusercontent.com"));
            var req=(HttpWebRequest)WebRequest.Create(uri);
            req.UserAgent="DiveCue-Updater";req.AllowAutoRedirect=false;
            req.Timeout=20000;req.ReadWriteTimeout=30000;
            var response=(HttpWebResponse)req.GetResponse();
            if(response.StatusCode==HttpStatusCode.OK)return response;
            using(response){
                Require((int)response.StatusCode>=300 && (int)response.StatusCode<400);
                uri=new Uri(uri,response.Headers["Location"]);
            }
        }
        throw new InvalidDataException();
    }
    internal static FileInfoDto Select(Release release){
        Require(!release.draft && !release.prerelease && Regex.IsMatch(release.tag_name,@"\Av\d{1,6}\.\d{1,6}\.\d{1,6}\z"));
        var zip=Array.Find(release.assets,x=>x.name==Asset);
        Require(zip!=null && zip.size>0 && zip.size<=MaxDownload &&
            Regex.IsMatch(zip.digest??"", @"\Asha256:[a-f0-9]{64}\z") &&
            zip.browser_download_url=="https://github.com/"+Repo+"/releases/download/"+release.tag_name+"/"+Asset);
        return zip;
    }
    static Release Latest(){
        using(var r=Open("https://api.github.com/repos/"+Repo+"/releases/latest"))
        using(var reader=new StreamReader(r.GetResponseStream(),Encoding.UTF8)){
            var buf=new char[1024*1024];
            int len=reader.ReadBlock(buf,0,buf.Length);
            Require(len<buf.Length);
            return Json.Deserialize<Release>(new string(buf,0,len));
        }
    }
    internal static void Download(Stream source,FileInfoDto asset,Stream output){
        var buffer=new byte[65536];
        int bytes=0,n,last=-1;
        using(var hash=SHA256.Create()){
            while((n=source.Read(buffer,0,buffer.Length))>0){
                bytes+=n;Require(bytes<=asset.size);
                output.Write(buffer,0,n);hash.TransformBlock(buffer,0,n,null,0);
                int percent=(int)(100L*bytes/asset.size);
                if(last!=percent){Say(new {percent});last=percent;}
            }
            hash.TransformFinalBlock(buffer,0,0);
            Require(bytes==asset.size && asset.digest=="sha256:"+BitConverter.ToString(hash.Hash).Replace("-","").ToLowerInvariant());
        }
    }
    internal static void Unpack(Stream input,string folder,string tag){
        const string top="DiveCue-win-x64/";
        long total=0;
        using(var zip=new ZipArchive(input,ZipArchiveMode.Read,true)){
            Require(zip.Entries.Count<30000);
            foreach(var entry in zip.Entries){
                string name=entry.FullName;
                Require(name.StartsWith(top,StringComparison.Ordinal) && !name.Contains("\\") && !name.Contains(":"));
                name=name.Substring(top.Length);
                if(name.Length==0)continue;
                foreach(string part in name.TrimEnd('/').Split('/')){
                    Require(part.Length>0 && !part.EndsWith(".") && !part.EndsWith(" ") &&
                        !Regex.IsMatch(part,@"^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant));
                }
                var dest=Path.GetFullPath(Path.Combine(folder,name));
                Require(dest.StartsWith(folder+"\\",StringComparison.OrdinalIgnoreCase));
                if(name.EndsWith("/"))continue;
                total+=entry.Length;Require(total<=1400L*1024*1024);
                Directory.CreateDirectory(Path.GetDirectoryName(dest));
                using(var source=entry.Open())
                using(var file=new FileStream(dest,FileMode.CreateNew,FileAccess.Write)){
                    byte[] buf=new byte[65536];
                    long remaining=entry.Length;
                    int read;
                    while((read=source.Read(buf,0,buf.Length))>0){
                        remaining-=read;Require(remaining>=0);file.Write(buf,0,read);
                    }
                    Require(remaining==0);
                }
            }
        }
        foreach(string file in new[]{"DiveCue.exe","RelayConsole.exe","relay.exe","DiveCueHost.exe","DiveCueUpdate.exe",
            "data\\app.so","node.exe","tray.mjs","library.mjs","flutter_windows.dll","net10\\DiveCueWorker.dll","net10\\dotnet.exe"}){
            Require(new FileInfo(Path.Combine(folder,file)).Length>0);
        }
        var manifest=Json.Deserialize<Dictionary<string,object>>(File.ReadAllText(Path.Combine(folder,"package.json")));
        Require((string)manifest["name"]=="divecue" && "v"+manifest["version"]==tag);
    }
    internal static void Swap(string root,string fresh,string backup,Action launch){
        Directory.Move(root,backup);
        try{
            Directory.Move(fresh,root);
            launch();
        }catch{
            if(Directory.Exists(root)&&!Directory.Exists(fresh))Directory.Move(root,fresh);
            Directory.Move(backup,root);
            throw;
        }
    }
    static void Reopen(string root){
        using(var app=Process.Start(new ProcessStartInfo(Path.Combine(root,"DiveCue.exe")){
            WorkingDirectory=root,UseShellExecute=false
        })){if(app==null)throw new IOException();}
    }
    static int Main(string[] args){
        ServicePointManager.SecurityProtocol=SecurityProtocolType.Tls12;
        string stage="metadata",scratch=null,root=null,backup=null;
        bool closed=false;
        try{
            if(args.Length==0){
                var release=Latest();var zip=Select(release);
                Say(new {tag=release.tag_name,zip.size,zip.digest});return 0;
            }
            Require(args.Length==3);
            using(var ui=Process.GetProcessById(int.Parse(args[0],CultureInfo.InvariantCulture))){
                var exe=ui.MainModule.FileName;
                Require(Path.GetFileName(exe).Equals("RelayConsole.exe",StringComparison.OrdinalIgnoreCase));
                root=Path.GetDirectoryName(exe);
                Require((File.GetAttributes(root)&FileAttributes.ReparsePoint)==0);
                var parent=Directory.GetParent(root).FullName;
                stage="prepare";
                // A portable release must live in its own application folder.
                var manifest=Json.Deserialize<Dictionary<string,object>>(File.ReadAllText(Path.Combine(root,"package.json")));
                Require((string)manifest["name"]=="divecue" && File.Exists(Path.Combine(root,"DiveCue.exe")) &&
                    File.Exists(Path.Combine(root,"tray.mjs")) && !Directory.Exists(Path.Combine(root,".git")));
                stage="metadata";
                var release=Latest();var zip=Select(release);
                Require(release.tag_name==args[1] && zip.digest==args[2]);
                stage="prepare";
                var temp=Path.Combine(parent,".dc-"+Guid.NewGuid().ToString("N"));
                Require(!Directory.Exists(temp));
                Directory.CreateDirectory(temp);
                scratch=temp;
                var fresh=Path.Combine(scratch,"new");
                backup=root+".backup-"+DateTime.Now.ToString("yyyyMMdd-HHmmss");
                Require(!Directory.Exists(backup));
                using(var stream=new FileStream(Path.Combine(scratch,"update.zip"),FileMode.CreateNew,FileAccess.ReadWrite,FileShare.None)){
                    stage="download";
                    using(var response=Open(zip.browser_download_url))
                    using(var input=response.GetResponseStream())Download(input,zip,stream);
                    stage="extract";Say(new {unpacking=true});
                    stream.Position=0;Unpack(stream,fresh,release.tag_name);
                }
                stage="install";
                Say(new {ready=true});
                using(var signal=Pipe(-10,FileAccess.Read)){
                    var answer=new byte[1];
                    if(signal.Read(answer,0,1)!=1||answer[0]!='Y')return 2;
                }
                Say(new {restart=true});
                if(!ui.WaitForExit(30000))return 2;
                closed=true;
                for(int i=0;;i++){
                    try{Swap(root,fresh,backup,()=>Reopen(root));break;}
                    catch(IOException){if(i>=20||!Directory.Exists(root)||Directory.Exists(backup))throw;Thread.Sleep(300);}
                }
            }
            return 0;
        }catch(Exception){
            if(!closed)Say(new {error=stage});
            else{
                MessageBox.Show("无法切换版本，请关闭占用安装目录的程序。旧版位置为 "+(Directory.Exists(backup)?backup:root),"DiveCue");
                if(Directory.Exists(root)&&!Directory.Exists(backup))try{Reopen(root);}catch(Exception){}
            }
            return 1;
        }finally{
            if(scratch!=null && Directory.Exists(scratch))try{Directory.Delete(scratch,true);}catch(Exception){}
        }
    }
}
