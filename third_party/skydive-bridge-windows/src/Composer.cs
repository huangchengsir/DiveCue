using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using UIA;

namespace SkydiveBridge
{
    // Only the native Skydive composer. Text goes through UI Automation.
    internal sealed class Composer
    {
        readonly IUIAutomation ui;
        readonly int pid;
        readonly IntPtr window;
        internal Composer(IUIAutomation automation,Result report=null)
        {
            ui = automation;
            window = Desktop.Window("Skydive", out pid);
            if(report!=null)Desktop.Describe(report,pid,"skydive");
            Desktop.Verify(pid);
        }

        internal sealed class View
        {
            internal IUIAutomationElement Rest, Editor, Send, Stop, Draft;
            internal bool Voice, SavedDraft;

            internal IUIAutomationValuePattern Value()
            {
                var value = Editor.GetCurrentPattern(10002) as IUIAutomationValuePattern;
                if (value == null || value.CurrentIsReadOnly != 0)
                    throw new BridgeError("editor_not_writable");
                return value;
            }

            internal string State()
            {
                if (Voice) return "voice_active";
                if (Stop != null) return "busy";
                if (SavedDraft || (Send != null && (Editor == null || Send.CurrentIsEnabled != 0))) return "draft_present";
                if (Editor != null) return String.IsNullOrEmpty(Value().CurrentValue) ? "ready" : "draft_present";
                return Rest != null ? "collapsed" : "controls_unavailable";
            }
        }

        internal View Read()
        {
            Desktop.CheckWindow(window, pid);
            var root = ui.ElementFromHandle(window);
            if (root.CurrentProcessId != pid || !Desktop.IsComposer(window)) throw new BridgeError("unexpected_window");
            var all = root.FindAll(TreeScope.TreeScope_Descendants, ui.CreateTrueCondition());
            var v = new View();
            for (int i = 0; i < all.Length; i++)
            {
                var e = all.GetElement(i);
                if (e.CurrentProcessId != pid || e.CurrentIsPassword != 0 || e.CurrentIsOffscreen != 0) continue;
                string id = e.CurrentAutomationId;
                int type = e.CurrentControlType;
                if (id == "SavedDraft"){
                    if(v.Draft!=null)throw new BridgeError("ambiguous_preview");
                    v.SavedDraft=true;v.Draft=e;
                }
                if (type == 50004 && (id == "TaskText" || e.CurrentName == "Control computer"))
                {
                    if (v.Editor != null) throw new BridgeError("ambiguous_editor");
                    v.Editor = e;
                }
                if (type != 50000) continue;
                string name = e.CurrentName ?? "";
                if (id == "Rest" || name == "Control computer") v.Rest = e;
                if (id == "Stop" || name == "Stop Skydive") v.Stop = e;
                if (IsSend(id,name)){
                    if(v.Send!=null)throw new BridgeError("ambiguous_send");
                    v.Send=e;
                }
                if (name.StartsWith("Mute") || name == "Stop listening" || name == "Disconnect voice"
                    || name == "Listening" || id == "Orb") v.Voice = true;
            }
            return v;
        }

        void Invoke(IUIAutomationElement button)
        {
            Desktop.CheckWindow(window, pid);
            if (button.CurrentProcessId != pid || button.CurrentIsEnabled == 0 || button.CurrentIsOffscreen != 0)
                throw new BridgeError("button_unavailable");
            var action = button.GetCurrentPattern(10000) as IUIAutomationInvokePattern;
            if (action == null) throw new BridgeError("button_not_invokable");
            action.Invoke();
        }

        [StructLayout(LayoutKind.Sequential)]
        struct GuiThreadInfo
        {
            internal int Size, Flags;
            internal IntPtr Active, Focus, Capture, MenuOwner, MoveSize, Caret;
            internal System.Drawing.Rectangle CaretRect;
        }

        [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(int thread, ref GuiThreadInfo info);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);

