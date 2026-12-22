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
    readonly byte[] pixels;
    readonly int width,height;
    readonly Func<Rectangle> screen;
    readonly Func<bool> enabled;
    Bitmap source,frame;
    bool stopped;
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
    [StructLayout(LayoutKind.Sequential)]
    struct Rect {public int left,top,right,bottom;}
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent,IntPtr prev,string cls,string title);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hwnd,out Rect rect);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out int pid);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr hwnd,int index);
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr hwnd);
    int agentPid;
    internal static bool IsAgentPointer(int w,int h,uint dpi,int style){
        // Skydive uses separate square layers for its agent and the user's pointer.
        // The agent is ~53 logical pixels, the user layer ~26. Reject ambiguous UI.
        return dpi>0 && w==h && (style&0x00280020)==0x00280020 &&
            w*96>=dpi*46 && w*96<=dpi*60;
    }
    Point? AgentPointer(){
        var hwnd=IntPtr.Zero;
        Point? point=null;
        for(int i=0;i<40;i++){
            hwnd=FindWindowEx(IntPtr.Zero,hwnd,"OpenAI.Skydive.Overlay",null);
            if(hwnd==IntPtr.Zero)break;
            Rect rect;
            if(!IsWindowVisible(hwnd)||!GetWindowRect(hwnd,out rect))continue;
            int w=rect.right-rect.left,h=rect.bottom-rect.top;
            if(!IsAgentPointer(w,h,GetDpiForWindow(hwnd),GetWindowLong(hwnd,-20)))continue;
            int pid;
            if(GetWindowThreadProcessId(hwnd,out pid)==0)continue;
            if(agentPid!=pid){
                try{
                    using(var p=Process.GetProcessById(pid)){
                        if(!String.Equals(p.ProcessName,"Skydive",StringComparison.OrdinalIgnoreCase))continue;
                    }
                    agentPid=pid;
                }catch(Exception){continue;}
            }
            if(point.HasValue)return null;
            point=new Point(rect.left+w/2,rect.top+h/2);
        }
        return point;
    }
    internal static Rectangle DesktopBounds(){
        return new Rectangle(GetSystemMetrics(76),GetSystemMetrics(77),GetSystemMetrics(78),GetSystemMetrics(79));
    }
    int tick=-1,busy;
    volatile bool failed;
    public readonly string Name;
    internal static bool ShouldRecordDesktop(bool optedIn,bool skip,bool probe,bool recovery,bool taskVideo=false){
        return (optedIn||taskVideo)&&!skip&&!probe&&!recovery;
    }
    internal PanelRecorder(Panel box,string root,Func<Rectangle> desktop=null,Func<bool> stillEnabled=null) {
        if((box==null)==(desktop==null))throw new ArgumentException("Select one video source");
        screen=desktop;
        enabled=stillEnabled;
        width=screen==null?960:1920;
        height=screen==null?660:1080;
        pixels=new byte[width*height*4];
        panel=box;
        Directory.CreateDirectory(root);
        Name=Guid.NewGuid().ToString("N")+".mp4";
        video=Path.Combine(root,Name);
        temp=Path.Combine(root,"partial-"+Name);
        var exe=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"PanelEncoder.exe");
        encoder=Process.Start(new ProcessStartInfo(exe,"\""+temp+"\""+(screen==null?"":" --desktop")){
            UseShellExecute=false,CreateNoWindow=true,RedirectStandardInput=true});
        output=new BinaryWriter(encoder.StandardInput.BaseStream);
        ticker.Tick+=(s,e)=>Frame();
        ticker.Start();
        Frame();
    }
    void Capture(){
        var previous=screen==null?IntPtr.Zero:SetThreadDpiAwarenessContext(new IntPtr(-4));
        try{
            var bounds=screen==null?panel.ClientRectangle:screen();
            if(source==null||source.Size!=bounds.Size){
                if(source!=null)source.Dispose();
                source=new Bitmap(bounds.Width,bounds.Height,PixelFormat.Format32bppRgb);
            }
            if(screen==null)panel.DrawToBitmap(source,new Rectangle(Point.Empty,source.Size));
            else using(var g=Graphics.FromImage(source)){
                // Do not mark the RDP user's stationary cursor. During a fast jump an
                // overlay can move while copying the pixels, so skip uncertain frames.
                var before=AgentPointer();
                g.CopyFromScreen(bounds.Location,Point.Empty,bounds.Size,CopyPixelOperation.SourceCopy);
                if(before.HasValue && before==AgentPointer() && bounds.Contains(before.Value)){
                    var pointer=before.Value;
                    int radius=Math.Max(15,(int)Math.Round(16*Math.Max(bounds.Width/1920.0,bounds.Height/1080.0)));
                    var mark=new Rectangle(pointer.X-bounds.X-radius,pointer.Y-bounds.Y-radius,radius*2,radius*2);
                    g.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                    using(var outline=new Pen(Color.FromArgb(170,25,22,15),6))g.DrawEllipse(outline,mark);
                    using(var ring=new Pen(Color.FromArgb(255,214,50),3.5f))g.DrawEllipse(ring,mark);
                }
            }
        }finally{if(previous!=IntPtr.Zero)SetThreadDpiAwarenessContext(previous);}
    }
    internal void Frame(bool final=false) {
        int next=(int)(elapsed.ElapsedMilliseconds/200);
        if(stopped)return;
        if(next>=900||(enabled!=null&&!enabled())){StopFrames(false);return;}
        if(final)next=Math.Max(tick+1,next);
        if(failed||next<=tick||Interlocked.CompareExchange(ref busy,1,0)!=0)return;
        try{
            Capture();
            if(frame==null)frame=new Bitmap(width,height,PixelFormat.Format32bppRgb);
            using(var g=Graphics.FromImage(frame)){
                g.Clear(screen==null?Color.FromArgb(242,241,237):Color.Black);
                float scale=Math.Min((float)width/source.Width,(float)height/source.Height);
                float w=source.Width*scale,h=source.Height*scale;
                g.DrawImage(source,(width-w)/2,(height-h)/2,w,h);
            }
            var bits=frame.LockBits(new Rectangle(0,0,width,height),ImageLockMode.ReadOnly,PixelFormat.Format32bppRgb);
            try{Marshal.Copy(bits.Scan0,pixels,0,pixels.Length);}
            finally{frame.UnlockBits(bits);}
            tick=next;
            ThreadPool.QueueUserWorkItem(_=>{
                try{output.Write(next);output.Write(pixels);output.Flush();}
                catch(Exception){failed=true;}
                finally{Interlocked.Exchange(ref busy,0);}
            });
        }catch(Exception){
            // A desktop can disappear mid-task. Finalize the frames already written.
            if(screen==null||tick<0)failed=true;
            stopped=true;ticker.Stop();Interlocked.Exchange(ref busy,0);
        }
    }
    internal bool Capturing {get{return !stopped&&!failed;}}
    internal void StopFrames(bool final=true){
        ticker.Stop();
        if(final && !stopped && SpinWait.SpinUntil(()=>Volatile.Read(ref busy)==0,500))Frame(true);
        stopped=true;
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
        if(source!=null)source.Dispose();
        if(frame!=null)frame.Dispose();
        try{if(!encoder.HasExited)encoder.Kill();}catch(Exception){}
        encoder.Dispose();
        try{output.Dispose();}catch(Exception){}
        try{File.Delete(temp);}catch(Exception){}
    }
}
}
