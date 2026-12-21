using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace SkydiveBridge
{
    // The nonce appears only in the submitted instruction, never in the target window.
    internal sealed class Fixture : IDisposable
    {
        [DllImport("user32.dll")]
        static extern bool ShowWindow(IntPtr handle, int command);

        internal readonly string Code = Guid.NewGuid().ToString("N").Substring(0, 6).ToUpperInvariant();
        internal volatile bool Verified;
        internal IntPtr Window;
        readonly ManualResetEvent opened = new ManualResetEvent(false);
        readonly Thread thread;
        Form form;

        internal Fixture()
        {
            thread = new Thread(Show) { IsBackground = true };
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            if (!opened.WaitOne(5000)) throw new BridgeError("fixture_not_ready");
        }

        void Show()
        {
            using (form = new Form {
                Text = "Bridge Check", StartPosition = FormStartPosition.CenterScreen,
                ClientSize = new Size(480, 238), FormBorderStyle = FormBorderStyle.FixedDialog,
                BackColor = Color.White, MaximizeBox = false, TopMost = true, Font = new Font("Segoe UI", 12)
            })
            {
                var title = new Label { Text = "Enter the test code", Left = 32, Top = 24, Width = 410, Height = 36 };
                var code = new TextBox { AccessibleName = "Test code", Left = 32, Top = 74, Width = 410,
                    MaxLength = 6, Font = new Font("Consolas", 18) };
                var verify = new Button { Text = "Verify", Left = 306, Top = 148, Width = 136, Height = 52 };
                verify.Click += delegate {
                    if (code.Text != Code) { title.Text = "Code does not match"; return; }
                    title.Text = "Verified";
                    verify.Enabled = false;
                    Verified = true;
                };
                form.Controls.AddRange(new Control[] { title, code, verify });
                form.Shown += delegate {
                    Window = form.Handle;
                    // Some stdio hosts start children with SW_HIDE. Only show our own test form.
                    ShowWindow(Window, 5);
                    form.Activate();
                    code.Focus();
                    opened.Set();
                };
                Application.Run(form);
            }
        }

        public void Dispose()
        {
            try { form.BeginInvoke(new Action(form.Close)); }
            catch (InvalidOperationException) { } // Already closed by the user.
            thread.Join(1500);
            opened.Dispose();
        }
    }
}
