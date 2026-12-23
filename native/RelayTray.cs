using System;
using System.Drawing;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace SkydiveBridge {
internal sealed class RelayTray : IDisposable {
    readonly Action<string> emit;
    readonly NotifyIcon icon;
    readonly ContextMenuStrip menu=new ContextMenuStrip();
    readonly ToolStripMenuItem state=new ToolStripMenuItem("正在等待授权");
    readonly ToolStripMenuItem toggle=new ToolStripMenuItem("暂停派发");
    readonly string file;
    bool paused,ready,draining,polling,disposed;
    string lastError,lastDetection;
    readonly Timer timer=new Timer{Interval=1300};
    readonly Dictionary<string,Icon> images=new Dictionary<string,Icon>();
    readonly ToolStripMenuItem counts=new ToolStripMenuItem("读取队列…"){Enabled=false};
    static readonly string Dir=AppDomain.CurrentDomain.BaseDirectory;
    void Launch(string exe){
        try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(
            Path.Combine(Dir,exe)){WorkingDirectory=Dir,UseShellExecute=false});}
        catch(Exception){icon.ShowBalloonTip(4000,"启动失败","请检查发行包中文件是否齐全。",ToolTipIcon.Warning);}
    }
    internal void ReportSkydive(){
        if(!disposed)emit("SKYDIVE "+(RelayClient.SessionDisconnected()?"unknown":RelayClient.ProbeSkydive()));
    }
    async void Refresh(){
        if(disposed||polling)return;
        polling=true;
        try{
            var json=await Task.Run(()=>RelayClient.Request("/health"));
            if(disposed)return;
            var h=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(json);
            string phase=Convert.ToString(h["state"]);
            string cause=h.ContainsKey("failure")?Convert.ToString(h["failure"]):"";
            bool busy=h.ContainsKey("active");
            ready=phase=="ready"||phase=="paused";
            paused=phase=="paused";draining=phase=="draining"||phase=="stopped";
            desktopRecording.Checked=DesktopRecording;
            string detection=Convert.ToString(h["skydiveStatus"]);
            bool blocked=detection!="running";
            toggle.Enabled=ready&&!blocked&&(!paused||Object.Equals(h["canResume"],true));
            string badge=draining||!ready?"app_icon":blocked||cause!=""?"error":paused?"paused":busy?"busy":"ready";
            icon.Icon=images[badge];
            counts.Text="执行中  "+(busy?"1":"0")+"       排队  "+h["queued"];
            string title=draining?"正在退出":!ready?"等待授权":cause=="history_write_failed"?"已暂停 · 记录写入失败":
                blocked?(detection=="missing"?"未检测到 Skydive":"Skydive 检测异常"):
                cause=="skydive_missing"||cause=="skydive_unknown"?(busy?"Skydive 已恢复 · 等待回执":"Skydive 已恢复 · 请确认派发"):
                cause!=""?"已暂停 · 请检查任务":paused?"已暂停":busy?"执行中 · "+h["active"]:"就绪 · 等待任务";
            Status(title);
            if(cause=="history_write_failed"&&lastError!=cause)HistoryFailed();
            if(ready&&blocked&&lastDetection=="running")
                icon.ShowBalloonTip(3500,"已暂停新派发",detection=="missing"?"当前会话未检测到 Skydive，请重新打开官方客户端。":"暂时无法确认 Skydive 进程，请检查运行诊断。",ToolTipIcon.Warning);
            if(ready)lastDetection=detection;
            lastError=cause;
        }catch(Exception){
            if(!disposed){toggle.Enabled=false;icon.Icon=images["error"];Status("无法读取服务状态");}
        }finally{polling=false;}
    }
    internal static readonly string History=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"SkydiveRelay","history");
    static readonly string Disabled=Path.Combine(Path.GetDirectoryName(History),"recording.off");
    internal bool Recording {get{return !File.Exists(Disabled);}}
    static readonly string DesktopFlag=Path.Combine(Path.GetDirectoryName(History),"desktop-recording.on");
    internal bool DesktopRecording {get{return File.Exists(DesktopFlag);}}
    readonly ToolStripMenuItem desktopRecording=new ToolStripMenuItem("新任务默认录屏（所有屏幕，含通知）"){CheckOnClick=true};
    readonly ToolStripMenuItem stopVideo=new ToolStripMenuItem("停止本次录屏"){Enabled=false};
    PanelRecorder activeScreen;
    internal void SetScreen(PanelRecorder movie){
        activeScreen=movie;
        Status(movie==null?"正在保存录像":"桌面执行");
        if(movie!=null&&movie.Capturing)
            icon.ShowBalloonTip(3500,"DiveCue 正在录屏","录制所有屏幕，不录音。可在托盘停止本次录屏。",ToolTipIcon.Info);
    }
    void StopDesktop(){
        if(activeScreen==null||!activeScreen.Capturing)return;
        activeScreen.StopFrames(false);
        Status("已停止录屏 · 任务继续执行");
    }
    internal RelayTray(string config,Action<string> send) {
        emit=send;
        var parts=config.Split(' ');
        if(parts.Length!=4 || parts[0]!="CONNECT" ||
           !Regex.IsMatch(parts[1],@"\Ahttp://127\.0\.0\.1:[0-9]{1,5}\z") ||
           !Regex.IsMatch(parts[3],@"\A[0-9a-f]{64}\z") ||
           !Regex.IsMatch(parts[2],@"\A[0-9a-f]{64}\z")) throw new InvalidDataException();
        var dir=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"SkydiveRelay");
        Directory.CreateDirectory(dir);
        file=Path.Combine(dir,"session-"+System.Diagnostics.Process.GetCurrentProcess().SessionId+".bin");
        var secure=ProtectedData.Protect(Encoding.UTF8.GetBytes(parts[1]+"\n"+parts[2]+"\n"+parts[3]),null,DataProtectionScope.CurrentUser);
        File.WriteAllBytes(file,secure);
        foreach(string name in new[]{"app_icon","busy","ready","paused","error"})
            images.Add(name,new Icon(Path.Combine(Dir,name+".ico"),SystemInformation.SmallIconSize));
        menu.Font=new Font("Microsoft YaHei UI",9.5f);
        menu.ShowImageMargin=false;menu.ShowCheckMargin=true;
        menu.RenderMode=ToolStripRenderMode.System;
        state.Enabled=false;
        var open=menu.Items.Add("DiveCue   ·   打开控制台",null,(s,e)=>Launch("RelayConsole.exe"));
        open.Font=new Font(menu.Font,FontStyle.Bold);
        menu.Items.Add(state);menu.Items.Add(counts);
        menu.Items.Add(new ToolStripSeparator());
        toggle.Enabled=false;
        toggle.Click+=(s,e)=>{
            if(!ready||draining)return;
            toggle.Enabled=false;
            emit(paused?"RESUME":"PAUSE");
            Status("正在确认服务状态…");
        };
        menu.Items.Add(toggle);
        menu.Items.Add("接口调试与任务编排",null,(s,e)=>Launch("RelayTools.exe"));
        var connect=new ToolStripMenuItem("连接信息");
        connect.DropDownItems.Add("复制 HTTP 地址",null,(s,e)=>Copy(parts[1]));
        connect.DropDownItems.Add("复制 WebSocket 地址",null,(s,e)=>Copy(parts[1].Replace("http:","ws:")+"/ws"));
        connect.DropDownItems.Add("复制本次访问密钥",null,(s,e)=>Copy(parts[2]));
        menu.Items.Add(connect);
        desktopRecording.Checked=DesktopRecording;
        desktopRecording.Click+=(s,e)=>{
            try{
                if(desktopRecording.Checked)File.WriteAllText(DesktopFlag,"on");
                else{File.Delete(DesktopFlag);StopDesktop();}
                Status(DesktopRecording?"新任务默认录屏":"已关闭默认录屏，保留任务单独设置");
            }catch(Exception){desktopRecording.Checked=DesktopRecording;Status("无法保存录屏设置");}
        };
        menu.Items.Add(desktopRecording);
        stopVideo.Click+=(s,e)=>StopDesktop();
        menu.Items.Add(stopVideo);
        menu.Items.Add("执行记录与回放",null,(s,e)=>{
            try{
                Directory.CreateDirectory(History);
                var index=Path.Combine(History,"index.html");
                System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(File.Exists(index)?index:History){UseShellExecute=true});
            }catch(Exception){Status("无法打开记录目录");}
        });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("完成当前任务后退出（取消排队）",null,(s,e)=>{
            draining=true;ready=false;toggle.Enabled=false;
            Status("等待当前任务结束");
            emit("QUIT");
        });
        icon=new NotifyIcon{Icon=images["app_icon"],Text="DiveCue",ContextMenuStrip=menu,Visible=true};
        icon.MouseClick+=(s,e)=>{if(e.Button==MouseButtons.Left)Launch("RelayConsole.exe");};
        timer.Tick+=(s,e)=>{ReportSkydive();Refresh();};
        timer.Start();
    }
    void Copy(string value) {
        try{Clipboard.SetText(value);}
        catch(System.Runtime.InteropServices.ExternalException){Status("剪贴板忙，请重试");}
    }
    internal void Ready(){ReportSkydive();if(!draining)Refresh();}
    internal void Status(string message){
        if(draining)message="正在退出";
        stopVideo.Enabled=activeScreen!=null&&activeScreen.Capturing;
        if(stopVideo.Enabled)message="● 正在录屏 · "+message;
        toggle.Text=paused?"恢复派发":"暂停派发";
        state.Text=message;
        icon.Text="DiveCue · "+message.Substring(0,Math.Min(40,message.Length));
    }
    internal void HistoryFailed(){
        paused=true;
        Status("已暂停 · 执行记录写入失败");
        icon.ShowBalloonTip(5000,"无法保存执行记录","请检查磁盘空间和目录权限，再点击恢复派发。",ToolTipIcon.Warning);
    }
    internal void ManualWait(){
        if(disposed)return;
        Status("等待手动回车");
        icon.ShowBalloonTip(6000,"DiveCue · 等待手动回车","请核对 Skydive 指令，60 秒内按一次 Enter。请勿重复发送。",ToolTipIcon.Info);
    }
    internal void Complete(int round,bool ok,string detail,string clip,bool notepad=false,bool removed=false){
        ReportSkydive();
        if(!ok)paused=true;
        Status(!ok?"已暂停 · "+detail:paused?"已暂停":"已完成第 "+round+" 条，等待任务");
        if(clip=="failed"){
            Status(ok?(paused?"已暂停 · 录像保存失败":detail=="finished_unverified"?"待核对 · 录像保存失败":"任务已核验 · 录像保存失败"):"已暂停 · 未核验且录像失败");
            icon.ShowBalloonTip(5000,"录像未保存",ok?"任务已完成。请检查磁盘空间和视频编码器。":"任务未核验，录像未保存。请先检查 Skydive。",ToolTipIcon.Warning);
          }else if(ok && detail=="finished_unverified")icon.ShowBalloonTip(3000,"DiveCue","桌面操作结束，请核对目标应用。",ToolTipIcon.Info);
          else if(notepad && !ok)icon.ShowBalloonTip(4500,"记事本对照未通过","请核对记事本焦点和执行记录。未派发 Skydive 任务。",ToolTipIcon.Warning);
          else if(ok && detail=="notepad_verified")icon.ShowBalloonTip(3500,"记事本对照通过","已确认记事本收到一次回车。请在执行记录查看进程权限。",ToolTipIcon.Info);
          else if(ok && detail=="draft_recovered")icon.ShowBalloonTip(3500,"DiveCue","已清理匹配的草稿，未发送任务。",ToolTipIcon.Info);
          else if(ok)icon.ShowBalloonTip(2600,"DiveCue","第 "+round+" 条任务已核验，打开控制台查看结果。",ToolTipIcon.Info);
        else if(!ok)icon.ShowBalloonTip(5500,"DiveCue · 已暂停",(removed?"发送失败，已自动清理本次草稿。":FailureHint(detail))+"（"+detail+"）请核对执行记录。",ToolTipIcon.Warning);
    }
    static string FailureHint(string detail){
        var input=Regex.Match(detail,@"\A(enter|button_key)_failed_([01])_([0-9]{1,10})_(vk|scan)\z");
        if(input.Success){
            string count=input.Groups[2].Value;
            string code=input.Groups[3].Value;
            return "Windows 接收 "+count+"/2 个按键事件"+(code=="0"?"":"，错误 "+code)+"。"+
                (count=="1"?"可能已触发，请勿重发。":"请检查输入框。");
        }
        switch(detail){
            case "draft_present":return "已有草稿，未覆盖。可到「连接与设置」核对清理。";
            case "draft_changed":return "输入框内容变化，未发送。";
            case "focus_denied":return "输入框未获得焦点。";
            case "send_disabled":return "发送按钮未启用。";
            case "send_not_available":case "button_not_invokable":return "没有可用的自动发送方式。";
            case "draft_retained":return "已尝试发送，草稿仍在，请勿重复派发。";
            default:return "未确认任务结果。";
        }
    }
    public void Dispose(){
        disposed=true;timer.Stop();timer.Dispose();
        icon.Visible=false;icon.Dispose();menu.Dispose();
        foreach(var image in images.Values)image.Dispose();
        try{File.Delete(file);}catch(IOException){}catch(UnauthorizedAccessException){}
    }
}
}