        [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
        static extern IntPtr SendMessageTimeout(IntPtr edit,uint message,IntPtr w,IntPtr l,uint flags,uint timeout,out IntPtr result);
        // Classic multiline Edit may lack UIA ValuePattern. Query counts only.
        static int EditCount(IntPtr edit,uint message){
            IntPtr result;
            if(SendMessageTimeout(edit,message,IntPtr.Zero,IntPtr.Zero,2,350,out result)==IntPtr.Zero)
                throw new BridgeError("notepad_unsupported");
            return result.ToInt32();
        }

        internal static void CheckNotepad(WaitHandle cancel,Result report)
        {
            int owner;
            IntPtr target;
            try{target=Desktop.Window("notepad",out owner);}
            catch(BridgeError){throw new BridgeError("notepad_window");}
            Desktop.Describe(report,owner,"notepad");
            var edit=Desktop.NotepadEdit(target,owner);
            const uint Length=0x000E,Lines=0x00BA;
            if(EditCount(edit,Length)!=0 || EditCount(edit,Lines)!=1)throw new BridgeError("notepad_not_empty");
            // The operator brings the empty window forward. Never force focus.
            var wait=Stopwatch.StartNew();
            while(Desktop.GetForegroundWindow()!=target && wait.ElapsedMilliseconds<15000)
                if(cancel.WaitOne(100))throw new BridgeError("cancelled");
            if(cancel.WaitOne(350))throw new BridgeError("cancelled");
            if(Desktop.NotepadEdit(target,owner)!=edit || EditCount(edit,Length)!=0)
                throw new BridgeError("notepad_focus");
            var info=new GuiThreadInfo{Size=Marshal.SizeOf(typeof(GuiThreadInfo))};
            foreach(int key in new[]{1,2,13,16,17,18,91,92})
                if(GetAsyncKeyState(key)<0)throw new BridgeError("key_held");
            if(!GetGUIThreadInfo(0,ref info) || info.Active!=target || info.Focus!=edit || info.MenuOwner!=IntPtr.Zero)
                throw new BridgeError("notepad_focus");
            Desktop.PressEnter(target,false,report);
            for(int i=0;i<12 && !cancel.WaitOne(80);i++){
                Desktop.CheckWindow(edit,owner);
                int size=EditCount(edit,Length);
                if((size==2 || size==1) && EditCount(edit,Lines)==2){
                    report.verified=true;
                    report.state="notepad_verified";
                    return;
                }
                if(size!=0)break;
            }
            throw new BridgeError("notepad_unconfirmed");
        }

        internal static bool IsSend(string id,string name)
        {
            // Exact UIA IDs also work with localized or icon-only composers.
            if(id=="Send" || id=="SendButton" || id=="SendTask" || id=="SendMessage"
                || id=="SendTaskButton" || id=="SendMessageButton" || id=="SendPromptButton")return true;
            var label=(name??"").Trim().ToLowerInvariant();
            foreach(var suffix in new[]{" (enter)","(enter)","（enter）","（回车）"," (return)",", enter","，回车"})
                if(label.EndsWith(suffix,StringComparison.Ordinal))label=label.Substring(0,label.Length-suffix.Length).TrimEnd();
            return label=="send" || label=="send prompt" || label=="submit task" || label=="send message" || label=="send task" || label=="send to skydive"
                || label.StartsWith("send, ",StringComparison.Ordinal) || label=="发送" || label=="发送消息" || label=="发送任务" || label=="提交任务" || label=="发送给 skydive"
                || label=="傳送" || label=="傳送訊息" || label=="傳送任務";
        }

        internal static bool EnterHint(string id,string help)
        {
            if(id!="TaskText")return false;
            string hint=(help??"").Trim().ToLowerInvariant().Replace(" ","");
            foreach(var prefix in new[]{"entertoshareyourscreenandsend","entertosend","pressentertosend",
                "按enter键发送","按回车键发送","按enter发送","按回车发送","按enter键共享屏幕并发送",
                "按enter共享屏幕并发送","按回车键共享屏幕并发送","按下enter鍵傳送"})
                if(hint==prefix || hint.StartsWith(prefix+".",StringComparison.Ordinal)
                    || hint.StartsWith(prefix+"。",StringComparison.Ordinal)
                    || hint.StartsWith(prefix+",",StringComparison.Ordinal)
                    || hint.StartsWith(prefix+"，",StringComparison.Ordinal))return true;
            return false;
        }
        static bool SupportsEnter(IUIAutomationElement editor)
        {
            return EnterHint(editor.CurrentAutomationId,editor.CurrentHelpText);
        }

        // Disabled buttons block keyboard submission. A possible send is never repeated.
        internal static string SelectSend(bool button,bool enabled,bool invokable,bool enter,bool focusable,long ms)
        {
            if(ms<400)return "wait";
            if(button && !enabled)return "send_disabled";
            if(button && invokable)return "invoke";
            if(enter && ms>=700)return "enter";
            if(button && !enter && focusable && ms>=700)return "space";
            return button?"button_not_invokable":"send_not_available";
        }

        // Only focus a positively identified Send button. Never press Space in the editor.
        void PressSendButton(View view,string message,WaitHandle cancel,Result report,bool edge)
        {
            var button=view.Send;
            if(Desktop.GetForegroundWindow()!=window)throw new BridgeError("focus_denied");
            button.SetFocus();
            if(cancel.WaitOne(140))throw new BridgeError("cancelled_before_send");
            var live=Read();
            if(live.Send==null || ui.CompareElements(live.Send,button)==0 ||
               live.Send.CurrentIsEnabled==0 || live.Send.CurrentHasKeyboardFocus==0 ||
               ui.CompareElements(live.Send,ui.GetFocusedElement())==0)
                throw new BridgeError("button_unavailable");
            if(!Exact(live,message,edge) || ui.CompareElements(live.Editor,view.Editor)==0)
                throw new BridgeError("draft_changed");
            var info=new GuiThreadInfo{Size=Marshal.SizeOf(typeof(GuiThreadInfo))};
            if(!GetGUIThreadInfo(0,ref info) || info.Active!=window || info.MenuOwner!=IntPtr.Zero)
                throw new BridgeError("focus_denied");
            Desktop.CheckInputSite(window,info.Focus,pid);
            foreach(int key in new[]{13,16,17,18,32,91,92})
                if(GetAsyncKeyState(key)<0)throw new BridgeError("key_held");
            if(cancel.WaitOne(0))throw new BridgeError("cancelled_before_send");
            if(ui.CompareElements(button,ui.GetFocusedElement())==0)throw new BridgeError("focus_denied");
            report.attempted=true;
            Desktop.PressSpace(window,report);
        }

        // SendInput uses foreground focus. Check both UIA and the native input site
        // immediately before the single key pair. Do not retry an uncertain send.
        void Enter(View view, string message, WaitHandle cancel, Result report, bool edge, bool scan)
        {
            var info = new GuiThreadInfo { Size = Marshal.SizeOf(typeof(GuiThreadInfo)) };
            if (view.Editor.CurrentHasKeyboardFocus == 0 || view.Editor.CurrentIsOffscreen != 0
                || view.Editor.CurrentIsEnabled == 0 || view.SavedDraft)
                throw new BridgeError("focus_denied");
            if (ui.CompareElements(view.Editor, ui.GetFocusedElement()) == 0)
                throw new BridgeError("focus_denied");
            if (!Exact(view,message,edge)) throw new BridgeError("draft_changed");
            foreach (int key in new[] { 13, 16, 17, 18, 91, 92 })
                if (GetAsyncKeyState(key) < 0) throw new BridgeError("key_held");
            if (!GetGUIThreadInfo(0, ref info) || info.Active != window || info.MenuOwner != IntPtr.Zero)
                throw new BridgeError("focus_denied");
            Desktop.CheckInputSite(window, info.Focus, pid);
            if (cancel.WaitOne(0)) throw new BridgeError("cancelled_before_send");
            if (Desktop.GetForegroundWindow() != window) throw new BridgeError("focus_denied");
            report.attempted = true;
            Desktop.PressEnter(window,scan,report);
        }

        // WinUI can expose a final paragraph marker or a rich hyperlink in Value.
        // Never match a substring, another element, or a different visible instruction.
        static bool SameText(string raw,string message)
        {
            return raw==message || raw==message+"\r" || raw==message+"\r\n";
        }

        // A RichEdit field may expose both its URL and its displayed text.
        // Accept only an exact duplicate of the displayed, unmodified HTTPS URL.
        static bool SameRichText(string raw,string message)
        {
            if(SameText(raw,message))return true;
            if(raw==null || raw.Length>4096)return false;
            var visible=System.Text.RegularExpressions.Regex.Replace(raw,
                "\u0013[ ]*HYPERLINK[ ]+\"(https://[^\"\\s\\p{Cc}]+)\"[ ]*\u0014\\1\u0015","$1");
            return SameText(visible,message);
        }

        static bool EditorMatches(View v,string message,bool edge)
        {
            if(v.Editor==null || v.Voice || v.Stop!=null)return false;
            var raw=v.Value().CurrentValue;
            if(raw==message)return true;
            if(!edge || v.Editor.CurrentAutomationId!="TaskText")return false;
            if(SameRichText(raw,message))return true;
            try{
                var text=v.Editor.GetCurrentPattern(10014) as IUIAutomationTextPattern;
                if(text==null)return false;
                string visible=text.DocumentRange.GetText(-1);
                return SameRichText(visible,message);
            }catch(COMException){return false;}
        }
        internal static bool Exact(View v,string message,bool edge)
        {
            return !v.SavedDraft && EditorMatches(v,message,edge);
        }
        internal static bool CanUndoDraft(bool attempted,bool submitted,bool working,int inserted)
        {
            return !submitted && !working && (!attempted || inserted==0);
        }

        // The only ownership proof is a successful write to this empty editor
        // during this call. Never clear pre-existing text, even when identical.
        void UndoOwnDraft(IUIAutomationElement editor, string message, Result report,bool edge,int inserted)
        {
            if(!CanUndoDraft(report.attempted,report.submitted,report.working_observed,inserted))return;
            try {
                Desktop.Verify(pid);
                for(int i=0;i<2;i++){
                    if(i==1)Thread.Sleep(100);
                    var v=Read();
                    if(v.Editor==null || ui.CompareElements(v.Editor,editor)==0 ||
                       v.Editor.CurrentHasKeyboardFocus==0 || Desktop.GetForegroundWindow()!=window ||
                       !Exact(v,message,edge))return;
                    var value=v.Value();
                    if(!(edge?SameRichText(value.CurrentValue,message):value.CurrentValue==message))return;
                    if(i==1)value.SetValue("");
                }
                for(int i=0;i<6;i++){
                    Thread.Sleep(100);
                    var current=Read();
                    if(current.State()=="ready" && current.Editor!=null &&
                       ui.CompareElements(current.Editor,editor)!=0 && current.Value().CurrentValue==""){
                        report.Trace("draft_removed");
                        return;
                    }
                }
            }catch(Exception){ /* Preserve the original failure if cleanup is unsafe. */ }
        }

        [DllImport("user32.dll")] static extern bool SetCursorPos(int x,int y);
        [DllImport("user32.dll")] static extern bool GetCursorPos(out System.Drawing.Point point);
        [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(System.Drawing.Point pt);
        [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr window,int flag);
        [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
        [DllImport("user32.dll")] static extern void mouse_event(uint flags,uint x,uint y,uint data,UIntPtr extra);

        // UIA rectangles are physical pixels. Never change desktop DPI settings.
        void FocusPreview(IUIAutomationElement item,string instruction)
        {
            var previous=SetThreadDpiAwarenessContext(new IntPtr(-4));
            if(previous==IntPtr.Zero)throw new BridgeError("preview_dpi");
            try { FocusPreviewPhysical(item,instruction); }
            finally { SetThreadDpiAwarenessContext(previous); }
        }

        bool RestoreButton(IUIAutomationElement button,IUIAutomationElement item,string instruction)
        {
            if(button.CurrentControlType!=50000 || button.CurrentProcessId!=pid ||
                button.CurrentIsPassword!=0 || button.CurrentIsEnabled==0 || button.CurrentIsOffscreen!=0)return false;
            var id=button.CurrentAutomationId??"";
            var name=button.CurrentName??"";
            var label=(id+" "+name).ToLowerInvariant();
            if(System.Text.RegularExpressions.Regex.IsMatch(id.ToLowerInvariant(),@"send|submit|delete|clear|discard|remove|cancel|close|dismiss|voice|microphone"))return false;
            if(!SameText(name,instruction) && System.Text.RegularExpressions.Regex.IsMatch(label,@"send|submit|delete|clear|discard|remove|cancel|close|dismiss|voice|microphone|发送|删除|关闭|丢弃|清除"))return false;
            if(id=="Rest" || name=="Control computer" || id=="RestoreDraft" || id=="ResumeDraft" ||
               id=="EditDraft" || id=="OpenDraft" || name=="Restore draft" || name=="Edit draft" ||
               name=="Resume draft" || name=="Continue editing" || name=="恢复草稿" || name=="继续编辑")return true;
            var bounds=button.CurrentBoundingRectangle;
            var text=item.CurrentBoundingRectangle;
            // WinUI may wrap SavedDraft text in an unnamed full-size button.
            // Small side actions can never qualify as the text's container.
            if(bounds.left>text.left+4 || bounds.right<text.right-4 ||
               bounds.top>text.top+4 || bounds.bottom<text.bottom-4)return false;
            if(SameText(name,instruction))return true;
            var node=item;
            var walker=ui.RawViewWalker;
            for(int i=0;i<6 && node!=null;i++,node=walker.GetParentElement(node)){
                if(ui.CompareElements(node,button)!=0 &&
                    (name=="" || name=="Draft" || name=="Saved draft" || name=="Continue draft" ||
                    label.Contains("draft") || label.Contains("草稿")))return true;
            }
            return false;
        }

        bool PreviewHit(IUIAutomationElement item,IUIAutomationElement hit,string instruction)
        {
            // WinUI hit tests can return a child text run or its enclosing pane.
            // Never follow a hyperlink, invoke a sibling, or click an overlay.
            var walker=ui.RawViewWalker;
            if(hit.CurrentControlType==50000)return RestoreButton(hit,item,instruction);
            var node=hit;
            for(int i=0;i<12 && node!=null;i++,node=walker.GetParentElement(node)){
                if(node.CurrentProcessId!=pid || node.CurrentIsPassword!=0)return false;
                if(ui.CompareElements(node,item)!=0)return true;
                int kind=node.CurrentControlType;
                if(kind==50000 || kind==50005 || kind==50004)return false;
            }
            node=walker.GetParentElement(item);
            for(int i=0;i<8 && node!=null;i++,node=walker.GetParentElement(node)){
                if(node.CurrentProcessId!=pid || node.CurrentIsPassword!=0)return false;
                if(ui.CompareElements(node,hit)!=0)return true;
            }
            return false;
        }

        void FocusPreviewPhysical(IUIAutomationElement item,string instruction)
        {
            Desktop.Verify(pid);
            Desktop.CheckWindow(window,pid);
            var rect=item.CurrentBoundingRectangle;
            var pt=new System.Drawing.Point(rect.left+(rect.right-rect.left)/3,rect.top+Math.Min(15,(rect.bottom-rect.top)/2));
            if(rect.right-rect.left<60 || rect.bottom-rect.top<8 || item.CurrentAutomationId!="SavedDraft")
                throw new BridgeError("preview_bounds");
            if(!Desktop.IsComposer(window) || item.CurrentProcessId!=pid || GetAsyncKeyState(1)<0)
                throw new BridgeError("preview_busy");
            System.Drawing.Point before,actual;
            if(!GetCursorPos(out before) || !SetCursorPos(pt.X,pt.Y))throw new BridgeError("preview_focus");
            try{
                Thread.Sleep(120);
                var hit=ui.ElementFromPoint(new tagPOINT{x=pt.X,y=pt.Y});
                if(hit==null || hit.CurrentProcessId!=pid)throw new BridgeError("preview_occluded");
                if(!PreviewHit(item,hit,instruction)){
                    var key=hit.CurrentAutomationId??"";
                    if(!System.Text.RegularExpressions.Regex.IsMatch(key,@"\A[A-Za-z]{1,32}\z"))key="other";
                    throw new BridgeError("preview_hit_"+hit.CurrentControlType+"_"+key);
                }
                if(hit.CurrentControlType==50000 && hit.GetCurrentPattern(10000) is IUIAutomationInvokePattern){
                    Invoke(hit);
                    return;
                }
                var now=item.CurrentBoundingRectangle;
                if(now.left>pt.X || now.right<=pt.X || now.top>pt.Y || now.bottom<=pt.Y ||
                    item.CurrentIsOffscreen!=0 || item.CurrentIsEnabled==0)throw new BridgeError("preview_moved");
                int owner;
                var target=WindowFromPoint(pt);
                if(GetAncestor(target,2)!=window || Desktop.GetWindowThreadProcessId(target,out owner)==0 ||
                    owner!=pid || !Desktop.IsComposer(window))throw new BridgeError("preview_window");
                if(GetAsyncKeyState(1)<0 || !GetCursorPos(out actual) || actual!=pt)
                    throw new BridgeError("preview_cursor");
                mouse_event(2,0,0,0,UIntPtr.Zero);
                mouse_event(4,0,0,0,UIntPtr.Zero);
            }finally{if(GetCursorPos(out actual)&&actual==pt)SetCursorPos(before.X,before.Y);}
        }

        // SavedDraft is a preview on some WinUI builds. Only restore the
        // preview into the editor, never invoke a Send or a Delete control.
        View OpenSavedEditor(View view,string instruction)
        {
            if(view.Stop!=null || view.Voice || !view.SavedDraft)return view;
            var item=view.Draft;
            if(item==null || item.CurrentIsEnabled==0)throw new BridgeError("preview_disabled");
            if(view.Editor!=null && view.Editor.CurrentIsKeyboardFocusable!=0)
                view.Editor.SetFocus();
            else if(view.Rest!=null && RestoreButton(view.Rest,item,instruction) &&
                view.Rest.GetCurrentPattern(10000) is IUIAutomationInvokePattern)Invoke(view.Rest);
            else if(item.CurrentControlType==50000 && item.CurrentAutomationId=="SavedDraft"
                && RestoreButton(item,item,instruction) && item.GetCurrentPattern(10000) is IUIAutomationInvokePattern)Invoke(item);
            else FocusPreview(item,instruction);
            for(int i=0;i<16;i++){
                Thread.Sleep(100);
                view=Read();
                if(view.Stop!=null || view.Voice)throw new BridgeError("session_changed");
                if(view.Editor!=null && (!view.SavedDraft || !String.IsNullOrEmpty(view.Value().CurrentValue)))return view;
                if(i==7 && view.SavedDraft && view.Draft!=null)FocusPreview(view.Draft,instruction);
            }
            return view;
        }

        // Explicit recovery is distinct from cleanup. Do not send anything.
        internal void RecoverKnownDraft(string instruction)
        {
            var v=OpenSavedEditor(Read(),instruction);
            if(v.Editor==null || v.Stop!=null || v.Voice)throw new BridgeError("draft_unavailable");
            var editor=v.Editor;
            if(editor.CurrentIsKeyboardFocusable!=0)editor.SetFocus();
            for(int i=0;i<2;i++){
                Thread.Sleep(160);
                v=Read();
                if(v.Editor==null || ui.CompareElements(v.Editor,editor)==0 || v.Stop!=null || v.Voice)
                    throw new BridgeError("draft_changed");
                var value=v.Value();
                string raw=value.CurrentValue;
                if(!SameRichText(raw,instruction))throw new BridgeError("draft_mismatch");
                if(i==1){
                    Desktop.Verify(pid);
                    if(value.CurrentValue!=raw || v.Editor.CurrentHasKeyboardFocus==0 || Desktop.GetForegroundWindow()!=window)throw new BridgeError("draft_changed");
                    value.SetValue("");
                }
            }
            for(int i=0;i<12;i++){
                Thread.Sleep(120);
                string state=Read().State();
                if(state=="ready" || state=="collapsed")return;
            }
            throw new BridgeError("draft_not_empty");
        }

        internal void ProbeCleanup(WaitHandle cancel,Result report)
        {
            string marker="DiveCue local check "+Guid.NewGuid().ToString("N");
            try { Submit(marker,cancel,report,true,true); }
            catch(BridgeError e){
                if(e.Message!="probe_cancelled")throw;
                for(int i=0;i<8;i++){
                    Thread.Sleep(120);
                    var current=Read();
                    if(current.State()=="ready" && current.Value().CurrentValue=="")return;
                }
                throw new BridgeError("probe_cleanup_failed");
            }
            throw new BridgeError("probe_failed");
        }

        internal void Submit(string message, WaitHandle cancel, Result report, bool edge=false, bool probe=false, bool manual=false)
        {
            if (cancel.WaitOne(0)) throw new BridgeError("cancelled");
            var view = Read();
            string state = view.State();
            if (state == "collapsed")
            {
                Invoke(view.Rest);
                var clock = Stopwatch.StartNew();
                do
                {
                    if (cancel.WaitOne(80)) throw new BridgeError("cancelled");
                    view = Read();
                    state = view.State();
                } while ((state == "collapsed" || state == "controls_unavailable") && clock.ElapsedMilliseconds < 2500);
            }
            if (state != "ready") throw new BridgeError(state);
            if (cancel.WaitOne(0)) throw new BridgeError("cancelled");
            var editor = view.Editor;
            // Request focus on the verified WinUI editor before foreground activation.
            // Re-read it before writing, as WinUI can rebuild the editor on focus.
            if (editor.CurrentIsKeyboardFocusable != 0) editor.SetFocus();
            if (SupportsEnter(editor) && Desktop.GetForegroundWindow() != window) Desktop.Activate(window, pid);
            if (editor.CurrentIsKeyboardFocusable != 0) editor.SetFocus();
            if(cancel.WaitOne(350))throw new BridgeError("cancelled");
            view=Read();
            if(view.State()!="ready" || view.Editor==null)throw new BridgeError(view.State());
            editor=view.Editor;
            if(SupportsEnter(editor) && Desktop.GetForegroundWindow()!=window)
                throw new BridgeError("focus_denied");
            var value = view.Value();
            if (!String.IsNullOrEmpty(value.CurrentValue)) throw new BridgeError("draft_present");
            value.SetValue(message);
            try {
                if(probe){
                    Thread.Sleep(450);
                    if(!Exact(Read(),message,true))throw new BridgeError("probe_write_mismatch");
                    throw new BridgeError("probe_cancelled");
                }
                report.Trace("written");
                if(manual){
                    if(cancel.WaitOne(200))throw new BridgeError("cancelled_before_send");
                    if(!Exact(Read(),message,edge))throw new BridgeError("manual_changed");
                    return;
                }
                SendWritten(editor,message,cancel,report,edge);
            }
            catch(Exception error) {
                var input=error as Desktop.InputFailure;
                UndoOwnDraft(editor,message,report,edge,input==null?-1:(int)input.Inserted);
                throw;
            }
        }

        void SendWritten(IUIAutomationElement editor,string message,WaitHandle cancel,Result report,bool edge)
        {
            View view;
            var timer = Stopwatch.StartNew();
            string unavailable="send_not_available";
            int stable=0;
            do
            {
                if (cancel.WaitOne(80)) throw new BridgeError("cancelled_before_send");
                view = Read();
                if (view.Voice || view.Stop != null) throw new BridgeError("session_changed");
                // Resizing a multiline WinUI composer can briefly rebuild its UIA subtree.
                // Do not type again. Only accept the unique real editor with the exact message.
                if(edge && (view.Editor==null || ui.CompareElements(view.Editor,editor)==0 || !Exact(view,message,true))){
                    stable=0;
                    if(timer.ElapsedMilliseconds>=3000)throw new BridgeError("draft_changed");
                    if(view.Editor!=null && !view.SavedDraft && view.Editor.CurrentAutomationId=="TaskText" &&
                        Exact(view,message,true))editor=view.Editor;
                    continue;
                }
                if (view.Editor == null || ui.CompareElements(view.Editor, editor) == 0
                    || !Exact(view,message,edge)) throw new BridgeError("draft_changed");
                if(++stable<2)continue;
                var button=view.Send;
                bool enabled=button!=null && button.CurrentIsEnabled!=0;
                var invoke=enabled ? button.GetCurrentPattern(10000) as IUIAutomationInvokePattern : null;
                // Some providers expose the default button action only through MSAA.
                var legacy=enabled && invoke==null ? button.GetCurrentPattern(10018) as IUIAutomationLegacyIAccessiblePattern : null;
                bool actionable=invoke!=null || (legacy!=null && !String.IsNullOrWhiteSpace(legacy.CurrentDefaultAction));
                var method=SelectSend(button!=null,enabled,actionable,!actionable && SupportsEnter(editor),
                    enabled && !actionable && button.CurrentIsKeyboardFocusable!=0,timer.ElapsedMilliseconds);
                if(method!="invoke" && method!="enter" && method!="space"){
                    if(method!="wait")unavailable=method;
                    continue;
                }
                Desktop.Verify(pid);
                if (cancel.WaitOne(0)) throw new BridgeError("cancelled_before_send");
                if(method=="space"){
                    PressSendButton(view,message,cancel,report,edge);
                }else if(method=="enter"){
                    // Wait for transient modifiers/focus to settle only before the first attempt.
                    try{Enter(view,message,cancel,report,edge,false);}
                    catch(Desktop.InputFailure failure){
                        if(!Desktop.CanRetryEnter(failure.Inserted,failure.Error) || view.Send!=null)throw;
                        // No key reached the queue. Revalidate before exactly one scan-code pair.
                        if(cancel.WaitOne(400))throw new BridgeError("cancelled_before_send");
                        var latest=Read();
                        if(latest.Editor==null || ui.CompareElements(latest.Editor,editor)==0 ||
                           !Exact(latest,message,edge) || !SupportsEnter(latest.Editor) || latest.Send!=null)throw;
                        Desktop.Verify(pid);
                        Enter(latest,message,cancel,report,edge,true);
                    }
                    catch(BridgeError e){
                        if(report.attempted || (e.Message!="key_held" && e.Message!="focus_denied"))throw;
                        unavailable=e.Message;
                        continue;
                    }
                }else{
                    Desktop.CheckWindow(window,pid);
                    if (button.CurrentProcessId!=pid || button.CurrentIsEnabled==0 || button.CurrentIsOffscreen!=0
                        || !IsSend(button.CurrentAutomationId,button.CurrentName))throw new BridgeError("button_unavailable");
                    if (!Exact(view,message,edge)) throw new BridgeError("draft_changed");
                    if (cancel.WaitOne(0)) throw new BridgeError("cancelled_before_send");
                    report.attempted=true;
                    report.Trace(invoke!=null?"invoke":"legacy");
                    if(invoke!=null)invoke.Invoke();
                    else legacy.DoDefaultAction();
                }
                report.submitted=true;
                return;
            } while (timer.ElapsedMilliseconds < 5000);
            throw new BridgeError(unavailable);
        }

        internal bool Stop()
        {
            Desktop.Verify(pid);
            var v = Read();
            if (v.Stop == null || v.Voice) return false;
            Invoke(v.Stop);
            return true;
        }
    }
}
