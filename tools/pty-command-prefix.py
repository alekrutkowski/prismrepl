"""Exercise saved command prefixes in real fullscreen, inline and basic REPLs.

Run after installing prismrepl, with PRISM_R selecting R and R_LIBS selecting
its library. Only Python's standard library is needed. Every layout owns a
private settings file and custom registry. Separate R processes save the
initial preference and verify the final preference after the terminal exits.
"""
import ast
import codecs
import fcntl
import os
from pathlib import Path
import pty
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import termios
import time
import unicodedata

from pty_support import matches_repl_prompt, terminal_snapshot


source = Path(__file__).with_name("pty-fullscreen.py")
model_ast = next(node for node in ast.parse(source.read_text(encoding="utf-8")).body
                 if isinstance(node, ast.ClassDef) and node.name == "Screen")
namespace = {"codecs": codecs, "unicodedata": unicodedata}
exec(compile(ast.Module(body=[model_ast], type_ignores=[]), str(source), "exec"), namespace)
Screen = namespace["Screen"]

if os.name != "posix":
    raise SystemExit("This integration test requires a POSIX pseudo-terminal.")


SETUP = r'''
invisible(prismrepl::repl_settings(theme="black", command_prefix="/"))
prismrepl::repl_add_command("prefix-echo", function(text) {
  cat("PREFIX_VALUE=<", text, ">\n", sep="")
  invisible(text)
}, alias="zx", description="Literal prefix fixture")
stopifnot(identical(prismrepl::repl_config()$command_prefix,"/"))
cat("PREFIX_SETUP_OK\n")
'''

VERIFY = r'''
stopifnot(identical(prismrepl::repl_config()$command_prefix,","),
  identical(prismrepl::repl_custom_commands()$name,"prefix-echo"))
cat("PREFIX_RESTART_OK\n")
'''


