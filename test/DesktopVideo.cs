using System;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace SkydiveBridge {
// Interactive smoke test. Only capture the center of this opaque test window.
internal sealed class DesktopVideo : Form {
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point point);
    protected override bool ShowWithoutActivation {get{return true;}}
    protected override CreateParams CreateParams {
        get {var p=base.CreateParams;p.ExStyle|=0x08000000;return p;}
    }
    [STAThread] static int Main(){
        if(!PanelRecorder.IsAgentPointer(66,66,120,0x82800a8)
           ||!PanelRecorder.IsAgentPointer(53,53,96,0x82800a8)
           ||PanelRecorder.IsAgentPointer(32,32,120,0x82800a8)
           ||PanelRecorder.IsAgentPointer(93,93,120,0x80800a8)
           ||PanelRecorder.IsAgentPointer(66,30,120,0x82800a8))
            throw new Exception("Invalid Skydive pointer detection");
        for(int flags=0;flags<32;flags++){
            if(PanelRecorder.ShouldRecordDesktop((flags&1)!=0,(flags&2)!=0,(flags&4)!=0,(flags&8)!=0,(flags&16)!=0)!=((flags&17)!=0&&(flags&14)==0))
                throw new InvalidOperationException("Unsafe recording policy");
        }
        SetThreadDpiAwarenessContext(new IntPtr(-4));
        var root=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"fixture","desktop");
        var form=new DesktopVideo{Text="DiveCue video test",FormBorderStyle=FormBorderStyle.None,
            BackColor=Color.RoyalBlue,TopMost=true,ShowInTaskbar=false,StartPosition=FormStartPosition.CenterScreen,
            ClientSize=new Size(352,212)};
        form.Paint+=(s,e)=>{
            e.Graphics.FillRectangle(Brushes.White,16,16,320,20);
            e.Graphics.DrawString("DiveCue   /   Video test",SystemFonts.CaptionFont,Brushes.White,65,90);
        };
        var timer=new Timer{Interval=850};
        int phase=0,captures=0,atStop=0;
        PanelRecorder movie=null;
        timer.Tick+=(s,e)=>{
            switch(++phase){
                case 1:
                    movie=new PanelRecorder(null,root,()=>{
                        var r=form.RectangleToScreen(new Rectangle(16,16,320,180));
                        if(!PanelRecorder.DesktopBounds().Contains(r))throw new IOException();
                        for(int y=r.Top;y<r.Bottom;y+=12)for(int x=r.Left;x<r.Right;x+=12)
                            if(WindowFromPoint(new Point(x,y))!=form.Handle)throw new IOException();
                        captures++;
                        return r;
                    });
                    break;
                case 2:form.BackColor=Color.OrangeRed;form.Refresh();break;
                case 3:
                    movie.StopFrames(false);atStop=captures;
                    form.BackColor=Color.Lime;form.Refresh();
                    break;
                case 4:
                    timer.Stop();movie.StopFrames();form.Close();break;
            }
        };
        form.Shown+=(s,e)=>timer.Start();
        Application.Run(form);
        timer.Dispose();
        if(movie==null||!movie.Finish()||captures!=atStop||captures<5)return 1;
        Console.WriteLine(Path.Combine(root,movie.Name));
        return 0;
    }
}
}
