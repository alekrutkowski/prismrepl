"""Verify prompt synchronization against representative native terminal frames.

This standard-library test loads only the pure VT model and wait_prompt
function. It never starts R or opens a terminal.
"""
import ast
import contextlib
import io
import runpy
import termios
from types import SimpleNamespace
import codecs
from pathlib import Path
import unicodedata
import unittest
from pty_support import matches_repl_prompt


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

    def test_windows_workflows_use_explicit_r_executable(self):
        for name in ("check.yaml", "release.yaml"):
            text = (TOOLS.parent / ".github/workflows" / name).read_text(encoding="utf-8")
            # Both Windows installation steps must resolve an application, not
            # PowerShell's built-in case-insensitive alias R -> Invoke-History.
            self.assertIn("Get-Command R.exe -CommandType Application -ErrorAction Stop", text)
            self.assertIn("& $rExecutable CMD INSTALL .", text)
            self.assertNotRegex(text, r"shell: pwsh\n(?:[ ]{8,}[^\n]*\n)*?[ ]+R CMD INSTALL")


if __name__ == "__main__":
    unittest.main(verbosity=2)
