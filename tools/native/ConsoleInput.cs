// Test infrastructure only. Use documented console APIs rather than sending
// private Win32-input-mode escape sequences through ConPTY's VT parser.
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Threading;
using System.Diagnostics;
using System.Text;

namespace PrismRepl.Tests {
    public static class ConsoleInput {
        // INPUT_RECORD contains a 4-byte aligned union. KEY_EVENT_RECORD uses
        // a 32-bit BOOL, four 16-bit fields and a 32-bit control-state field.
        [StructLayout(LayoutKind.Explicit, Size = 20)]
        private struct Record {
            [FieldOffset(0)] public ushort Type;
            [FieldOffset(4)] public int Down;
            [FieldOffset(8)] public ushort Repeat;
            [FieldOffset(10)] public ushort Key;
            [FieldOffset(12)] public ushort Scan;
            [FieldOffset(14)] public ushort Character;
            [FieldOffset(16)] public uint Modifiers;
        }
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool AttachConsole(uint pid);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool FreeConsole();
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetConsoleCtrlHandler(IntPtr handler, bool add);
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern IntPtr CreateFileW(string path, uint access, uint share,
            IntPtr security, uint creation, uint flags, IntPtr template);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetConsoleMode(IntPtr handle, out uint mode);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetConsoleMode(IntPtr handle, uint mode);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr GetStdHandle(int which);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool WriteConsoleInputW(IntPtr handle, [In] Record[] records,
            uint length, out uint written);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool ReadConsoleInputW(IntPtr handle, [Out] Record[] records,
            uint length, out uint read);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);

        private static void Check(bool success, string operation) {
            if (!success) {
                int code = Marshal.GetLastWin32Error();
                throw new Win32Exception(code, operation + " failed (Win32 " + code + "): " + new Win32Exception(code).Message);
            }
        }
        private static Record KeyRecord(int key, int character, int modifiers) {
            if (key < 0 || key > 65535 || character < 0 || character > 65535 || modifiers < 0)
                throw new ArgumentOutOfRangeException();
            Record record = new Record();
            record.Type = 1; // KEY_EVENT
            record.Down = 1;
            record.Repeat = 1;
            record.Key = (ushort)key;
            record.Character = (ushort)character;
            record.Modifiers = (uint)modifiers;
            return record;
        }
        private static Record[] LiteralRecords(string text) {
            // Do not collapse repeats or surrogate pairs. Preserve exact UTF-16
            // units, including ESC, CR and LF, in a single ordered record batch.
            Record[] records = new Record[text.Length];
            for (int i = 0; i < text.Length; ++i) records[i] = KeyRecord(0, text[i], 0);
            return records;
        }
        private static bool IsNativeMode(uint mode) {
            return (mode & 7U) == 0 && (mode & 8U) != 0;
        }
        internal struct AttachmentResult {
            internal readonly bool Attached;
            internal readonly int ErrorCode;
            internal AttachmentResult(bool attached, int errorCode) {
                Attached = attached;
                ErrorCode = errorCode;
            }
        }
        private static string AttachmentDiagnostic(uint pid, int attempts, int code,
            string state, long elapsed, string reason) {
            return "AttachConsole(target=" + pid + ") failed: " + reason +
                "; attempts=" + attempts + "; Win32=" + code +
                "; state=" + state + "; elapsed=" + elapsed + "ms";
        }
        private static bool AttachmentAlive(uint pid, int attempts, long elapsed, Func<bool> isAlive) {
            try { return isAlive(); }
            catch (Win32Exception error) {
                throw new Win32Exception(error.NativeErrorCode, AttachmentDiagnostic(pid,
                    attempts, error.NativeErrorCode, "unavailable", elapsed,
                    "could not inspect retained target handle") + ": " + error.Message);
            }
        }
        // The delegates expose the actual acquisition boundary for deterministic
        // tests. Only initial attachment is retried, never an input operation.
        private static void AttachWithRetry(uint pid, Func<AttachmentResult> attach,
            Func<bool> isAlive, Func<long> milliseconds, Action<int> pause,
            Action detach) {
            const int limit = 1000;
            int attempts = 0;
            int code = 0;
            long start = milliseconds();
            while (true) {
                long elapsed = milliseconds() - start;
                if (!AttachmentAlive(pid, attempts, elapsed, isAlive))
                    throw new InvalidOperationException(AttachmentDiagnostic(pid,
                        attempts, code, "exited", milliseconds() - start,
                        "target exited before attachment attempt"));
                elapsed = milliseconds() - start;
                // Bound retries after failure, not the first native call:
                // scheduler delay before a successful call is not a failure.
                if (attempts > 0 && elapsed >= limit)
                    throw new TimeoutException(AttachmentDiagnostic(pid, attempts,
                        code, "alive", elapsed, "attachment deadline expired"));
                ++attempts;
                AttachmentResult result = attach();
                code = result.ErrorCode;
                if (result.Attached) {
                    if (!AttachmentAlive(pid, attempts, milliseconds() - start, isAlive))
                        throw new InvalidOperationException(AttachmentDiagnostic(pid,
                            attempts, code, "exited", milliseconds() - start,
                            "target exited after successful attachment"));
                    break;
                }
                // A failed call can leave a partial console association.
                // Clear it before either reporting the error or retrying.
                detach();
                bool alive = AttachmentAlive(pid, attempts, milliseconds() - start, isAlive);
                elapsed = milliseconds() - start;
                if (code != 1)
                    throw new Win32Exception(code, AttachmentDiagnostic(pid, attempts,
                        code, alive ? "alive" : "exited", elapsed,
                        "non-retryable attachment error") + ": " + new Win32Exception(code).Message);
                if (!alive)
                    throw new InvalidOperationException(AttachmentDiagnostic(pid,
                        attempts, code, "exited", elapsed, "target exited after failed attachment"));
                if (elapsed >= limit)
                    throw new TimeoutException(AttachmentDiagnostic(pid, attempts,
                        code, "alive", elapsed, "attachment deadline expired"));
                pause((int)Math.Min(20L, limit - elapsed));
            }
        }
        // The worker is single-threaded and owns one session. Acquire lazily:
        // READY only reports that its control pipes are ready, while the host
        // waits for the target's actual prompt before requesting input.
        internal sealed class AttachmentSession : IDisposable {
            internal readonly uint Pid;
            private readonly Func<AttachmentResult> attach;
            private readonly Func<bool> isAlive;
            private readonly Func<long> milliseconds;
            private readonly Action<int> pause;
            private readonly Action detach;
            private readonly Action ignoreControlC;
            private readonly Action releaseTarget;
            private bool attached;
            private bool disposed;

