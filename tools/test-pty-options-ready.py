"""Verify prompt synchronization against representative native terminal frames.

This standard-library test loads only the pure VT model and wait_prompt
function. It never starts R or opens a terminal.
"""
import ast
import contextlib
import io
import json
import os
import struct
import subprocess
import sys
import tempfile
from unittest import mock
import runpy
import re
import termios
from types import SimpleNamespace
import codecs
from pathlib import Path
import unicodedata
import unittest
from pty_support import (fullscreen_editor_ready, isolated_clipboard, matches_repl_prompt,
                         wait_process_exit, terminate_process_group)


TOOLS = Path(__file__).resolve().parent


def load_definition(path, name, namespace):
    node = next(node for node in ast.walk(ast.parse(path.read_text(encoding="utf-8")))
                if isinstance(node, (ast.ClassDef, ast.FunctionDef)) and node.name == name)
    exec(compile(ast.Module(body=[node], type_ignores=[]), str(path), "exec"), namespace)
    return namespace[name]


Screen = load_definition(TOOLS / "pty-fullscreen.py", "Screen",
                         {"codecs": codecs, "unicodedata": unicodedata})


def frame(prompt, controls=b"", title="PRISM REPL"):
    return (controls + b"\x1b[2J\x1b[H " + title.encode() + b"\x1b[3;1H " +
            prompt.encode() + b"\x1b[?25h")


