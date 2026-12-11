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
        [StructLayout(LayoutKind.Sequential)]
        private struct Coord { public short X, Y; }
        [StructLayout(LayoutKind.Sequential)]
        private struct SmallRect { public short Left, Top, Right, Bottom; }
        [StructLayout(LayoutKind.Sequential)]
        private struct ScreenInfo {
            public Coord Size, Cursor;
            public ushort Attributes;
            public SmallRect Window;
            public Coord MaximumWindowSize;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct CursorInfo { public uint Size; public int Visible; }
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetConsoleCursorInfo(IntPtr handle, out CursorInfo info);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetConsoleScreenBufferInfo(IntPtr handle, out ScreenInfo info);
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool ReadConsoleOutputCharacterW(IntPtr handle, StringBuilder text,
            uint length, Coord start, out uint read);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);

        private static void Check(bool success, string operation) {
            if (!success) throw new Win32Exception(Marshal.GetLastWin32Error(), operation);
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
        private static void Write(uint pid, Record[] records, bool ordinary = false) {
            if (records.Length == 0) return;
            // This method runs only in the isolated worker, never the CI host.
            FreeConsole();
            Check(AttachConsole(pid), "AttachConsole(target)");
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
                    uint mode;
                    Check(GetConsoleMode(input, out mode), "GetConsoleMode");
                    // Rterm's getline clears ENABLE_PROCESSED_INPUT only.
                    // Ordinary-reader injection is explicit and follows a
                    // verified ordinary prompt, never a Prism draft.
                    if (ordinary ? (mode & 1U) == 0 :
                        ((mode & 7U) == 0 && (mode & 8U) != 0)) break;
                    if (timer.ElapsedMilliseconds >= 10000)
                        throw new TimeoutException("Native console input did not open; mode=" + mode);
                    Thread.Sleep(20);
                }
                int offset = 0;
                while (offset < records.Length) {
                    int count = Math.Min(1024, records.Length - offset);
                    Record[] batch = new Record[count];
                    Array.Copy(records, offset, batch, 0, count);
                    uint written;
                    Check(WriteConsoleInputW(input, batch, (uint)count, out written), "WriteConsoleInputW");
                    if (written == 0 || written > count) throw new InvalidOperationException("Invalid console write count");
                    offset += (int)written;
                }
            } finally {
                if (input != new IntPtr(-1)) CloseHandle(input);
                // Detach between requests so this worker cannot keep the
                // pseudoconsole alive after the tested process exits.
                FreeConsole();
            }
        }
        public static void WriteLiteral(uint pid, string text) { Write(pid, LiteralRecords(text)); }
        public static void WriteKey(uint pid, int key, int character, int modifiers) {
            Write(pid, new Record[] { KeyRecord(key, character, modifiers) });
        }
        public static void WriteOrdinaryLiteral(uint pid, string text) { Write(pid, LiteralRecords(text), true); }
        public static void WriteOrdinaryKey(uint pid, int key, int character, int modifiers) {
            Write(pid, new Record[] { KeyRecord(key, character, modifiers) }, true);
        }
        // Observe the actual active input row, not a possibly delayed VT
        // transcript. Return empty outside Prism's native input mode.
        public static string CurrentRow(uint pid) {
            FreeConsole();
            Check(AttachConsole(pid), "AttachConsole(target)");
            IntPtr input = new IntPtr(-1), output = new IntPtr(-1);
            try {
                input = CreateFileW("CONIN$", 0x80000000U, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
                Check(input != new IntPtr(-1), "CreateFileW(CONIN$)");
                uint mode;
                Check(GetConsoleMode(input, out mode), "GetConsoleMode");
                if ((mode & 7U) != 0 || (mode & 8U) == 0) return "";
                output = CreateFileW("CONOUT$", 0x80000000U, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
                Check(output != new IntPtr(-1), "CreateFileW(CONOUT$)");
                CursorInfo cursor;
                Check(GetConsoleCursorInfo(output, out cursor), "GetConsoleCursorInfo");
                if (cursor.Visible == 0) return "";
                ScreenInfo info;
                Check(GetConsoleScreenBufferInfo(output, out info), "GetConsoleScreenBufferInfo");
                if (info.Cursor.Y < info.Window.Top || info.Cursor.Y > info.Window.Bottom) return "";
                Coord start = new Coord { X = info.Window.Left, Y = info.Cursor.Y };
                int width = info.Window.Right - info.Window.Left + 1;
                if (width <= 0) return "";
                StringBuilder row = new StringBuilder(width + 1);
                uint read;
                Check(ReadConsoleOutputCharacterW(output, row, (uint)width, start, out read),
                    "ReadConsoleOutputCharacterW");
                if (read != width) return "";
                return row.ToString();
            } finally {
                if (output != new IntPtr(-1)) CloseHandle(output);
                if (input != new IntPtr(-1)) CloseHandle(input);
                FreeConsole();
            }
        }
        // Standalone real-console transport check. No R or Prism code involved.
        public static void VerifyRoundTrip() {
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
                Console.CursorVisible = true;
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