            internal AttachmentSession(uint pid, Func<AttachmentResult> attach,
                Func<bool> isAlive, Func<long> milliseconds, Action<int> pause,
                Action detach, Action ignoreControlC, Action releaseTarget) {
                Pid = pid;
                this.attach = attach;
                this.isAlive = isAlive;
                this.milliseconds = milliseconds;
                this.pause = pause;
                this.detach = detach;
                this.ignoreControlC = ignoreControlC;
                this.releaseTarget = releaseTarget;
            }
            internal void EnsureAlive() {
                if (disposed) throw new ObjectDisposedException("Native input session");
                bool alive;
                try { alive = isAlive(); }
                catch (Win32Exception error) {
                    throw new Win32Exception(error.NativeErrorCode,
                        "Native input target=" + Pid + "; state=unavailable; " + error.Message);
                }
                if (!alive) throw new InvalidOperationException(
                    "Native input target=" + Pid + "; state=exited; retained target process has exited");
            }
            internal T Invoke<T>(Func<T> operation) {
                if (disposed) throw new ObjectDisposedException("Native input session");
                if (!attached) {
                    try {
                        AttachWithRetry(Pid, attach, isAlive, milliseconds, pause, detach);
                        attached = true;
                        // AttachConsole resets control handlers. Ignore Ctrl+C
                        // only in this helper, after attachment, so a signal for
                        // R or a shell cannot terminate the input transport.
                        ignoreControlC();
                        EnsureAlive();
                    } catch {
                        Dispose();
                        throw;
                    }
                } else EnsureAlive();
                // A failed operation is never retried, reattached or resubmitted.
                // Its CONIN$ handle closes before final session detachment.
                return operation();
            }
            public void Dispose() {
                if (disposed) return;
                disposed = true;
                try { detach(); }
                finally { releaseTarget(); }
            }
        }
        private static AttachmentSession targetConsole;

