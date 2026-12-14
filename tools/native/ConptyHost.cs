// Test infrastructure only. Production prismrepl uses neither .NET nor C#.
// API lifetime follows Microsoft's "Creating a Pseudoconsole session" guide.
using System;
using System.ComponentModel;
using System.IO;
using System.Diagnostics;
using System.Globalization;
using System.Threading.Tasks;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace PrismRepl.Tests {
    public sealed class ConptyHost : IDisposable {
        [StructLayout(LayoutKind.Sequential)]
        private struct Coord {
            public short X, Y;
            public Coord(short x, short y) { X = x; Y = y; }
        }
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct StartupInfo {
            public int cb;
            public string lpReserved, lpDesktop, lpTitle;
            public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars;
            public int dwFillAttribute, dwFlags;
            public short wShowWindow, cbReserved2;
            public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct StartupInfoEx {
            public StartupInfo StartupInfo;
            public IntPtr lpAttributeList;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct ProcessInfo {
            public IntPtr hProcess, hThread;
            public int dwProcessId, dwThreadId;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CreatePipe(out IntPtr read, out IntPtr write,
                                              IntPtr attributes, int size);
        [DllImport("kernel32.dll")]
        private static extern int CreatePseudoConsole(Coord size, IntPtr input,
                                                       IntPtr output, uint flags,
                                                       out IntPtr console);
        [DllImport("kernel32.dll")]
        private static extern int ResizePseudoConsole(IntPtr console, Coord size);
        [DllImport("kernel32.dll")]
        private static extern void ClosePseudoConsole(IntPtr console);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool InitializeProcThreadAttributeList(IntPtr list,
            int count, int flags, ref IntPtr bytes);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags,
            IntPtr attribute, IntPtr value, IntPtr size, IntPtr previous, IntPtr returned);
        [DllImport("kernel32.dll")]
        private static extern void DeleteProcThreadAttributeList(IntPtr list);
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool CreateProcessW(string application, StringBuilder command,
            IntPtr processAttributes, IntPtr threadAttributes, bool inheritHandles,
            uint flags, IntPtr environment, string directory, ref StartupInfoEx startup,
            out ProcessInfo process);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool ReadFile(IntPtr handle, byte[] buffer, int count,
                                             out int read, IntPtr overlapped);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool WriteFile(IntPtr handle, byte[] buffer, int count,
                                              out int written, IntPtr overlapped);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetExitCodeProcess(IntPtr process, out uint status);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool TerminateProcess(IntPtr process, uint status);
        [DllImport("kernel32.dll")]
        private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);

        private IntPtr inputWrite, outputRead, console, process;
        private readonly object outputLock = new object();
        private readonly MemoryStream output = new MemoryStream();
        private Thread reader;
        private int childPid;
        private Process inputWorker;
        private bool inputWorkerFailed;
        private bool disposed;
        private string readerError;

        public ConptyHost(string executable, string arguments, string directory,
                          short width, short height) {
            IntPtr inputRead = IntPtr.Zero, outputWrite = IntPtr.Zero;
            IntPtr attributes = IntPtr.Zero;
            bool attributesInitialized = false;
            try {
                Check(CreatePipe(out inputRead, out inputWrite, IntPtr.Zero, 0));
                Check(CreatePipe(out outputRead, out outputWrite, IntPtr.Zero, 0));
                Marshal.ThrowExceptionForHR(CreatePseudoConsole(new Coord(width, height),
                    inputRead, outputWrite, 0, out console));
                IntPtr bytes = IntPtr.Zero;
                InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref bytes);
                attributes = Marshal.AllocHGlobal(bytes);
                Check(InitializeProcThreadAttributeList(attributes, 1, 0, ref bytes));
                attributesInitialized = true;
                Check(UpdateProcThreadAttribute(attributes, 0, new IntPtr(0x00020016),
                    console, new IntPtr(IntPtr.Size), IntPtr.Zero, IntPtr.Zero));
                StartupInfoEx startup = new StartupInfoEx();
                startup.StartupInfo.cb = Marshal.SizeOf(typeof(StartupInfoEx));
                // Request fresh console standard handles, not the redirected
                // CI host's stdin/stdout/stderr. Windows Terminal uses the
                // same STARTF_USESTDHANDLES flag with zero-valued handles.
                // https://github.com/microsoft/terminal/blob/main/src/cascadia/TerminalConnection/ConptyConnection.cpp
                startup.StartupInfo.dwFlags = 0x00000100; // STARTF_USESTDHANDLES
                startup.StartupInfo.hStdInput = IntPtr.Zero;
                startup.StartupInfo.hStdOutput = IntPtr.Zero;
                startup.StartupInfo.hStdError = IntPtr.Zero;
                startup.lpAttributeList = attributes;
                // Drain output on a dedicated thread to avoid ConPTY pipe deadlocks.
                reader = new Thread(ReadOutput);
                reader.IsBackground = true;
                reader.Start();
                ProcessInfo child;
                Check(CreateProcessW(executable,
                    new StringBuilder("\"" + executable + "\" " + arguments),
                    IntPtr.Zero, IntPtr.Zero, false, 0x00080000 | 0x00000400,
                    IntPtr.Zero, directory, ref startup, out child));
                process = child.hProcess;
                childPid = child.dwProcessId;
                CloseHandle(child.hThread);
            } catch {
                if (inputRead != IntPtr.Zero) { CloseHandle(inputRead); inputRead = IntPtr.Zero; }
                if (outputWrite != IntPtr.Zero) { CloseHandle(outputWrite); outputWrite = IntPtr.Zero; }
                Dispose();
                throw;
            } finally {
                if (attributesInitialized) DeleteProcThreadAttributeList(attributes);
                if (attributes != IntPtr.Zero) Marshal.FreeHGlobal(attributes);
                if (inputRead != IntPtr.Zero) CloseHandle(inputRead);
                if (outputWrite != IntPtr.Zero) CloseHandle(outputWrite);
            }
        }

        private static void Check(bool success) {
            if (!success) throw new Win32Exception(Marshal.GetLastWin32Error());
        }

        private void ReadOutput() {
            byte[] buffer = new byte[16384];
            int count;
            while (ReadFile(outputRead, buffer, buffer.Length, out count, IntPtr.Zero)
                   && count > 0) {
                lock (outputLock) {
                    if (output.Length + count > 64 * 1024 * 1024)
                        readerError = "ConPTY smoke-test output exceeded 64 MiB.";
                    else output.Write(buffer, 0, count);
                }
            }
        }

        public byte[] SnapshotBytes() {
            lock (outputLock) {
                if (readerError != null) throw new IOException(readerError);
                return output.ToArray();
            }
        }

        public string Snapshot() { return Encoding.UTF8.GetString(SnapshotBytes()); }

        public void Send(string text) {
            byte[] bytes = Encoding.UTF8.GetBytes(text);
            int offset = 0;
            while (offset < bytes.Length) {
                byte[] remaining = new byte[bytes.Length - offset];
                Array.Copy(bytes, offset, remaining, 0, remaining.Length);
                int written;
                Check(WriteFile(inputWrite, remaining, remaining.Length,
                                out written, IntPtr.Zero));
                if (written == 0) throw new IOException("ConPTY input stopped accepting data.");
                offset += written;
            }
        }

        // A separate process attaches to the child's console and queues
        // native records directly. The CI host never attaches or changes its
        // own console. The raw Send() path remains for cooked-console tests.
        public void StartNativeInput(string powershell, string workerScript) {
            if (inputWorker != null) throw new InvalidOperationException("Native input already started.");
            ProcessStartInfo info = new ProcessStartInfo(powershell,
                "-NoLogo -NoProfile -NonInteractive -File \"" + workerScript + "\" -TargetProcessId " +
                childPid.ToString(CultureInfo.InvariantCulture));
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            info.RedirectStandardInput = true;
            info.RedirectStandardOutput = true;
            inputWorker = Process.Start(info);
            if (inputWorker == null) throw new IOException("Native input worker did not start.");
            try { AwaitWorker("READY", 45000); }
            catch (Exception error) { throw NativeInputFailure(error.Message, error); }
        }

        private void AwaitWorker(string expected, int milliseconds = 20000) {
            string response = ReadWorker(milliseconds);
            if (response != expected)
                throw new IOException("Native input worker: " + response);
        }

        private string ReadWorker(int milliseconds = 20000) {
            Task<string> response = inputWorker.StandardOutput.ReadLineAsync();
            if (!response.Wait(milliseconds)) throw new IOException("Native input worker response timed out.");
            if (response.Result == null) throw new IOException("Native input worker exited unexpectedly.");
            return response.Result;
        }

        private string RequestNative(string request) {
            if (inputWorker == null) throw new InvalidOperationException("Native input worker not started.");
            try {
                Task write = inputWorker.StandardInput.WriteLineAsync(request);
                if (!write.Wait(20000)) throw new IOException("Native input worker request timed out.");
                Task flush = inputWorker.StandardInput.FlushAsync();
                if (!flush.Wait(20000)) throw new IOException("Native input worker flush timed out.");
                return ReadWorker();
            } catch (Exception error) { throw NativeInputFailure(error.Message, error); }
        }

        private void SendNative(string request) {
            string response = RequestNative(request);
            if (response != "OK") throw NativeInputFailure("Native input worker: " + response);
        }

        // Keep evidence in the workflow log as well as the raw artifact. An
        // AttachConsole error alone cannot tell us whether the R child exited.
        private IOException NativeInputFailure(string message, Exception cause = null) {
            inputWorkerFailed = true;
            StringBuilder details = new StringBuilder(message);
            try {
                if (process == IntPtr.Zero) details.Append("\nTarget process handle is unavailable.");
                else if (HasExited) {
                    uint code = ExitCode;
                    details.AppendFormat(CultureInfo.InvariantCulture,
                        "\nTarget PID {0} exited with code {1} (0x{1:X8}).", childPid, code);
                    try { FinishOutput(); }
                    catch (Exception error) { details.Append("\nOutput drain failed: ").Append(error.Message); }
                } else details.AppendFormat(CultureInfo.InvariantCulture,
                    "\nTarget PID {0} is still running.", childPid);
            } catch (Exception error) { details.Append("\nTarget-state query failed: ").Append(error.Message); }
            try {
                string text = Snapshot();
                int captured = text.Length;
                text = text.Substring(Math.Max(0, text.Length - 20000));
                text = Regex.Replace(text, @"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)", "");
                text = Regex.Replace(text, @"\x1b\[[0-?]*[ -/]*[@-~]", "");
                text = Regex.Replace(text, @"\x1b[78]", "").Replace("\r", "");
                details.AppendFormat(CultureInfo.InvariantCulture,
                    "\nCaptured terminal output ({0} characters; final plain-text tail):\n", captured);
                details.Append(text.Substring(Math.Max(0, text.Length - 10000)));
            } catch (Exception error) { details.Append("\nTranscript capture failed: ").Append(error.Message); }
            return new IOException(details.ToString(), cause);
        }

        public void SendOrdinaryLiteral(string text) {
            SendNative("L " + Convert.ToBase64String(Encoding.Unicode.GetBytes(text)));
        }

        public void SendOrdinaryKey(int vk, int character, int modifiers) {
            SendNative(String.Format(CultureInfo.InvariantCulture, "O {0} {1} {2}", vk, character, modifiers));
        }

        public bool NativeInputReady() {
            string response = RequestNative("MODE");
            if (response == "NATIVE") return true;
            if (response == "ORDINARY") return false;
            throw NativeInputFailure("Native input worker: " + response);
        }

        public void SendKey(int vk, int character, int modifiers) {
            SendNative(String.Format(CultureInfo.InvariantCulture, "K {0} {1} {2}", vk, character, modifiers));
        }

        public void SendLiteral(string text) {
            SendNative("P " + Convert.ToBase64String(Encoding.Unicode.GetBytes(text)));
        }

        private void StopNativeInput() {
            if (inputWorker == null) return;
            try {
                // Close stdin to signal EOF. If a Win32 call is blocked, kill
                // the isolated worker rather than leave it attached forever.
                if (!inputWorkerFailed) {
                    try { inputWorker.StandardInput.Close(); } catch (IOException) { }
                }
                if (!inputWorker.WaitForExit(inputWorkerFailed ? 0 : 2000)) {
                    try { inputWorker.Kill(); } catch (InvalidOperationException) { }
                    if (!inputWorker.WaitForExit(5000)) throw new IOException("Native input worker did not exit.");
                }
            } finally { inputWorker.Dispose(); inputWorker = null; }
        }

        public void Resize(short width, short height) {
            Marshal.ThrowExceptionForHR(ResizePseudoConsole(console, new Coord(width, height)));
        }

        public bool HasExited {
            get { return process != IntPtr.Zero && WaitForSingleObject(process, 0) == 0; }
        }

        public uint ExitCode {
            get {
                uint status;
                Check(GetExitCodeProcess(process, out status));
                return status;
            }
        }

        public bool WaitForExit(uint milliseconds) {
            return WaitForSingleObject(process, milliseconds) == 0;
        }

        // A signaled process handle does not mean the last output frame has
        // reached our reader. Close the pseudoconsole with its reader still
        // draining, then require EOF before inspecting the final transcript.
        public void FinishOutput() {
            if (!HasExited) throw new InvalidOperationException("Child is still running.");
            StopNativeInput();
            if (inputWrite != IntPtr.Zero) { CloseHandle(inputWrite); inputWrite = IntPtr.Zero; }
            if (console != IntPtr.Zero) { ClosePseudoConsole(console); console = IntPtr.Zero; }
            if (reader != null && !reader.Join(10000)) throw new IOException("ConPTY output did not drain.");
        }

        public void Dispose() {
            if (disposed) return;
            disposed = true;
            // TerminateProcess is asynchronous. Reap the child before its
            // loaded DLLs and private working directory are removed.
            try {
                StopNativeInput();
            } finally {
                try {
                    if (process != IntPtr.Zero && !HasExited) {
                        if (!TerminateProcess(process, 1) && !HasExited) Check(false);
                        if (WaitForSingleObject(process, 10000) != 0)
                            throw new IOException("Timed out waiting for the ConPTY child to terminate.");
                    }
                } finally {
                    if (inputWrite != IntPtr.Zero) { CloseHandle(inputWrite); inputWrite = IntPtr.Zero; }
                    // Keep the reader alive while ClosePseudoConsole flushes pending output.
                    if (console != IntPtr.Zero) { ClosePseudoConsole(console); console = IntPtr.Zero; }
                    if (reader != null) reader.Join(5000);
                    if (outputRead != IntPtr.Zero) { CloseHandle(outputRead); outputRead = IntPtr.Zero; }
                    if (process != IntPtr.Zero) { CloseHandle(process); process = IntPtr.Zero; }
                }
            }
        }
    }
}
