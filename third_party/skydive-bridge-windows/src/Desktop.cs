using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using UIA;

namespace SkydiveBridge
{
    internal sealed class BridgeError : Exception
    {
        public BridgeError(string reason) : base(reason) { }
    }

    internal static class Desktop
    {
        const string Family = "OpenAI.Codex_2p2nqsd0c76g0";
        const int QueryLimitedInformation = 0x1000;
        const int TokenQuery = 8, TokenIntegrityLevel = 25;

        [DllImport("kernel32.dll")]
        static extern IntPtr OpenProcess(int access, bool inherit, int pid);
        [DllImport("kernel32.dll")]
        static extern bool CloseHandle(IntPtr handle);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        static extern int GetPackageFamilyName(IntPtr process, ref int size, StringBuilder name);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder path, ref int size);
        [DllImport("advapi32.dll")]
        static extern bool OpenProcessToken(IntPtr process, int access, out IntPtr token);
        [DllImport("advapi32.dll")]
        static extern bool GetTokenInformation(IntPtr token, int kind, IntPtr buffer, int length, out int size);
        [DllImport("user32.dll")]
        internal static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        static extern bool SetForegroundWindow(IntPtr window);
        [DllImport("user32.dll")]
        internal static extern int GetWindowThreadProcessId(IntPtr window, out int pid);
        [DllImport("user32.dll")]
        static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32.dll")]
        static extern bool IsIconic(IntPtr window);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern int GetClassName(IntPtr window, StringBuilder value, int size);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern int GetWindowText(IntPtr window, StringBuilder value, int size);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string className, string title);
        [DllImport("user32.dll")]
        static extern IntPtr GetAncestor(IntPtr window, int flags);

        // x64 INPUT with the KEYBDINPUT fields used for a single key pair.
        [StructLayout(LayoutKind.Explicit, Size = 40)]
        struct Input
        {
            [FieldOffset(0)] internal uint Type;
            [FieldOffset(8)] internal ushort Key;
            [FieldOffset(10)] internal ushort Scan;
            [FieldOffset(12)] internal uint Flags;
        }

        [DllImport("user32.dll", SetLastError=true)]
        static extern uint SendInput(uint count, [In] Input[] inputs, int size);
        [DllImport("kernel32.dll", ExactSpelling=true)]
        static extern void SetLastError(uint code);

        internal sealed class InputFailure : Exception {
            internal readonly uint Inserted;
            internal readonly int Error;
            internal InputFailure(string key,uint inserted,int error,bool scan)
                :base(key+"_failed_"+inserted+"_"+unchecked((uint)error)+(scan?"_scan":"_vk")){
                Inserted=inserted;
                Error=error;
            }
        }
        internal static bool CanRetryEnter(uint inserted,int error){
            // Never repeat a possible key-down, or retry access denial.
            return inserted==0 && (error==0 || error==87 || error==170 || error==1237);
        }
        internal static void PressEnter(IntPtr window,bool scan,Result report){ Press(window,13,28,"enter",scan,report); }
        internal static void PressSpace(IntPtr window,Result report){ Press(window,32,57,"button_key",false,report); }
        static Input[] KeyPair(ushort key,ushort scan,bool physical){
            const uint Keyboard=1, KeyUp=2, ScanCode=8;
            uint flags=physical?ScanCode:0;
            if(physical)key=0;
            return new[] {
                new Input { Type = Keyboard, Key = key, Scan = scan, Flags=flags },
                new Input { Type = Keyboard, Key = key, Scan = scan, Flags=flags|KeyUp }
            };
        }
        static void Press(IntPtr window,ushort key,ushort scan,string reason,bool physical,Result report)
        {
            var pair=KeyPair(key,scan,physical);
            int size=Marshal.SizeOf(typeof(Input));
            if (GetForegroundWindow() != window) throw new BridgeError("focus_denied");
            // .NET Framework preserves stale last-error values across P/Invokes.
            SetLastError(0);
            uint inserted=SendInput(2,pair,size);
            int error=Marshal.GetLastWin32Error();
            // Sample the caller here, after preserving the exact SendInput result.
            DescribeSelf(report,"sender");
            report.Trace(reason+(physical?"_scan":"_vk")+" "+inserted+" "+(inserted==2?0:unchecked((uint)error)));
            if(inserted!=2)throw new InputFailure(reason,inserted,error,physical);
        }

        static bool HasClass(IntPtr window, string expected)
        {
            var name = new StringBuilder(128);
            return GetClassName(window, name, name.Capacity) > 0 && name.ToString() == expected;
        }

        internal static bool IsComposer(IntPtr window)
        {
            var value = new StringBuilder(128);
            return HasClass(window, "WinUIDesktopWin32WindowClass")
                && GetWindowText(window, value, value.Capacity) > 0 && value.ToString() == "Skydive";
        }

        // WinUI's focused input site is nonvisual. Require the exact hierarchy
        // inside the visible composer, including the owner and UI thread.
        internal static void CheckInputSite(IntPtr window, IntPtr focus, int pid)
        {
            CheckWindow(window, pid);
            if (!IsComposer(window) || GetForegroundWindow() != window) throw new BridgeError("focus_denied");
            const int Parent = 1;
            IntPtr host = GetAncestor(focus, Parent);
            int owner;
            int thread = GetWindowThreadProcessId(window, out owner);
            if (thread == 0 || owner != pid || GetAncestor(host, Parent) != window
                || !HasClass(host, "Microsoft.UI.Content.DesktopChildSiteBridge")
                || !HasClass(focus, "InputSiteWindowClass")
                || GetWindowThreadProcessId(host, out owner) != thread || owner != pid
                || GetWindowThreadProcessId(focus, out owner) != thread || owner != pid)
                throw new BridgeError("unexpected_input_site");
            CheckWindow(host, pid);
        }

        static int Integrity(IntPtr handle)
        {
            IntPtr token;
            if (!OpenProcessToken(handle, TokenQuery, out token)) throw new BridgeError("access_check_failed");
            IntPtr data = Marshal.AllocHGlobal(128);
            try
            {
                int size;
                if (!GetTokenInformation(token, TokenIntegrityLevel, data, 128, out size))
                    throw new BridgeError("access_check_failed");
                // TOKEN_MANDATORY_LABEL holds a mandatory integrity SID (S-1-16-RID).
                IntPtr sid = Marshal.ReadIntPtr(data);
                return Marshal.ReadInt32(sid, 8);
            }
            finally { Marshal.FreeHGlobal(data); CloseHandle(token); }
        }

        static int TokenFlag(IntPtr token,int kind,IntPtr data)
        {
            int size;
            return GetTokenInformation(token,kind,data,4,out size) ? (Marshal.ReadInt32(data)==0?0:1) : -1;
        }

        internal static void DescribeSelf(Result report,string role)
        {
            using(var self=Process.GetCurrentProcess()) Describe(report,self.Id,role);
        }

        // Query only. Keep unknown values distinct from a non-elevated token.
        internal static void Describe(Result report,int pid,string role)
        {
            int rid=-1,elevated=-1,uiAccess=-1;
            IntPtr handle=OpenProcess(QueryLimitedInformation,false,pid);
            if(handle!=IntPtr.Zero){
                try {
                    try { rid=Integrity(handle); } catch(BridgeError) {}
                    IntPtr token;
                    if(OpenProcessToken(handle,TokenQuery,out token)){
                        IntPtr data=Marshal.AllocHGlobal(4);
                        try {
                            elevated=TokenFlag(token,20,data); // TokenElevation
                            uiAccess=TokenFlag(token,26,data); // TokenUIAccess
                        } finally { Marshal.FreeHGlobal(data); CloseHandle(token); }
                    }
                } finally { CloseHandle(handle); }
            }
            report.Trace(role+" "+pid+" "+rid+" "+elevated+" "+uiAccess);
        }

        // Only the classic Windows editor, never an arbitrary foreground control.
        internal static IntPtr NotepadEdit(IntPtr window,int pid)
        {
            CheckWindow(window,pid);
            IntPtr handle=OpenProcess(QueryLimitedInformation,false,pid);
            if(handle==IntPtr.Zero)throw new BridgeError("process_inaccessible");
            try {
                int length=1024;
                var path=new StringBuilder(length);
                if(!QueryFullProcessImageName(handle,0,path,ref length) ||
                   !String.Equals(path.ToString(),System.IO.Path.Combine(Environment.SystemDirectory,"notepad.exe"),StringComparison.OrdinalIgnoreCase) ||
                   !HasClass(window,"Notepad"))throw new BridgeError("notepad_unsupported");
                int rid=Integrity(handle);
                if(rid<8192 || rid>=12288)throw new BridgeError("notepad_elevated");
            } finally { CloseHandle(handle); }
            IntPtr edit=FindWindowEx(window,IntPtr.Zero,"Edit",null);
            if(edit==IntPtr.Zero)throw new BridgeError("notepad_unsupported");
            CheckWindow(edit,pid);
            return edit;
        }

        internal static void Verify(int pid)
        {
            IntPtr handle = OpenProcess(QueryLimitedInformation, false, pid);
            if (handle == IntPtr.Zero) throw new BridgeError("process_inaccessible");
            try
            {
                int length = 256;
                var family = new StringBuilder(length);
                if (GetPackageFamilyName(handle, ref length, family) != 0 || family.ToString() != Family)
                    throw new BridgeError("wrong_package");
                length = 1024;
                var path = new StringBuilder(length);
                if (!QueryFullProcessImageName(handle, 0, path, ref length)
                    || !path.ToString().EndsWith(@"\app\resources\skydive\Skydive.exe", StringComparison.OrdinalIgnoreCase))
                    throw new BridgeError("wrong_executable");
                using (var self = Process.GetCurrentProcess())
                    if (Integrity(handle) > Integrity(self.Handle)) throw new BridgeError("integrity_mismatch");
            }
            finally { CloseHandle(handle); }
        }

        internal static IntPtr Window(string process, out int pid)
        {
            var found = IntPtr.Zero;
            pid = 0;
            int session;
            using (var self = Process.GetCurrentProcess()) session = self.SessionId;
            if (process.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
                process = process.Substring(0, process.Length - 4);
            foreach (var p in Process.GetProcessesByName(process))
            using (p)
            {
                if (p.SessionId != session || p.MainWindowHandle == IntPtr.Zero) continue;
                if (found != IntPtr.Zero) throw new BridgeError("multiple_instances");
                found = p.MainWindowHandle;
                pid = p.Id;
            }
            if (found == IntPtr.Zero) throw new BridgeError(process == "Skydive" ? "skydive_not_open" : "app_not_open");
            if (process != "Skydive") return found;
            // Skydive task can become MainWindowHandle while the composer is still visible.
            found = IntPtr.Zero;
            IntPtr current = IntPtr.Zero;
            while ((current = FindWindowEx(IntPtr.Zero, current, "WinUIDesktopWin32WindowClass", "Skydive")) != IntPtr.Zero)
            {
                int owner;
                if (GetWindowThreadProcessId(current, out owner) == 0 || owner != pid || !IsWindowVisible(current)) continue;
                if (found != IntPtr.Zero) throw new BridgeError("multiple_composers");
                found = current;
            }
            if (found == IntPtr.Zero) throw new BridgeError("composer_not_open");
            return found;
        }

        internal static void CheckWindow(IntPtr window, int pid)
        {
            int owner;
            if (GetWindowThreadProcessId(window, out owner) == 0 || owner != pid ||
                !IsWindowVisible(window) || IsIconic(window)) throw new BridgeError("window_unavailable");
        }

        internal static void Activate(IntPtr window, int pid)
        {
            CheckWindow(window, pid);
            if (GetForegroundWindow() == window) return;
            SetForegroundWindow(window);
            if (!System.Threading.SpinWait.SpinUntil(() => GetForegroundWindow() == window, 800))
                throw new BridgeError("focus_denied");
        }

        internal static bool HasText(IUIAutomation ui, IntPtr window, int pid, string text)
        {
            CheckWindow(window, pid);
            var root = ui.ElementFromHandle(window);
            var name = ui.CreatePropertyCondition(30005, text);   // UIA_NamePropertyId
            var value = ui.CreatePropertyCondition(30045, text);  // UIA_ValueValuePropertyId
            var matches = root.FindAll(TreeScope.TreeScope_Descendants, ui.CreateOrCondition(name, value));
            for (int i = 0; i < matches.Length; i++)
            {
                var item = matches.GetElement(i);
                if (item.CurrentIsPassword == 0 && item.CurrentIsOffscreen == 0) return true;
            }
            return false;
        }
    }
}