class PromptReadinessTests(unittest.TestCase):
    def observed_readiness(self, frames, staged=""):
        model, raw, results = Screen(6, 100), bytearray(), []

        def wait_until(check, description):
            for chunk in frames:
                raw.extend(chunk)
                model.feed(chunk)
                results.append(check())
                if results[-1]:
                    return
            raise AssertionError(description)

        wait_prompt = load_definition(TOOLS / "pty-options.py", "wait_prompt",
                                      {"model": model, "raw": raw, "wait_until": wait_until,
                                       "matches_repl_prompt": matches_repl_prompt})
        wait_prompt(staged)
        return results

    def test_parent_repaint_does_not_mean_the_selected_command_finished(self):
        frames = [
            frame("[12] r> :unbind", b"\x1b[?2004h"),
            frame("newline", title="Disable a shortcut action"),
            frame("[13] r>", b"\x1b[?2004l"),
            b"\x1b[?2004h",
        ]
        self.assertEqual(self.observed_readiness(frames), [False, False, False, True])

    def test_pending_text_does_not_count_as_an_empty_prompt(self):
        self.assertEqual(self.observed_readiness([
            frame("[12] r> :bind newline F4", b"\x1b[?2004h"),
            frame("[12] r>"),
        ]), [False, True])

    def test_staged_prompt_must_match_the_complete_expected_text(self):
        self.assertEqual(self.observed_readiness([
            frame("[12] r> :bind newline F4", b"\x1b[?2004h"),
            frame("[12] r> :bind newline "),
        ], staged=":bind newline"), [False, True])

    def test_numbered_prompt_rejects_missing_number_and_unrelated_text(self):
        for line in ("r>", "[0] r>", "[12] r> extra", "[12] r> x <- 1"):
            self.assertFalse(matches_repl_prompt(line))
        self.assertTrue(matches_repl_prompt("  [1000] r>  "))
        self.assertTrue(matches_repl_prompt("[12] r> :recall 1", ":recall 1"))

    def test_closed_input_and_incomplete_reopen_never_count_as_ready(self):
        self.assertEqual(self.observed_readiness([
            frame("[12] r>", b"\x1b[?2004h\x1b[?2004l"),
            b"\x1b[?2004",
            b"h",
        ]), [False, False, True])
        with self.assertRaisesRegex(AssertionError, "editable prompt"):
            self.observed_readiness([frame("[12] r>", b"\x1b[?2004h\x1b[?2004l")])


    def test_shell_and_context_help_wait_for_numbered_prompt(self):
        # Execute the real nested readiness functions with a simulated tty.
        for file, function, layout in (
            ("pty-shell.py", "editor_ready", "fullscreen"),
            ("pty-shell.py", "editor_ready", "inline"),
            ("pty-shell.py", "editor_ready", "basic"),
            ("pty-context-help.py", "ready_editor", "fullscreen"),
            ("pty-context-help.py", "ready_editor", "inline"),
        ):
            with self.subTest(file=file, layout=layout):
                model, raw, results = Screen(6, 100), bytearray(), []
                frames = [frame("r>", b"\x1b[?2004h"),
                          frame("[6] r> unfinished"), frame("[6] r>")]
                if layout != "basic":
                    frames.insert(2, frame("[6] r>", b"\x1b[?2004l"))
                    frames[-1] = frame("[6] r>", b"\x1b[?2004h")

                def wait_until(check, description):
                    for chunk in frames:
                        raw.extend(chunk)
                        model.feed(chunk)
                        results.append(check())
                        if results[-1]:
                            return
                    raise AssertionError(description)

                fake_termios = SimpleNamespace(ICANON=termios.ICANON, ECHO=termios.ECHO,
                                               tcgetattr=lambda _: [0, 0, 0, 0])
                load_definition(TOOLS / file, function, {
                    "model": model, "raw": raw, "wait_until": wait_until,
                    "matches_repl_prompt": matches_repl_prompt, "layout": layout,
                    "termios": fake_termios, "slave": 0,
                })()
                self.assertEqual(results, [False] * (len(frames) - 1) + [True])

    def test_prefix_switch_can_be_checked_after_welcome_scrolled_away(self):
        model = Screen(6, 100)
        status_prefix = load_definition(TOOLS / "pty-command-prefix.py", "status_prefix", {"model": model})
        for prefix, other in (("/", ":"), (":", "/"), ("/", ":")):
            model.feed(frame("[6] r>") + b"\x1b[5;1H Ready  |  local R process  |  " +
                       prefix.encode() + b"status configures session information")
            self.assertTrue(status_prefix(prefix))
            self.assertFalse(status_prefix(other))
            self.assertNotIn("help commands", model.text())

    def test_probe_runner_does_not_stop_after_first_failure(self):
        run_probes = runpy.run_path(str(TOOLS / "run-terminal-probes.py"))["run_probes"]
        calls = []
        def run(args):
            calls.append(args[-1])
            return SimpleNamespace(returncode=1 if args[-1] == "first.py" else 0)
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            self.assertEqual(run_probes(["first.py", "second.py"], run), 1)
            self.assertEqual(run_probes(["second.py"], run), 0)
        self.assertEqual(calls, ["first.py", "second.py", "second.py"])
        self.assertIn("FAIL: first.py (exit 1)", output.getvalue())

    def test_synchronized_frame_is_not_visible_until_complete(self):
        model = Screen(8, 34)
        model.feed(b"\x1b[?1049h" + frame("[1] r>"))
        before = model.text()
        model.feed(b"\x1b[?2026h\x1b[2J\x1b[1;1Hnewline")
        self.assertEqual(model.text(), before)
        self.assertEqual(model.sync_frames, 0)
        model.feed(b"\x1b[?2026")
        self.assertEqual(model.text(), before)
        model.feed(b"l")
        self.assertIn("newline", model.text())
        self.assertEqual(model.sync_frames, 1)

    def test_old_size_frame_is_checked_at_old_geometry(self):
        model = Screen(32, 132)
        model.feed(b"\x1b[?1049h")
        def repaint(rows):
            body = b"\x1b[?2026h\x1b[2J" + b"".join(
                f"\x1b[{i};1Hrow {i}\x1b[K".encode() for i in range(1, rows + 1))
            return body + b"\x1b[?25h\x1b[?2026l"
        model.request_resize(24, 55)
        model.feed(repaint(32))
        self.assertEqual((model.rows, model.columns), (32, 132))
        self.assertEqual(model.resize_target, (24, 55))
        self.assertFalse(model.bad_cursor)
        new = repaint(24)
        model.feed(new[:-1])
        self.assertEqual(model.rows, 32)
        model.feed(new[-1:])
        self.assertEqual((model.rows, model.columns), (24, 55))
        self.assertIsNone(model.resize_target)
        self.assertIn("row 24", model.text())
        self.assertFalse(model.bad_cursor)
        # A real out-of-bounds paint after the new frame still fails.
        model.feed(b"\x1b[25;1H")
        self.assertEqual(model.bad_cursor, [(24, 0, 24, 55)])

    def test_explorer_filter_baseline_waits_for_final_navigation_frame(self):
        model = Screen(30, 110)

        def preview_frame(row):
            return (b"\x1b[?2026h\x1b[2J\x1b[1;1HObject explorer: preview_frame"
                    b"\x1b[3;1HChildren [Preview] Attributes" +
                    f"\x1b[5;1H> {row}   {row}   entry_{row}".encode() +
                    b"\x1b[29;1HRows 201-260 of 260\x1b[?2026l")

        # A slower reader sees the second PageDown and each Up separately.
        # The old 24[0-9] predicate returned at 248 before the four Up events.
        final = preview_frame(244)
        chunks = iter([preview_frame(row) for row in (248, 247, 246, 245)] +
                      [final[:-1], final[-1:]])
        observed = []

        def collect(_seconds):
            model.feed(next(chunks))
            selected = re.search(r"(?m)^\s*>\s+(\d+)\b", model.text())
            observed.append(int(selected.group(1)))

        namespace = {"model": model, "collect": collect, "re": re,
                     "time": SimpleNamespace(monotonic=lambda: len(observed) * .05),
                     "process": SimpleNamespace(poll=lambda: None)}
        load_definition(TOOLS / "pty-explorer.py", "wait_until", namespace)
        wait_preview_row = load_definition(TOOLS / "pty-explorer.py", "wait_preview_row", namespace)
        wait_preview_row(244)
        self.assertEqual(observed, [248, 247, 246, 245, 245, 244])
        before_filter = model.text()
        model.feed(b"\x1b[?2026h\x1b[2J\x1b[1;1HFilter values: target\x1b[?2026l")
        model.feed(final)
        self.assertEqual(model.text(), before_filter)

    def test_explorer_resized_filter_baseline_waits_for_complete_new_geometry(self):
        model = Screen(30, 110)
        model.feed(b"\x1b[?1049h")

        def repaint(rows):
            return (b"\x1b[?2026h\x1b[2J" + b"".join(
                f"\x1b[{i};1H{'café-second' if i == 5 else 'row ' + str(i)}\x1b[K".encode()
                for i in range(1, rows + 1)) + b"\x1b[?2026l")

        model.feed(repaint(30))
        resized = repaint(24)
        chunks = iter([repaint(30), resized[:-1], resized[-1:]])
        observed = []

        def collect(_seconds):
            model.feed(next(chunks))
            observed.append((model.rows, model.columns, model.resize_target))

        namespace = {"model": model, "collect": collect,
                     "time": SimpleNamespace(monotonic=lambda: len(observed) * .05),
                     "process": SimpleNamespace(pid=123, poll=lambda: None),
                     "fcntl": SimpleNamespace(ioctl=mock.Mock()), "slave": 0,
                     "termios": termios, "struct": struct,
                     "os": SimpleNamespace(kill=mock.Mock()),
                     "signal": SimpleNamespace(SIGWINCH=28)}
        load_definition(TOOLS / "pty-explorer.py", "wait_until", namespace)
        resize = load_definition(TOOLS / "pty-explorer.py", "resize", namespace)
        resize(24, 58)
        self.assertEqual(observed, [(30, 110, (24, 58)),
                                    (30, 110, (24, 58)), (24, 58, None)])
        self.assertIn("café-second", model.text())
        self.assertFalse(model.bad_cursor)

    def test_editor_waits_for_native_mode_and_paste_open(self):
        model = Screen(8, 90)
        model.feed(b"\x1b[?1049h" + frame("[6] r> :files /tmp"))
        raw = bytearray(b"\x1b[?2004h\x1b[?2004l")
        with mock.patch("pty_support.termios.tcgetattr", return_value=[0, 0, 0, 0]) as mode:
            self.assertFalse(fullscreen_editor_ready(model, raw, 123, ":files"))
            raw.extend(b"\x1b[?2004h")
            mode.return_value = [0, 0, 0, termios.ICANON | termios.ECHO]
            self.assertFalse(fullscreen_editor_ready(model, raw, 123, ":files"))
            mode.return_value = [0, 0, 0, 0]
            self.assertTrue(fullscreen_editor_ready(model, raw, 123, ":files"))
            self.assertFalse(fullscreen_editor_ready(model, raw, 123))
            model.feed(b"\x1b[4;1H\xe2\x86\xaa folder with spaces\x1b[4;22H")
            self.assertTrue(fullscreen_editor_ready(model, raw, 123, ":files"))
            self.assertFalse(fullscreen_editor_ready(model, raw, 123, ":source"))
            model.feed(frame("[7] r>"))
            self.assertTrue(fullscreen_editor_ready(model, raw, 123))
            model.feed(b"\x1b[?25l")
            self.assertFalse(fullscreen_editor_ready(model, raw, 123))

    def test_isolated_clipboard_roundtrip(self):
        with tempfile.TemporaryDirectory() as directory:
            env = dict(os.environ)
            clipboard = isolated_clipboard(Path(directory), env)
            value = "Mean café 漢字\n".encode()
            subprocess.run(["wl-copy"], input=value, env=env, check=True)
            self.assertEqual(clipboard.read_bytes(), value)
            result = subprocess.run(["wl-paste", "--no-newline"], env=env,
                                    check=True, stdout=subprocess.PIPE)
            self.assertEqual(result.stdout, value)

    def test_windows_workflows_use_one_r_installation(self):
        for name in ("check.yaml", "release.yaml"):
            text = (TOOLS.parent / ".github/workflows" / name).read_text(encoding="utf-8")
            self.assertIn(". ./tools/windows-r-tools.ps1", text)
            self.assertIn("& $rTools.R CMD INSTALL .", text)
            self.assertIn("& $rTools.Rscript tools/test-appearance-independence.R", text)
            self.assertIn("& $rTools.Rscript tools/test-cran-worker.R", text)
            self.assertIn("& $probe -Rterm $rTools.Rterm", text)
            self.assertIn("windows-conpty-transport.ps1", text)
            for block in text.split("\n      - "):
                if "shell: pwsh" in block:
                    self.assertNotIn("\n          R CMD INSTALL", block)
            self.assertIn("$failedProbes += $probe", text)
            self.assertIn("if ($failedProbes.Count -gt 0) { throw", text)
        helper = (TOOLS / "windows-r-tools.ps1").read_text(encoding="utf-8")
        self.assertIn("Get-Command Rscript.exe -CommandType Application -TotalCount 1", helper)
        self.assertIn("windows-r-bin.R", helper)
        self.assertIn('R.home("bin")', (TOOLS / "windows-r-bin.R").read_text(encoding="utf-8"))
        for name in ("windows-console-smoke.ps1", "windows-launch-smoke.ps1"):
            text = (TOOLS / name).read_text(encoding="utf-8")
            self.assertIn("Get-PrismRTools $Rterm", text)
            self.assertNotIn("Get-Command Rterm.exe", text)
            self.assertNotIn("--interactive", text)

    def test_conpty_startup_requests_fresh_standard_handles(self):
        text = (TOOLS / "native/ConptyHost.cs").read_text(encoding="utf-8")
        self.assertIn("startup.StartupInfo.dwFlags = 0x00000100", text)
        for name in ("hStdInput", "hStdOutput", "hStdError"):
            self.assertIn(f"startup.StartupInfo.{name} = IntPtr.Zero;", text)
        self.assertIn("0x00080000", text)  # EXTENDED_STARTUPINFO_PRESENT
        self.assertIn("IntPtr.Zero, IntPtr.Zero, false,", text)  # no handle inheritance

    def test_process_exit_poll_does_not_depend_on_timed_wait(self):
        child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(.05)"],
                                 start_new_session=True)
        with mock.patch.object(child, "wait", side_effect=AssertionError("timed wait called")):
            self.assertEqual(wait_process_exit(child, 3), 0)
        self.assertEqual(child.returncode, 0)

    def test_process_exit_poll_preserves_exit_code_and_timeout(self):
        child = subprocess.Popen([sys.executable, "-c", "import sys; sys.exit(7)"],
                                 start_new_session=True)
        self.assertEqual(wait_process_exit(child, 3), 7)
        child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)"],
                                 start_new_session=True)
        try:
            with self.assertRaises(subprocess.TimeoutExpired):
                wait_process_exit(child, .01)
        finally:
            terminate_process_group(child)
        self.assertIsNotNone(child.returncode)

    def test_process_group_disappearance_is_not_a_secondary_failure(self):
        child = mock.Mock()
        child.poll.side_effect = [None, None, 0]
        with mock.patch("os.killpg", side_effect=PermissionError("group disappeared")):
            terminate_process_group(child)
        child = mock.Mock()
        child.poll.return_value = None
        child.args = ["R"]
        with mock.patch("os.killpg", side_effect=PermissionError("live group")), \
             mock.patch("pty_support.wait_process_exit", side_effect=subprocess.TimeoutExpired(child.args, .5)):
            with self.assertRaises(subprocess.TimeoutExpired):
                terminate_process_group(child)

    def test_macos_utilities_preflight_retains_setup_r(self):
        for name in ("check.yaml", "release.yaml"):
            text = (TOOLS.parent / ".github/workflows" / name).read_text(encoding="utf-8")
            self.assertLess(text.index("run: bash tools/prepare-macos-utils.sh"),
                            text.index("uses: r-lib/actions/setup-r@v2"))
            self.assertIn("HOMEBREW_NO_AUTO_UPDATE: '1'", text)
            self.assertIn("timeout-minutes: 20", text)
        helper = (TOOLS / "prepare-macos-utils.sh").read_text(encoding="utf-8")
        self.assertIn("brew install qpdf pkgconfig checkbashisms ghostscript", helper)
        self.assertIn("exit 1", helper)


    def test_windows_probes_send_native_records_not_raw_vt_paste(self):
        for name in ("windows-console-smoke.ps1", "windows-launch-smoke.ps1"):
            text = (TOOLS / name).read_text(encoding="utf-8")
            self.assertIn('$session.SendLiteral("$esc[200~', text)
            self.assertNotIn('$session.Send("$esc[200~', text)
            self.assertIn('$session.SendKey(13, 13, 0)', text)
            self.assertIn('if ($primaryFailure) { Write-Warning', text)
            self.assertIn('Remove-PrismProbeDirectory', text)
        text = (TOOLS / "windows-launch-smoke.ps1").read_text(encoding="utf-8")
        self.assertIn("Wait-Text '[1] r> '", text)
        self.assertNotIn("Wait-Text 'r> '\n", text)
        fixture = (TOOLS / "native/windows-console-session.R").read_text(encoding="utf-8")
        self.assertIn('NATIVE_PASTE_READY', fixture)
        self.assertIn('identical(event$type, "paste")', fixture)
        self.assertIn('NATIVE_PASTE_OK', fixture)

    def test_windows_native_input_bypasses_vt_parser(self):
        host = (TOOLS / "native/ConptyHost.cs").read_text(encoding="utf-8")
        self.assertNotIn("EncodeLiteral", host)
        self.assertNotIn("EncodeKey", host)
        self.assertIn('SendNative("P " + Convert.ToBase64String(Encoding.Unicode.GetBytes(text)))', host)
        self.assertIn('info.RedirectStandardInput = true', host)
        self.assertIn('info.RedirectStandardOutput = true', host)
        self.assertIn('info.CreateNoWindow = true', host)
        self.assertIn('response.Wait(milliseconds)', host)
        self.assertIn('write.Wait(20000)', host)
        self.assertIn('flush.Wait(20000)', host)
        worker = (TOOLS / "native/windows-input-worker.ps1").read_text(encoding="utf-8")
        self.assertIn('[Console]::OpenStandardInput()', worker)
        self.assertIn('[Console]::OpenStandardOutput()', worker)
        self.assertIn('WriteLiteral($TargetProcessId, $text)', worker)
        native = (TOOLS / "native/ConsoleInput.cs").read_text(encoding="utf-8")
        self.assertIn('bool attached = AttachConsole(pid);', native)
        self.assertIn('WithTargetConsole(pid, () => {', native)
        self.assertIn('targetHandle = target.Handle;', native)
        self.assertIn('CreateFileW("CONIN$"', native)
        self.assertIn('Check(WriteConsoleInputW(input, batch', native)
        self.assertIn('records[i] = KeyRecord(0, text[i], 0)', native)
        self.assertIn('offset += (int)written', native)
        self.assertIn('return targetConsole.Invoke(operation);', native)
        self.assertIn('try { detach(); }\n                finally { releaseTarget(); }', native)
        self.assertIn('SetConsoleCtrlHandler(IntPtr.Zero, true)', native)
        self.assertIn('::OpenTarget($TargetProcessId)', worker)
        self.assertIn('::CloseTarget()', worker)
        self.assertLess(worker.index('[Console]::OpenStandardInput()'), worker.index('::OpenTarget('))
        self.assertLess(worker.index('::OpenTarget('), worker.index("$writer.WriteLine('READY')"))
        finish = host.split('public void FinishOutput()', 1)[1].split('public void Dispose()', 1)[0]
        self.assertLess(finish.index('StopNativeInput();'), finish.index('ClosePseudoConsole(console)'))
        self.assertIn('(mode & 7U) == 0 && (mode & 8U) != 0', native)
        self.assertIn('timer.ElapsedMilliseconds >= 10000', native)

    def test_windows_native_roundtrip_is_real_and_independent(self):
        probe = (TOOLS / "windows-conpty-transport.ps1").read_text(encoding="utf-8")
        self.assertIn("Wait-Transport 'PRISM_TRANSPORT_42'", probe)
        self.assertIn("Wait-Transport 'NATIVE_RECORDS_READY'", probe)
        self.assertIn("Assert-PrismSessionExit $session 'NATIVE_RECORDS_OK'", probe)
        self.assertIn('windows-input-roundtrip.ps1', probe)
        native = (TOOLS / "native/ConsoleInput.cs").read_text(encoding="utf-8")
        self.assertIn('Check(ReadConsoleInputW(input, one, 1, out read)', native)
        self.assertIn('actual.Character != expected[i].Character', native)
        self.assertIn('actual.Key != expected[i].Key', native)
        self.assertIn('actual.Modifiers != expected[i].Modifiers', native)
        self.assertIn('if (i != expected.Length) throw', native)
        for name in ("windows-console-smoke.ps1", "windows-launch-smoke.ps1"):
            text = (TOOLS / name).read_text(encoding="utf-8")
            self.assertIn('$session.StartNativeInput(', text)
            self.assertIn('windows-input-worker.ps1', text)

    def test_conpty_cleanup_waits_before_releasing_loaded_dll(self):
        text = (TOOLS / "native/ConptyHost.cs").read_text(encoding="utf-8")
        dispose = text.split('public void Dispose()', 1)[1]
        self.assertLess(dispose.index('TerminateProcess(process, 1)'),
                        dispose.index('WaitForSingleObject(process, 10000)'))
        self.assertLess(dispose.index('WaitForSingleObject(process, 10000)'),
                        dispose.index('CloseHandle(process)'))
        self.assertIn('} finally {', dispose)

    def test_windows_launcher_uses_completed_top_level_task(self):
        script = (TOOLS.parent / "inst/launch/prismr.R").read_text(encoding="utf-8")
        windows = script.split('if (.Platform$OS.type == "windows") {', 1)[1].split('} else if (!requireNamespace', 1)[0]
        self.assertIn('base::addTaskCallback(function(expr, value, ok, visible)', windows)
        self.assertIn('identical(expr, 0) || identical(expr, 0L)', windows)
        self.assertIn('FALSE', windows)
        self.assertNotIn('later::later', windows)
        probe = (TOOLS / "windows-launch-smoke.ps1").read_text(encoding="utf-8")
        self.assertLess(probe.index('$session.Send("0`r")'), probe.index("Wait-Text '[1] r> '"))
        self.assertIn('getTaskCallbackNames()', probe)

    def test_windows_probe_waits_for_real_draft_and_ordinary_reader(self):
        probe = (TOOLS / "windows-console-smoke.ps1").read_text(encoding="utf-8")
        self.assertIn("windows-screen-state.ps1", probe)
        readiness = (TOOLS / 'windows-screen-state.ps1').read_text(encoding='utf-8')
        self.assertIn('$session.NativeInputReady()', readiness)
        self.assertIn('$view.complete -and $view.visible', readiness)
        self.assertIn('$session.SnapshotBytes()', readiness)
        self.assertIn('Wait-PrismDraft $Staged', probe)
        self.assertIn('Send-PrismExpression $paths -Staged', probe)
        self.assertIn('Wait-PrismShellPause\n    $session.SendKey(67, 3, 8)', probe)
        self.assertIn('Wait-PrismShellPause\n    $session.SendKey(13, 13, 0)', probe)
        self.assertIn("Wait-PrismDraft 'this_must_not_run('\n    $session.SendKey(67, 3, 8)\n    Wait-PrismDraft", probe)
        native = (TOOLS / "native/ConsoleInput.cs").read_text(encoding="utf-8")
        self.assertIn('ordinary ? !IsNativeMode(mode) : IsNativeMode(mode)', native)
        self.assertNotIn('GetConsoleCursorInfo', native)
        self.assertNotIn('ReadConsoleOutputCharacterW', native)
        self.assertIn('return IsNativeMode(mode);', native)

    def test_windows_fullscreen_preserves_real_primary_content(self):
        probe = (TOOLS / 'windows-console-smoke.ps1').read_text(encoding='utf-8')
        fixture = (TOOLS / 'native/windows-console-session.R').read_text(encoding='utf-8')
        readiness = (TOOLS / 'windows-screen-state.ps1').read_text(encoding='utf-8')
        self.assertIn('PRISM_PRIMARY_BUFFER_SENTINEL', fixture)
        self.assertIn('NATIVE_FULLSCREEN_READY', fixture)
        self.assertIn('host must acknowledge the seeded primary screen', fixture)
        self.assertIn('Wait-PrismPrimaryScreen $primaryMarker\n    $session.SendKey(13, 13, 0)', probe)
        self.assertIn('Wait-PrismFullscreen $primaryMarker', probe)
        self.assertIn("Assert-PrismSessionExit $session 'WINDOWS_SESSION_RESTORE_OK' -After $exitOffset\n    Wait-PrismPrimaryScreen $primaryMarker", probe)
        self.assertIn('-not $view.screen.Contains($PrimaryMarker)', readiness)
        self.assertIn('$view.screen.Contains($PrimaryMarker)', readiness)
        self.assertNotIn('$raw.Contains("$esc[?1049h")', probe)

    def test_cursor_reset_precedes_screen_exit_and_capture_drain(self):
        screen = (TOOLS.parent / "R/screen.R").read_text(encoding="utf-8")
        leave = screen.split('screen_leave <- function(screen)', 1)[1].split('invisible(NULL)', 1)[0]
        self.assertIn('cursor = if (.Platform$OS.type == "windows") "" else NULL', leave)
        self.assertLess(leave.index('term_write('), leave.index('term_output_screen(FALSE)'))
        probe = (TOOLS / "windows-console-smoke.ps1").read_text(encoding="utf-8")
        self.assertLess(probe.index('Assert-PrismSessionExit $session'), probe.index('$cursorControls = [regex]::Matches'))
        host = (TOOLS / "native/ConptyHost.cs").read_text(encoding="utf-8")
        finish = host.split('public void FinishOutput()', 1)[1].split('public void Dispose()', 1)[0]
        self.assertLess(finish.index('ClosePseudoConsole(console)'), finish.index('reader.Join(10000)'))

    def test_windows_final_markers_are_checked_after_output_completion(self):
        helper = (TOOLS / 'windows-session-completion.ps1').read_text(encoding='utf-8')
        self.assertLess(helper.index('$Session.WaitForExit('), helper.index('$Session.FinishOutput()'))
        self.assertLess(helper.index('$Session.FinishOutput()'), helper.index('$Session.Snapshot()'))
        self.assertLess(helper.index('$Session.Snapshot()'), helper.index('$text.Contains($Marker)'))
        self.assertIn('$exitCode -ne 0', helper)
        for name, marker in (('windows-launch-smoke.ps1', 'BASE_RETURN_21'),
                             ('windows-console-smoke.ps1', 'WINDOWS_SESSION_RESTORE_OK'),
                             ('windows-conpty-transport.ps1', 'NATIVE_RECORDS_OK')):
            text = (TOOLS / name).read_text(encoding='utf-8')
            self.assertIn('windows-session-completion.ps1', text)
            self.assertIn(f"Assert-PrismSessionExit $session '{marker}'", text)
            self.assertNotRegex(text, rf"Wait-(?:Text|PrismText|Transport) '{marker}'")
        for name in ('check.yaml', 'release.yaml'):
            text = (TOOLS.parent / '.github/workflows' / name).read_text(encoding='utf-8')
            self.assertIn('./tools/test-windows-session-completion.ps1', text)

    def test_intel_resolver_rejects_mismatched_release_or_non_https_binary(self):
        with tempfile.TemporaryDirectory() as directory:
            fixture = Path(directory) / 'resolved.json'
            def resolve(version, url, requested):
                fixture.write_text(json.dumps({'version': version, 'url': url}), encoding='utf-8')
                return subprocess.run([sys.executable, str(TOOLS / 'resolve-macos-intel-r.py'),
                                       str(fixture), requested], capture_output=True, text=True)
            url = 'https://cran.r-project.org/bin/macosx/R-4.5.0-x86_64.pkg'
            result = resolve('4.5.0', url, '4.5.0')
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.splitlines(), ['4.5.0', url])
            self.assertEqual(resolve('4.5.0', url, '4.5').returncode, 0)
            self.assertEqual(resolve('4.5.0', url, 'release').returncode, 0)
            for version, binary, request in [('4.6.2', url, '4.5.0'),
                                             ('4.4.3', url, 'release'),
                                             ('4.5.0', url.replace('https:', 'http:'), 'release'),
                                             ('4.5.0', url + '.zip', 'release')]:
                self.assertNotEqual(resolve(version, binary, request).returncode, 0)

    def test_intel_ci_keeps_exact_release_and_does_not_run_brew_preflight(self):
        for name in ('check.yaml', 'release.yaml'):
            text = (TOOLS.parent / '.github/workflows' / name).read_text(encoding='utf-8')
            self.assertIn("runner.os == 'macOS' && runner.arch == 'ARM64'", text)
            self.assertIn('run: bash tools/prepare-macos-intel-r.sh', text)
            self.assertIn("install-r: ${{ matrix.os != 'macos-15-intel' }}", text)
            self.assertIn('r-version: ${{ steps.intel-r.outputs.version ||', text)
            self.assertIn('PRISM_EXPECTED_R_VERSION: ${{ steps.intel-r.outputs.version }}', text)
            self.assertIn('windows-console-smoke.log', text)
            self.assertIn('windows-launch-smoke.log', text)
            self.assertIn('error-on: \'"warning"\'', text)
        script = (TOOLS / 'prepare-macos-intel-r.sh').read_text(encoding='utf-8')
        self.assertNotIn('brew install', script)
        self.assertIn('rversions/resolve/$requested/mac/x86_64', script)
        self.assertIn('[[ "$actual" == "$version" ]]', script)
        self.assertIn('sudo installer -pkg "$work/R.pkg"', script)


if __name__ == "__main__":
    unittest.main(verbosity=2)
