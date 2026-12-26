using System;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Security.Cryptography;

class UpdateFixture {
    static void Check(bool ok){if(!ok)throw new Exception("Update check failed");}
    static void Reject(Action test){
        try{test();}catch(InvalidDataException){return;}
        throw new Exception("Invalid update accepted");
    }
    static void Main(string[] args){
        var asset=new Updater.FileInfoDto{name="DiveCue-win-x64.zip",size=3,
            digest="sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            browser_download_url="https://github.com/huangchengsir/DiveCue/releases/download/v1.0.0/DiveCue-win-x64.zip"};
        var release=new Updater.Release{tag_name="v1.0.0",assets=new[]{asset}};
        Check(Updater.Select(release)==asset);
        release.prerelease=true;Reject(()=>Updater.Select(release));release.prerelease=false;
        asset.browser_download_url="https://example.org/zip";Reject(()=>Updater.Select(release));
        Updater.Download(new MemoryStream(Encoding.UTF8.GetBytes("abc")),asset,Stream.Null);
        Reject(()=>Updater.Download(new MemoryStream(Encoding.UTF8.GetBytes("xyz")),asset,Stream.Null));
        Reject(()=>Updater.Download(new MemoryStream(new byte[4]),asset,Stream.Null));
        var parent=Path.GetFullPath(args[0]);
        var root=Path.Combine(parent,"current");
        var fresh=Path.Combine(parent,"new");
        var backup=Path.Combine(parent,"backup");
        Directory.CreateDirectory(root);
        File.WriteAllText(Path.Combine(root,"original.txt"),"old");
        foreach(string path in new[]{"../outside.txt","/absolute","bad:ads","hidden\\bad","NUL.txt"}){
            using(var ms=new MemoryStream()){
                using(var z=new ZipArchive(ms,ZipArchiveMode.Create,true)){z.CreateEntry("DiveCue-win-x64/"+path);}
                ms.Position=0;Reject(()=>Updater.Unpack(ms,fresh,args[2]));
            }
        }
        using(var stream=File.OpenRead(args[1]))Updater.Unpack(stream,fresh,args[2]);
        try{Updater.Swap(root,fresh,backup,()=>{throw new IOException("fixture");});}
        catch(IOException){}
        Check(File.Exists(Path.Combine(root,"original.txt")) && Directory.Exists(fresh));
        bool started=false;
        Updater.Swap(root,fresh,backup,()=>{started=File.Exists(Path.Combine(root,"DiveCue.exe"));});
        Check(started&&File.Exists(Path.Combine(backup,"original.txt")));
        Console.WriteLine("Actual archive, digest, path checks, rollback and replacement OK");
    }
}
