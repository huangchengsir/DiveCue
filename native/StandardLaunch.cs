using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;

// Only the launcher uses this path. Keep the console, Node and tray at normal
// user rights even when the parent (including Explorer) is elevated.
internal static class StandardLaunch {
    const int TokenIntegrityLevel=25, Medium=0x2000;
    const string ConsoleRetry="--standard-console", StartRetry="--standard-start";

    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
    struct StartupInfo {
        public int cb;
        public IntPtr reserved,desktop,title;
        public int x,y,width,height,columns,rows,fill,flags;
        public short show,reservedSize;
        public IntPtr data,input,output,error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct ProcessInfo {
        public IntPtr process,thread;
        public int pid,tid;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Label { public IntPtr sid; public int attributes; }

    [DllImport("advapi32.dll",SetLastError=true)]
    static extern bool SaferCreateLevel(int scope,int level,int flags,out IntPtr handle,IntPtr reserved);
    [DllImport("advapi32.dll",SetLastError=true)]
    static extern bool SaferComputeTokenFromLevel(IntPtr level,IntPtr source,out IntPtr token,int flags,IntPtr reserved);
    [DllImport("advapi32.dll")]
    static extern bool SaferCloseLevel(IntPtr level);
    [DllImport("advapi32.dll",SetLastError=true)]
    static extern bool GetTokenInformation(IntPtr token,int kind,IntPtr info,int length,out int required);
    [DllImport("advapi32.dll",SetLastError=true)]
    static extern bool SetTokenInformation(IntPtr token,int kind,ref Label info,int length);
    [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool CreateProcessAsUserW(IntPtr token,string application,StringBuilder command,
        IntPtr processAttributes,IntPtr threadAttributes,bool inherit,int flags,IntPtr environment,
        string directory,ref StartupInfo startup,out ProcessInfo child);
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);

    static int Integrity(IntPtr token){
        IntPtr data=Marshal.AllocHGlobal(128);
        try{
            int size;
            if(!GetTokenInformation(token,TokenIntegrityLevel,data,128,out size))throw new Win32Exception();
            // A mandatory integrity SID is S-1-16-RID.
            return Marshal.ReadInt32(Marshal.ReadIntPtr(data),8);
        }finally{Marshal.FreeHGlobal(data);}
    }
    static void LimitIntegrity(IntPtr token){
        if(Integrity(token)<=Medium)return;
        var sid=new SecurityIdentifier("S-1-16-8192");
        var bytes=new byte[sid.BinaryLength];
        sid.GetBinaryForm(bytes,0);
        var pin=GCHandle.Alloc(bytes,GCHandleType.Pinned);
        try{
            var label=new Label{sid=pin.AddrOfPinnedObject(),attributes=0x20}; // SE_GROUP_INTEGRITY
            if(!SetTokenInformation(token,TokenIntegrityLevel,ref label,Marshal.SizeOf(typeof(Label))+bytes.Length))
                throw new Win32Exception();
        }finally{pin.Free();}
    }
    static bool RequiresReduction(WindowsIdentity identity){
        return new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator)
            || Integrity(identity.Token)>Medium;
    }
    internal static bool NeedsReduction(){
        using(var identity=WindowsIdentity.GetCurrent())return RequiresReduction(identity);
    }

    // No path or command is accepted from the caller. Recheck the child at
    // entry as well, so a forced compatibility setting cannot cause a loop.
    internal static void Restart(bool start,bool net10=false){
        IntPtr level,token;
        if(!SaferCreateLevel(1,0x20000,1,out level,IntPtr.Zero))throw new Win32Exception(); // SAFER_LEVELID_NORMALUSER
        try{
            if(!SaferComputeTokenFromLevel(level,IntPtr.Zero,out token,0,IntPtr.Zero))throw new Win32Exception();
        }finally{SaferCloseLevel(level);}
        try{
            LimitIntegrity(token);
            using(var restricted=new WindowsIdentity(token))
            using(var original=WindowsIdentity.GetCurrent()){
                if(!original.User.Equals(restricted.User)||RequiresReduction(restricted))
                    throw new InvalidOperationException("无法确认当前用户的普通权限。");
            }
            string app=System.Reflection.Assembly.GetExecutingAssembly().Location;
            var command=new StringBuilder("\""+app+"\" "+(net10?"--standard-net10":start?StartRetry:ConsoleRetry));
            var startup=new StartupInfo{cb=Marshal.SizeOf(typeof(StartupInfo))};
            ProcessInfo child;
            if(!CreateProcessAsUserW(token,app,command,IntPtr.Zero,IntPtr.Zero,false,0,IntPtr.Zero,
                AppDomain.CurrentDomain.BaseDirectory,ref startup,out child))throw new Win32Exception();
            CloseHandle(child.thread);
            CloseHandle(child.process);
        }finally{CloseHandle(token);}
    }
    internal static bool Route(string[] args,out bool start){
        bool net10=args.Length==1 && (args[0]=="--start-net10" || args[0]=="--standard-net10");
        start=net10 || args.Length==1&&(args[0]=="--start"||args[0]==StartRetry);
        bool retry=args.Length==1&&(args[0]=="--standard-net10"||args[0]==ConsoleRetry||args[0]==StartRetry);
        if(args.Length!=0&&!start&&!retry)return false;
        try{
            if(!NeedsReduction())return true;
            if(retry)throw new InvalidOperationException("重新启动后仍具有管理员权限。");
            Restart(start,net10);
            return false;
        }catch(Exception error){
            var native=error as Win32Exception;
            string code=native==null?"":"（Windows "+native.NativeErrorCode+"）";
            throw new InvalidOperationException("无法以普通权限启动 DiveCue"+code+"。\n请取消启动程序属性「兼容性」中的「以管理员身份运行此程序」，然后从普通文件资源管理器双击 DiveCue.exe。\n若桌面始终使用管理员权限，请使用标准用户会话。",error);
        }
    }
}
