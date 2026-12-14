// Deterministic tests for the real attachment loop and session lifetime.
// No Windows API is called; input itself is never retried by this machinery.
using System;
using System.Collections.Generic;
using System.ComponentModel;

namespace PrismRepl.Tests {
    public static class ConsoleInputAttachmentTests {
        private sealed class Fixture {
            internal bool Alive = true;
            internal long Now;
            internal int Attempts;
            internal int Operations;
            internal int Detaches;
            internal int ControlIgnores;
            internal int Releases;
            internal Func<ConsoleInput.AttachmentResult> Attach;
            internal Action Inspecting;
            internal Action Paused;
            internal Action IgnoringControl;
            internal Exception OperationError;
            internal readonly List<int> Pauses = new List<int>();
            internal readonly List<string> Trace = new List<string>();

            internal ConsoleInput.AttachmentSession Open() {
                return new ConsoleInput.AttachmentSession(4242, () => {
                    ++Attempts;
                    Trace.Add("attach");
                    return Attach == null ? Failure(1) : Attach();
                }, () => {
                    if (Inspecting != null) Inspecting();
                    Trace.Add(Alive ? "alive" : "exited");
                    return Alive;
                }, () => Now, milliseconds => {
                    Pauses.Add(milliseconds);
                    Trace.Add("pause");
                    Now += milliseconds;
                    if (Paused != null) Paused();
                }, () => {
                    ++Detaches;
                    Trace.Add("detach");
                }, () => {
                    ++ControlIgnores;
                    Trace.Add("ignore-control-c");
                    if (IgnoringControl != null) IgnoringControl();
                }, () => {
                    ++Releases;
                    Trace.Add("release-target");
                });
            }
            internal int Request(ConsoleInput.AttachmentSession session) {
                return session.Invoke(() => {
                    ++Operations;
                    Trace.Add("operation");
                    if (OperationError != null) throw OperationError;
                    return 37;
                });
            }
            internal int Run() {
                using (ConsoleInput.AttachmentSession session = Open()) return Request(session);
            }
        }
        private static ConsoleInput.AttachmentResult Success() {
            return new ConsoleInput.AttachmentResult(true, 0);
        }
        private static ConsoleInput.AttachmentResult Failure(int code) {
            return new ConsoleInput.AttachmentResult(false, code);
        }
        private static void Require(bool condition, string message) {
            if (!condition) throw new InvalidOperationException(message);
        }
        private static T Reject<T>(Fixture fixture, params string[] diagnostics) where T : Exception {
            return Reject<T>(() => { fixture.Run(); }, diagnostics);
        }
        private static T Reject<T>(Action request, params string[] diagnostics) where T : Exception {
            try { request(); }
            catch (Exception error) {
                Require(error is T, "Wrong failure type: " + error.GetType().Name + ": " + error.Message);
                foreach (string detail in diagnostics)
                    Require(error.Message.Contains(detail), "Missing diagnostic " + detail + ": " + error.Message);
                return (T)error;
            }
            throw new InvalidOperationException("The attachment request unexpectedly succeeded.");
        }
        private static void Case(List<string> passed, string name, Action test) {
            try { test(); }
            catch (Exception error) { throw new InvalidOperationException(name + ": " + error.Message, error); }
            passed.Add(name);
        }
        public static string[] Run() {
            List<string> passed = new List<string>();
            Case(passed, "successful attachment runs once and detaches at session shutdown", () => {
                Fixture f = new Fixture { Attach = Success };
                Require(f.Run() == 37, "Request result was not preserved.");
                Require(f.Attempts == 1 && f.Operations == 1 && f.Detaches == 1 && f.Pauses.Count == 0,
                    "Successful request was repeated or not detached.");
                Require(String.Join(",", f.Trace) ==
                    "alive,attach,alive,ignore-control-c,alive,operation,detach,release-target",
                    "Attachment must check the target and ignore helper Ctrl+C before input; cleanup releases the handle last.");
            });
            Case(passed, "transient Win32 1 recovers before exactly one request", () => {
                Fixture f = new Fixture();
                f.Attach = () => f.Attempts == 1 ? Failure(1) : Success();
                Require(f.Run() == 37, "Recovered request result was not preserved.");
                Require(f.Attempts == 2 && f.Operations == 1 && f.Detaches == 2,
                    "Attachment recovery duplicated the request or skipped cleanup.");
                Require(f.Pauses.Count == 1 && f.Pauses[0] == 20,
                    "Transient failure must pause 20 milliseconds before retrying.");
                Require(String.Join(",", f.Trace) ==
                    "alive,attach,detach,alive,pause,alive,attach,alive,ignore-control-c,alive,operation,detach,release-target",
                    "A failed half-attachment must be detached before retrying.");
            });
            Case(passed, "persistent Win32 1 expires at one second without input", () => {
                Fixture f = new Fixture();
                Reject<TimeoutException>(f, "attempts=50", "Win32=1", "state=alive", "elapsed=1000ms");
                Require(f.Attempts == 50 && f.Now == 1000 && f.Pauses.Count == 50 &&
                    f.Operations == 0 && f.Detaches == 51,
                    "Persistent failure exceeded its retry budget or reached the request.");
                Require(f.Pauses.TrueForAll(value => value == 20), "Retry pauses changed.");
            });
            Case(passed, "every non-transient error fails without a retry", () => {
                foreach (int code in new int[] { 0, 5, 6, 87, 16389 }) {
                    Fixture f = new Fixture { Attach = () => Failure(code) };
                    Win32Exception error = Reject<Win32Exception>(f, "attempts=1",
                        "Win32=" + code, "state=alive", "non-retryable");
                    Require(error.NativeErrorCode == code && f.Attempts == 1 &&
                        f.Operations == 0 && f.Pauses.Count == 0 && f.Detaches == 2,
                        "A non-transient error was changed, retried or left attached.");
                }
            });
            Case(passed, "target exit before the first attempt fails immediately", () => {
                Fixture f = new Fixture { Alive = false, Attach = Success };
                Reject<InvalidOperationException>(f, "attempts=0", "Win32=0", "state=exited", "before attachment");
                Require(f.Attempts == 0 && f.Operations == 0 && f.Pauses.Count == 0 && f.Detaches == 1,
                    "An exited target reached attachment or input.");
            });
            Case(passed, "target exit after a failed attempt prevents the pause", () => {
                Fixture f = new Fixture();
                f.Attach = () => { f.Alive = false; return Failure(1); };
                Reject<InvalidOperationException>(f, "attempts=1", "Win32=1", "state=exited", "after failed attachment");
                Require(f.Attempts == 1 && f.Operations == 0 && f.Pauses.Count == 0 && f.Detaches == 2,
                    "The exited target was retried after a failed attachment.");
            });
            Case(passed, "target exit between attempts prevents reattachment", () => {
                Fixture f = new Fixture();
                f.Paused = () => { f.Alive = false; };
                Reject<InvalidOperationException>(f, "attempts=1", "Win32=1", "state=exited", "before attachment");
                Require(f.Attempts == 1 && f.Operations == 0 && f.Pauses.Count == 1 && f.Detaches == 2,
                    "The request attached again after its retained target exited.");
            });
            Case(passed, "target exit after successful attachment prevents input", () => {
                Fixture f = new Fixture();
                f.Attach = () => { f.Alive = false; return Success(); };
                Reject<InvalidOperationException>(f, "attempts=1", "Win32=0", "state=exited", "after successful attachment");
                Require(f.Attempts == 1 && f.Operations == 0 && f.Pauses.Count == 0 && f.Detaches == 1,
                    "Input reached a target that exited during attachment.");
            });
            Case(passed, "input errors never enter the attachment retry loop", () => {
                Win32Exception injected = new Win32Exception(1, "owned input write failed");
                Fixture f = new Fixture { Attach = Success, OperationError = injected };
                Win32Exception actual = Reject<Win32Exception>(f, "owned input write failed");
                Require(Object.ReferenceEquals(actual, injected) && f.Attempts == 1 &&
                    f.Operations == 1 && f.Pauses.Count == 0 && f.Detaches == 1,
                    "A failed input write was retried or its error replaced.");
            });
            Case(passed, "a slow failed attachment exhausts the budget without sleeping", () => {
                Fixture f = new Fixture();
                f.Attach = () => { f.Now += 1000; return Failure(1); };
                Reject<TimeoutException>(f, "attempts=1", "Win32=1", "state=alive", "elapsed=1000ms");
                Require(f.Attempts == 1 && f.Operations == 0 && f.Pauses.Count == 0 && f.Detaches == 2,
                    "An expired failed attachment was retried.");
            });
            Case(passed, "valid late attachment succeeds once despite scheduling delays", () => {
                foreach (bool delayBeforeAttempt in new bool[] { false, true }) {
                    Fixture f = new Fixture();
                    bool delayed = false;
                    f.Inspecting = () => {
                        if (delayBeforeAttempt && !delayed) { f.Now += 1000; delayed = true; }
                    };
                    f.Attach = () => { if (!delayBeforeAttempt) f.Now += 1000; return Success(); };
                    Require(f.Run() == 37 && f.Attempts == 1 && f.Operations == 1 &&
                        f.Pauses.Count == 0 && f.Detaches == 1,
                        "A valid first attachment was rejected because it was scheduled slowly.");
                }
                Fixture recovered = new Fixture();
                recovered.Attach = () => {
                    if (recovered.Attempts == 1) return Failure(1);
                    recovered.Now += 1000;
                    return Success();
                };
                Require(recovered.Run() == 37 && recovered.Attempts == 2 &&
                    recovered.Operations == 1 && recovered.Pauses.Count == 1 && recovered.Detaches == 2,
                    "A retry which succeeded after the retry window was rejected or submitted twice.");
            });
            Case(passed, "the final pause is capped by the remaining deadline", () => {
                Fixture f = new Fixture();
                f.Attach = () => { f.Now += 991; return Failure(1); };
                Reject<TimeoutException>(f, "attempts=1", "Win32=1", "state=alive", "elapsed=1000ms");
                Require(f.Attempts == 1 && f.Operations == 0 && f.Pauses.Count == 1 && f.Pauses[0] == 9,
                    "The final retry pause exceeded the shared deadline.");
            });
            Case(passed, "session creation leaves attachment until the first request", () => {
                Fixture f = new Fixture { Attach = Success };
                ConsoleInput.AttachmentSession session = f.Open();
                Require(f.Trace.Count == 0 && f.Attempts == 0 && f.ControlIgnores == 0,
                    "Opening the retained target session attached before the host observed its prompt.");
                session.Dispose();
                session.Dispose();
                Require(f.Detaches == 1 && f.Releases == 1 && f.Operations == 0,
                    "An unused session did not release its target exactly once.");
            });
            Case(passed, "multiple requests share one attachment until explicit shutdown", () => {
                Fixture f = new Fixture();
                // This is the observed failure mode: a later AttachConsole can
                // fail while the target remains alive. It must not be called.
                f.Attach = () => f.Attempts == 1 ? Success() : Failure(16389);
                ConsoleInput.AttachmentSession session = f.Open();
                try {
                    Require(f.Request(session) == 37 && f.Request(session) == 37 && f.Request(session) == 37,
                        "A later request failed to reuse the existing console.");
                    Require(f.Attempts == 1 && f.Operations == 3 && f.ControlIgnores == 1 &&
                        f.Detaches == 0 && f.Releases == 0,
                        "A request reattached, released the retained handle or detached the console.");
                } finally { session.Dispose(); }
                Require(f.Detaches == 1 && f.Releases == 1,
                    "Shutdown did not detach before releasing its retained process handle.");
                Require(f.Trace[f.Trace.Count - 2] == "detach" && f.Trace[f.Trace.Count - 1] == "release-target",
                    "The target handle was released before console detachment.");
            });
            Case(passed, "target exit between requests prevents input and reattachment", () => {
                Fixture f = new Fixture { Attach = Success };
                using (ConsoleInput.AttachmentSession session = f.Open()) {
                    f.Request(session);
                    f.Alive = false;
                    Reject<InvalidOperationException>(() => { f.Request(session); }, "target=4242", "state=exited");
                    Require(f.Attempts == 1 && f.Operations == 1 && f.Detaches == 0 && f.Releases == 0,
                        "An exited target triggered reattachment, another input request or premature handle release.");
                }
                Require(f.Detaches == 1 && f.Releases == 1, "The exited target session was not cleaned up.");
            });
            Case(passed, "failed input preserves its exception and never reattaches", () => {
                Fixture f = new Fixture { Attach = Success };
                using (ConsoleInput.AttachmentSession session = f.Open()) {
                    f.Request(session);
                    Win32Exception injected = new Win32Exception(1, "input delivery failed");
                    f.OperationError = injected;
                    Win32Exception actual = Reject<Win32Exception>(() => { f.Request(session); }, "input delivery failed");
                    Require(Object.ReferenceEquals(actual, injected) && f.Attempts == 1 &&
                        f.Operations == 2 && f.Detaches == 0 && f.Releases == 0 && f.Pauses.Count == 0,
                        "The failed input was retried or caused attachment churn.");
                    // A distinct subsequent readiness request must also reuse
                    // the session; it does not resubmit the failed input.
                    Require(session.Invoke(() => 91) == 91 && f.Attempts == 1 && f.Operations == 2,
                        "A later request reattached after a failed input operation.");
                }
                Require(f.Detaches == 1 && f.Releases == 1, "Failed input leaked the session.");
            });
            Case(passed, "failed Ctrl+C setup cleans up before any input", () => {
                Win32Exception injected = new Win32Exception(6, "ignore helper Ctrl+C failed");
                Fixture f = new Fixture { Attach = Success, IgnoringControl = () => { throw injected; } };
                Win32Exception actual = Reject<Win32Exception>(f, "ignore helper Ctrl+C failed");
                Require(Object.ReferenceEquals(actual, injected) && f.Attempts == 1 && f.Operations == 0 &&
                    f.ControlIgnores == 1 && f.Detaches == 1 && f.Releases == 1 && f.Pauses.Count == 0,
                    "Failed helper signal setup retried, injected input or leaked the session.");
            });
            Case(passed, "target exit during Ctrl+C setup prevents input", () => {
                Fixture f = new Fixture { Attach = Success };
                f.IgnoringControl = () => { f.Alive = false; };
                Reject<InvalidOperationException>(f, "target=4242", "state=exited");
                Require(f.Attempts == 1 && f.Operations == 0 && f.ControlIgnores == 1 &&
                    f.Detaches == 1 && f.Releases == 1,
                    "Input reached a target that exited during helper signal setup.");
            });
            Case(passed, "failed acquisition closes the session without a second acquisition", () => {
                Fixture f = new Fixture { Attach = () => Failure(16389) };
                ConsoleInput.AttachmentSession session = f.Open();
                Reject<Win32Exception>(() => { f.Request(session); }, "Win32=16389", "attempts=1");
                Reject<ObjectDisposedException>(() => { f.Request(session); }, "Native input session");
                session.Dispose();
                Require(f.Attempts == 1 && f.Operations == 0 && f.ControlIgnores == 0 &&
                    f.Detaches == 2 && f.Releases == 1 && f.Pauses.Count == 0,
                    "Failed acquisition was retried by a later request or released its handle twice.");
            });
            Case(passed, "disposed session never reacquires or accepts input", () => {
                Fixture f = new Fixture { Attach = Success };
                ConsoleInput.AttachmentSession session = f.Open();
                f.Request(session);
                session.Dispose();
                session.Dispose();
                Reject<ObjectDisposedException>(() => { f.Request(session); }, "Native input session");
                Require(f.Attempts == 1 && f.Operations == 1 && f.Detaches == 1 && f.Releases == 1,
                    "Disposal was repeated or a closed session accepted another request.");
            });
            return passed.ToArray();
        }
    }
}
