using System;
using System.Diagnostics;
using System.Text.RegularExpressions;
using System.Threading;
using UIA;

namespace SkydiveBridge
{
    internal sealed class Result
    {
        public string state { get; set; }
        public bool ready { get; set; }
        public bool attempted { get; set; }
        public bool submitted { get; set; }
        public bool working_observed { get; set; }
        public bool verified { get; set; }
        public bool stop_sent { get; set; }
        public long elapsed_ms { get; set; }
        // Keep only fixed event codes and counters. Never log composer content.
        readonly Stopwatch deliveryClock=Stopwatch.StartNew();
        internal readonly System.Collections.Generic.List<string> Delivery=new System.Collections.Generic.List<string>();
        internal void Trace(string phase){
            Delivery.Add(deliveryClock.ElapsedMilliseconds+" "+phase);
        }
    }

    internal sealed class Job
    {
        internal string App, Task, Expected;
        internal int Timeout;
        internal Action<string> Progress { get; set; }
        internal bool Demo;
        internal bool Probe;
        internal bool Recover;
        internal bool Automatic { get { return !Demo && App=="auto"; } }
        internal string Instruction { get { return Automatic ? Task : "Work only in the open " + App + " window. " + Task; } }

        internal bool Valid()
        {
            return Timeout >= 5 && Timeout <= 120 && (Demo ||
                (!String.IsNullOrWhiteSpace(Task) && Task.Length <= 900 && !Regex.IsMatch(Task, @"\p{Cc}")
                && Expected != null && Expected.Length <= 160 && !Regex.IsMatch(Expected, @"\p{Cc}")
                && (Expected.Length == 0 || Expected.Trim().Length > 0)
                && App != null && Regex.IsMatch(App, @"\A[A-Za-z0-9][A-Za-z0-9_.-]{0,63}\z")
                && !Regex.IsMatch(App, @"(?i)^(Skydive|SkydiveBridge|ChatGPT|codex|cmd|powershell|pwsh|WindowsTerminal|conhost|consent|CredentialUIBroker)(\.exe)?$")));
        }
    }

    internal static class Bridge
    {
        internal static Result Execute(Job job, WaitHandle cancel)
        {
            var report = new Result();
            var clock = Stopwatch.StartNew();
            try
            {
                if (job != null && !job.Valid()) throw new BridgeError("invalid_request");
                using (var gate = new Mutex(false, @"Local\SkydiveBridgeWindows.SingleTask"))
                {
                    try { if (!gate.WaitOne(0)) throw new BridgeError("bridge_busy"); }
                    catch (AbandonedMutexException) { } // The new owner still checks the live UI.
                    try
                    {
                        IUIAutomation ui = new CUIAutomation();
                        var composer = new Composer(ui);
                        report.state = composer.Read().State();
                        bool available = report.state == "ready" || report.state == "collapsed";
                        if (job == null) report.ready = available;
                        else if(job.Recover){
                            if(report.state!="draft_present")throw new BridgeError("draft_unavailable");
                            composer.RecoverKnownDraft(job.Instruction);
                            report.state="draft_recovered";
                            report.verified=true;
                        }
                        else if(job.Probe && available){
                            composer.ProbeCleanup(cancel,report);
                            report.state="draft_cleaned";
                            report.verified=true;
                        }
                        else if (available) Run(ui, composer, job, cancel, report);
                    }
                    finally { gate.ReleaseMutex(); }
                }
            }
            catch (Desktop.InputFailure ex) { report.state=ex.Message; }
            catch (BridgeError ex) { report.state = ex.Message; }
            catch (Exception ex) { report.state = "ui_error_" + ex.HResult.ToString("X8"); }
            report.elapsed_ms = clock.ElapsedMilliseconds;
            return report;
        }

        static void Run(IUIAutomation ui, Composer composer, Job job, WaitHandle cancel, Result report)
        {
            using (var fixture = job.Demo ? new Fixture() : null)
            {
                int pid;
                IntPtr target;
                string prompt;
                if (job.Demo)
                {
                    using (var self = Process.GetCurrentProcess()) pid = self.Id;
                    target = fixture.Window;
                    prompt = "In the Bridge Check window only, type " + fixture.Code +
                        " into the Test code box, then click Verify once and stop. Do not use any other app.";
                }
                else if(job.Automatic)
                {
                    // Cross-application work has no fixed window to activate or inspect.
                    // Only observe the Skydive task lifecycle, never scan the desktop.
                    pid=0;
                    target=IntPtr.Zero;
                    prompt=job.Instruction;
                }
                else
                {
                    target = Desktop.Window(job.App, out pid);
                    prompt = job.Instruction;
                }
                // Edge may be in the background. Let Skydive select the requested tab.
                if (job.Demo || job.App=="msedge") Desktop.CheckWindow(target, pid);
                else if(!job.Automatic){
                    try { Desktop.Activate(target, pid); }
                    catch(BridgeError e){
                        if(e.Message!="focus_denied" || job.App!="RelayCheck")throw;
                        throw new BridgeError("panel_focus_denied");
                    }
                }
                Func<bool> matches = () => job.Demo ? fixture.Verified :
                    !job.Automatic && job.Expected.Length != 0 && Desktop.HasText(ui, target, pid, job.Expected);
                if (matches()) throw new BridgeError("expected_already_present");
                composer.Submit(prompt, cancel, report, job.Automatic || job.App=="msedge");
                report.Trace("sent");
                if(job.Progress!=null)job.Progress("sent");
                var timer = Stopwatch.StartNew();
                int idle = 0;
                while (timer.Elapsed.TotalSeconds < job.Timeout && !cancel.WaitOne(180))
                {
                    if(!job.Automatic)Desktop.CheckWindow(target, pid);
                    if (fixture != null && fixture.Verified)
                    {
                        report.verified = true;
                        report.state = "verified";
                        return;
                    }
                    var view = composer.Read();
                    if (view.Voice) throw new BridgeError("voice_active");
                    if (view.Stop != null) {
                        if(!report.working_observed){
                            report.Trace("working");
                            if(job.Progress!=null)job.Progress("working");
                        }
                        report.working_observed = true; idle = 0; continue;
                    }
                    if (!report.working_observed) continue;
                    var state = view.State();
                    if (state != "ready" && state != "collapsed") { idle = 0; continue; }
                    if (++idle < 3) continue;
                    report.verified = matches();
                    report.state = report.verified ? "verified" : "finished_unverified";
                    return;
                }
                report.state = cancel.WaitOne(0) ? "cancelled" : "timeout";
                if (report.state == "timeout" && !report.working_observed)
                {
                    var last = composer.Read();
                    if (last.Editor != null && last.Stop == null && !last.Voice && last.Value().CurrentValue == prompt)
                        report.state = "draft_retained";
                }
                if (report.working_observed && idle == 0) report.stop_sent = composer.Stop();
            }
        }
    }
}