def run_script(executable, environment, directory, name, code, marker):
    script = directory / name
    script.write_text(code, encoding="utf-8")
    result = subprocess.run([executable, "--vanilla", "--slave", "-f", str(script)],
                            env=environment, cwd=directory, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
    assert result.returncode == 0 and marker in result.stdout, result.stdout


def exercise(directory, layout):
    directory.mkdir()
    environment = dict(os.environ, TERM="dumb" if layout == "basic" else "xterm-256color",
                       COLORTERM="truecolor",
                       PRISMREPL_CONFIG_FILE=str(directory / "preferences.dcf"),
                       PRISMREPL_COMMANDS_FILE=str(directory / "commands.rds"))
    environment.pop("NO_COLOR", None)
    executable = os.environ.get("PRISM_R", "R")
    executable = shutil.which(executable) or str(Path(executable).resolve())
    run_script(executable, environment, directory, "setup.R", SETUP, "PREFIX_SETUP_OK")

    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 32, 132, 0, 0))
    original_modes = terminal_snapshot(slave)
    model = Screen(32, 132)
    raw = bytearray()
    process = subprocess.Popen([executable, "--vanilla", "--quiet", "--interactive"],
                               stdin=slave, stdout=slave, stderr=slave,
                               env=environment, cwd=directory, close_fds=True)

    def collect(seconds=0.05):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            ready, _, _ = select.select([master], [], [], max(0, deadline - time.monotonic()))
            if not ready:
                break
            try:
                chunk = os.read(master, 65536)
            except OSError:
                break
            if not chunk:
                break
            raw.extend(chunk)
            model.feed(chunk)

    def wait_until(check, description, timeout=25):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            collect()
            if check():
                return
            if process.poll() is not None:
                break
        raise AssertionError(f"{layout}: missing {description}\n{model.text()}")

    def wait_for(marker, after=None):
        if after is None:
            wait_until(lambda: marker in model.text(), repr(marker))
        else:
            wait_until(lambda: marker in raw[after:].decode("utf-8", "replace"), repr(marker))

    def send(text):
        os.write(master, text.encode("utf-8"))

    def ready_editor(staged="", after=0):
        if layout == "basic":
            wait_until(lambda: raw.rfind(b"r> ") >= after, "a basic prompt")
            return

        def ready():
            opened = raw.rfind(b"\x1b[?2004h")
            closed = raw.rfind(b"\x1b[?2004l")
            flags = termios.tcgetattr(slave)[3]
            # Ignore the sidebar to the right of the editable input. The
            # terminal cursor sits immediately after the staged command.
            current = "".join(model.cells[model.row][:model.column]).strip()
            return (opened >= after and opened > closed and model.cursor_visible and
                    not flags & (termios.ICANON | termios.ECHO) and
                    matches_repl_prompt(current, staged))
        wait_until(ready, f"an editable prompt {staged!r}")

    def paste(text):
        send("\x1b[200~" + text + "\x1b[201~")
        collect()

    def expression(text):
        ready_editor()
        after = len(raw)
        if layout == "basic":
            send(text + "\n")
        else:
            paste(text)
            send("\r")
        return after

    def submit(text):
        after = expression(text)
        ready_editor(after=after)
        return after

    def verify(assertion, marker):
        after = submit(assertion + ';cat(paste0("CHECK_","' + marker + '\\n"))')
        # Markers are split in submitted R source, so the complete marker can
        # only come from successful evaluation, including in basic-mode echo.
        wait_for("CHECK_" + marker, after)

    try:
        wait_for(">")
        mode = "basic" if layout == "basic" else "terminal"
        ui = "fullscreen" if layout == "fullscreen" else "inline"
        color = "TRUE" if layout == "fullscreen" else "FALSE"
        sidebar = "TRUE" if layout == "fullscreen" else "FALSE"
        bootstrap = (
            'fixture <- new.env(parent=baseenv());'
            f'cfg <- prismrepl::repl_config(ui="{ui}",color={color},color_depth=16777216L,'
            f'history_file=NULL,persist=TRUE,sidebar={sidebar},status=character(),hyperlinks=FALSE);'
            'stopifnot(identical(cfg$command_prefix,"/"));'
            f'result <- prismrepl::repl(envir=fixture,mode="{mode}",config=cfg);'
            'stopifnot(all(c("/zx first  value",",zx after change",":zx colon fallback") %in% result$history),'
            'is.null(result$last_error),'
            'identical(prismrepl::repl_settings()$command_prefix,","));'
            'cat(paste0("PREFIX_","PTY_DONE\\n"));q("no")'
        )
        send(bootstrap + "\n")
        ready_editor()
        if layout == "fullscreen":
            for hint in ("/help commands  /keys shortcuts  /quit return to R",
                         "/objects", "/packages", "/files"):
                wait_for(hint)
        # Bare /im must work as the very first submission, without a desktop
        # clipboard read. Use real text files with non-syntactic basenames.
        first = directory / "2026 first data.txt"
        second = directory / "second-file.txt"
        first.write_text("first\n", encoding="utf-8")
        second.write_text("second\n", encoding="utf-8")
        after_import = expression("/im")
        if layout == "basic":
            wait_for("Blank line imports", after_import)
            ready_editor(after=after_import)
            send(f'"{first}"\n"{second}"\n\n')
            wait_for("[3] r> ", after_import)
        else:
            ready_editor("/import", after=after_import)
            paste(f'"{first}"\n"{second}"')
            send("\r")
        ready_editor(after=after_import)
        verify('stopifnot(identical(`2026 first data.txt`,"first"),'
               'identical(`second-file.txt`,"second"))', "FIRST_IMPORT")
        if layout == "fullscreen":
            # The welcome hint is already checked at startup. Import output
            # can scroll it out of view, especially with long temporary paths.
            # Check the persistent status row instead, not transcript history.
            def status_prefix(prefix):
                return any(line.strip().startswith(
                    "Ready  |  local R process  |  " + prefix +
                    "status configures session information")
                    for line in model.text().splitlines())

            wait_until(lambda: status_prefix("/"), "slash status hint")
            submit("/prefix colon")
            wait_until(lambda: status_prefix(":"), "colon status hint")
            assert not status_prefix("/"), model.text()
            submit(":prefix /")
            wait_until(lambda: status_prefix("/"), "restored slash status hint")
            assert not status_prefix(":"), model.text()

        submit("/zx first  value")
        wait_for("PREFIX_VALUE=<first  value>")
        verify('stopifnot(identical(.Last.value,"first  value"))', "INITIAL")

        # All recognized prefixes invoke the same saved definition. Delimiters
        # in literal arguments must not make a command wait for more R input.
        for prefix, word in ((":", "colon fallback"), (";", "semicolon"),
                             (",", "comma"), ("@", "at"), ("$", "dollar")):
            submit(prefix + "zx " + word)
            wait_for("PREFIX_VALUE=<" + word + ">")
        if layout != "basic":
            ready_editor()
            send("/zx typed (")
            ready_editor("/zx typed (")
            send("\r")
            wait_for("PREFIX_VALUE=<typed (>")
            ready_editor()

            paste("/prefix-ec")
            send("\t")
            ready_editor("/prefix-echo")
            send(" completed\r")
            wait_for("PREFIX_VALUE=<completed>")
            ready_editor()

        # Valid R starts and interior operators retain their R interpretation.
        submit("+2")
        verify('stopifnot(identical(.Last.value,2))', "UNARY_PLUS")
        submit("!FALSE")
        verify('stopifnot(isTRUE(.Last.value))', "NEGATION")
        submit('"/help"')
        verify('stopifnot(identical(.Last.value,"/help"))', "QUOTED_SLASH")
        submit("\\(x) x / 2")
        verify('stopifnot(is.function(.Last.value),identical(.Last.value(8),4))', "LAMBDA_DIVISION")
        submit("list(value=9)$value / 3")
        verify('stopifnot(identical(.Last.value,3))', "DOLLAR_DIVISION")

        if layout == "fullscreen":
            before_palette = len(raw)
            expression("/commands literal fixture")
            wait_for("Command palette")
            wait_for("/prefix-echo")
            wait_for("(/zx)")
            send("\r")
            ready_editor("/prefix-echo")
            assert b"PREFIX_VALUE" not in raw[before_palette:], "Palette selection executed a command"
            send(" palette argument\r")
            wait_for("PREFIX_VALUE=<palette argument>")
            ready_editor()

            # Local '/' search remains local when slash is the command prefix.
            expression("?base::mean")
            wait_for("Help: base::mean")
            send("/arithmetic\r")
            wait_for("Match 1/")
            send("q")
            ready_editor()

            original_preferences = (directory / "preferences.dcf").read_bytes()
            expression("/prefix")
            wait_for("Command prefix")
            send("\x1b[B")
            collect(0.1)
            send("\x1b")
            ready_editor()
            assert (directory / "preferences.dcf").read_bytes() == original_preferences

            expression("/prefix")
            wait_for("Command prefix")
            send("/comma\r")
            wait_until(lambda: "Match " in model.text().splitlines()[-2] and
                       "Search:" not in model.text().splitlines()[-1],
                       "finished prefix-menu search")
            send("\r")
            ready_editor()
            for hint in (",objects", ",packages", ",files"):
                wait_for(hint)

            # The canonical colon still opens a palette whose staged text now
            # follows the saved comma preference.
            expression(":commands literal fixture")
            wait_for("Command palette")
            wait_for(",prefix-echo")
            wait_for("(,zx)")
            send("\r")
            ready_editor(",prefix-echo")
            send(" comma palette\r")
            wait_for("PREFIX_VALUE=<comma palette>")
            ready_editor()
        else:
            submit("/prefix comma")

        submit(",zx after change")
        wait_for("PREFIX_VALUE=<after change>")
        submit("/zx first  value")
        wait_for("PREFIX_VALUE=<first  value>")
        verify('stopifnot(identical(.Last.value,"first  value"))', "OLD_PREFIX")
        expression(",quit")
        wait_until(lambda: "PREFIX_PTY_DONE" in model.text().splitlines(), "successful final R assertions")
        process.wait(timeout=10)
        assert process.returncode == 0, process.returncode
        assert terminal_snapshot(slave) == original_modes
        expected_screens = 1 if layout == "fullscreen" else 0
        assert model.enters == model.leaves == expected_screens
        assert model.alternate_scrolls == 0
        assert not model.bad_cursor, model.bad_cursor
        run_script(executable, environment, directory, "verify.R", VERIFY, "PREFIX_RESTART_OK")
        print(f"PASS: {layout}: saved prefix restart, six prefixes, ordinary R, custom commands, history and terminal restoration.")
    except BaseException:
        sys.stderr.write(model.text() + "\n")
        raise
    finally:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        if os.environ.get("PRISM_PTY_ANSI"):
            Path(os.environ["PRISM_PTY_ANSI"] + "." + layout).write_bytes(raw)
        os.close(master)
        os.close(slave)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="prism-prefix-") as temporary:
        for mode in ("fullscreen", "inline", "basic"):
            exercise(Path(temporary) / mode, mode)
