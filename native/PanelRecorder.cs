using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace SkydiveBridge {
internal sealed class PanelRecorder : IDisposable {
    readonly Panel panel;
    readonly string temp,video;
    readonly Process encoder;
    readonly BinaryWriter output;
    readonly System.Windows.Forms.Timer ticker=new System.Windows.Forms.Timer{Interval=100};
    readonly Stopwatch elapsed=Stopwatch.StartNew();
    readonly byte[] pixels=new byte[960*660*4];
    int tick=-1,busy;
    volatile bool failed;
    public readonly string Name;
    internal PanelRecorder(Panel box,string root) {
        panel=box;
        Directory.CreateDirectory(root);
        Name=Guid.NewGuid().ToString("N")+".mp4";
        video=Path.Combine(root,Name);
        temp=Path.Combine(root,"partial-"+Name);
        var exe=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"PanelEncoder.exe");
        encoder=Process.Start(new ProcessStartInfo(exe,"\""+temp+"\""){
            UseShellExecute=false,CreateNoWindow=true,RedirectStandardInput=true});
        output=new BinaryWriter(encoder.StandardInput.BaseStream);
        ticker.Tick+=(s,e)=>Frame();
        ticker.Start();
        Frame();
    }
    // The only input is the client area of our own WinForms panel.
    internal void Frame(bool final=false) {
        int next=(int)(elapsed.ElapsedMilliseconds/200);
        if(final)next=Math.Max(tick+1,next);
        if(failed||next<=tick||Interlocked.CompareExchange(ref busy,1,0)!=0)return;
        try{
            using(var image=new Bitmap(panel.Width,panel.Height,PixelFormat.Format32bppRgb))
            using(var frame=new Bitmap(960,660,PixelFormat.Format32bppRgb)){
                panel.DrawToBitmap(image,new Rectangle(Point.Empty,image.Size));
                using(var g=Graphics.FromImage(frame)){
                    g.Clear(Color.FromArgb(242,241,237));
                    float scale=Math.Min(960f/image.Width,660f/image.Height);
                    float w=image.Width*scale,h=image.Height*scale;
                    g.DrawImage(image,(960-w)/2,(660-h)/2,w,h);
                }
                var bits=frame.LockBits(new Rectangle(0,0,960,660),ImageLockMode.ReadOnly,PixelFormat.Format32bppRgb);
                try{Marshal.Copy(bits.Scan0,pixels,0,pixels.Length);}
                finally{frame.UnlockBits(bits);}
            }
            tick=next;
            ThreadPool.QueueUserWorkItem(_=>{
                try{output.Write(next);output.Write(pixels);output.Flush();}
                catch(Exception){failed=true;}
                finally{Interlocked.Exchange(ref busy,0);}
            });
        }catch(Exception){failed=true;Interlocked.Exchange(ref busy,0);}
    }
    internal void StopFrames(){
        ticker.Stop();
        if(!SpinWait.SpinUntil(()=>Volatile.Read(ref busy)==0,500)){failed=true;return;}
        Frame(true);
    }
    internal bool Finish() {
        try{
            if(!SpinWait.SpinUntil(()=>Volatile.Read(ref busy)==0,3000))return false;
            output.Close();
            if(!encoder.WaitForExit(6000)||encoder.ExitCode!=0||failed)return false;
            File.Move(temp,video);
            return true;
        }catch(Exception){return false;}
        finally{Dispose();}
    }
    public void Dispose(){
        ticker.Dispose();
        try{if(!encoder.HasExited)encoder.Kill();}catch(Exception){}
        encoder.Dispose();
        try{output.Dispose();}catch(Exception){}
        try{File.Delete(temp);}catch(Exception){}
    }
}
}
