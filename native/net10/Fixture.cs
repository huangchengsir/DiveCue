// The portable worker does not ship the Windows Forms demo.
namespace SkydiveBridge {
internal sealed class Fixture : System.IDisposable {
    public Fixture(){ throw new BridgeError("invalid_request"); }
    public System.IntPtr Window => throw new System.NotSupportedException();
    public string Code => throw new System.NotSupportedException();
    public bool Verified => false;
    public void Dispose(){}
}
}