        public static void OpenTarget(uint pid) {
            if (targetConsole != null) throw new InvalidOperationException("Native input session already opened.");
            // This method runs only in the isolated worker, never the CI host.
            // Save its redirected control streams before calling this method.
            FreeConsole();
            Process target = null;
            IntPtr targetHandle;
            try {
                target = Process.GetProcessById((int)pid);
                // Keep this process handle open for the entire worker session.
                // A recycled PID must never select another target.
                targetHandle = target.Handle;
            } catch (Win32Exception error) {
                if (target != null) target.Dispose();
                throw new Win32Exception(error.NativeErrorCode, AttachmentDiagnostic(pid,
                    0, error.NativeErrorCode, "unavailable", 0,
                    "could not retain target process handle") + ": " + error.Message);
            } catch (ArgumentException error) {
                if (target != null) target.Dispose();
                throw new InvalidOperationException(AttachmentDiagnostic(pid, 0, 0,
                    "unavailable", 0, "target is unavailable before attachment"), error);
            } catch (InvalidOperationException error) {
                if (target != null) target.Dispose();
                throw new InvalidOperationException(AttachmentDiagnostic(pid, 0, 0,
                    "exited", 0, "target exited before retaining its process handle"), error);
            }
            try {
                Stopwatch timer = Stopwatch.StartNew();
                targetConsole = new AttachmentSession(pid, () => {
                    bool attached = AttachConsole(pid);
                    return new AttachmentResult(attached, attached ? 0 : Marshal.GetLastWin32Error());
                }, () => {
                    uint state = WaitForSingleObject(targetHandle, 0);
                    if (state == 258) return true;
                    if (state == 0) return false;
                    int code = Marshal.GetLastWin32Error();
                    throw new Win32Exception(code, "WaitForSingleObject(target) failed");
                }, () => timer.ElapsedMilliseconds, Thread.Sleep, () => { FreeConsole(); },
                    () => Check(SetConsoleCtrlHandler(IntPtr.Zero, true), "SetConsoleCtrlHandler(ignore Ctrl+C)"),
                    target.Dispose);
            } catch {
                target.Dispose();
                throw;
            }
        }
        public static void CloseTarget() {
            AttachmentSession session = targetConsole;
            targetConsole = null;
            if (session != null) session.Dispose();
        }
        private static T WithTargetConsole<T>(uint pid, Func<T> operation) {
            if (targetConsole == null || targetConsole.Pid != pid)
                throw new InvalidOperationException("Native input session is not open for target=" + pid);
            return targetConsole.Invoke(operation);
        }
        private static void Write(uint pid, Record[] records, bool ordinary = false) {
            WithTargetConsole(pid, () => {
                if (records.Length == 0) return true;
                IntPtr input = new IntPtr(-1);
                try {
                    // The worker has redirected control pipes. Never use its
                    // standard input handle as the console input buffer.
                    input = CreateFileW("CONIN$", 0xC0000000U, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
                    Check(input != new IntPtr(-1), "CreateFileW(CONIN$)");
                    // A transcript marker can appear before Prism opens its next
                    // native editor. Wait for raw console mode; never inject into
                    // the R top-level cooked reader by accident.
                    Stopwatch timer = Stopwatch.StartNew();
                    while (true) {
                        targetConsole.EnsureAlive();
                        uint mode;
                        Check(GetConsoleMode(input, out mode), "GetConsoleMode");
                        // Rterm can leave processed input on (mode=1), or
                        // use its own unprocessed reader. Neither is Prism's
                        // native input mode. Callers verify ordinary prompts.
                        if (ordinary ? !IsNativeMode(mode) : IsNativeMode(mode)) break;
                        if (timer.ElapsedMilliseconds >= 10000)
                            throw new TimeoutException("Native console input did not open; mode=" + mode);
                        Thread.Sleep(20);
                    }
                    int offset = 0;
                    while (offset < records.Length) {
                        int count = Math.Min(1024, records.Length - offset);
                        Record[] batch = new Record[count];
                        Array.Copy(records, offset, batch, 0, count);
                        targetConsole.EnsureAlive();
                        uint written;
                        Check(WriteConsoleInputW(input, batch, (uint)count, out written), "WriteConsoleInputW");
                        if (written == 0 || written > count) throw new InvalidOperationException("Invalid console write count");
                        offset += (int)written;
                    }
                    return true;
                } finally {
                    if (input != new IntPtr(-1)) CloseHandle(input);
                }
            });
        }
        public static void WriteLiteral(uint pid, string text) { Write(pid, LiteralRecords(text)); }
        public static void WriteKey(uint pid, int key, int character, int modifiers) {
            Write(pid, new Record[] { KeyRecord(key, character, modifiers) });
        }
        public static void WriteOrdinaryLiteral(uint pid, string text) { Write(pid, LiteralRecords(text), true); }
        public static void WriteOrdinaryKey(uint pid, int key, int character, int modifiers) {
            Write(pid, new Record[] { KeyRecord(key, character, modifiers) }, true);
        }
        // Query input readiness only. Reading the screen buffer of a
        // different ConPTY client is not a portable console operation.
        public static bool NativeInputReady(uint pid) {
            return WithTargetConsole(pid, () => {
                IntPtr input = new IntPtr(-1);
                try {
                    input = CreateFileW("CONIN$", 0x80000000U, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
                    Check(input != new IntPtr(-1), "CreateFileW(CONIN$)");
                    uint mode;
                    Check(GetConsoleMode(input, out mode), "GetConsoleMode");
                    targetConsole.EnsureAlive();
                    return IsNativeMode(mode);
                } finally {
                    if (input != new IntPtr(-1)) CloseHandle(input);
                }
            });
        }
        // Standalone real-console transport check. No R or Prism code involved.
        public static void VerifyRoundTrip() {
            // Mode 1 was observed on the R 4.5.0 CI runner; it is an
            // ordinary console mode, not a reason to block input forever.
            if (IsNativeMode(0U) || IsNativeMode(1U) || IsNativeMode(9U) ||
                !IsNativeMode(8U) || !IsNativeMode(136U))
                throw new InvalidOperationException("Console mode classification failed.");
            IntPtr input = GetStdHandle(-10);
            uint saved;
            Check(GetConsoleMode(input, out saved), "GetConsoleMode(probe)");
            try {
                Check(SetConsoleMode(input, (saved | 8U | 128U) & ~(7U | 64U | 512U)), "SetConsoleMode(probe)");
                Record[] expectedText = LiteralRecords("\u001b[200~aa\n\u6f22\U0001f9ea\u001b[201~");
                Record[] expected = new Record[expectedText.Length + 2];
                Array.Copy(expectedText, expected, expectedText.Length);
                expected[expectedText.Length] = KeyRecord(74, 10, 8);
                expected[expectedText.Length + 1] = KeyRecord(13, 13, 0);
                Console.WriteLine("NATIVE_RECORDS_READY");
                Console.Write(" [42] r> ");
                Console.Out.Flush();
                Stopwatch timer = Stopwatch.StartNew();
                int i = 0;
                Record[] one = new Record[1];
                while (i < expected.Length && timer.ElapsedMilliseconds < 90000) {
                    uint result = WaitForSingleObject(input, 100);
                    if (result == 258) continue;
                    if (result != 0) throw new InvalidOperationException("Console wait failed: " + result);
                    uint read;
                    Check(ReadConsoleInputW(input, one, 1, out read), "ReadConsoleInputW");
                    if (read == 0 || one[0].Type != 1 || one[0].Down == 0) continue;
                    Record actual = one[0];
                    for (int repeat = 0; repeat < actual.Repeat; ++repeat) {
                        if (i >= expected.Length || actual.Character != expected[i].Character ||
                            actual.Key != expected[i].Key || actual.Modifiers != expected[i].Modifiers)
                            throw new InvalidOperationException("Native record mismatch at " + i + ": char=" + actual.Character + ", key=" + actual.Key + ", modifiers=" + actual.Modifiers);
                        ++i;
                    }
                }
                if (i != expected.Length) throw new TimeoutException("Native record round trip incomplete: " + i);
                Console.WriteLine("NATIVE_RECORDS_OK");
                Console.Out.Flush();
            } finally { Check(SetConsoleMode(input, saved), "Restore probe console mode"); }
        }
    }
}
