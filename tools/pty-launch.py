#!/usr/bin/env python3
"""Exercise the explicit deferred startup wrapper in a real POSIX terminal.

The fixture checks the user's profile, a workspace-restored .First function,
standard unqualified utils/stats functions, the no-restore option, and the
return to the ordinary R prompt. No package is downloaded or installed here.
"""
import fcntl
import os
from pathlib import Path
import pty
import re
import select
import struct
import subprocess
import tempfile
import termios
import time

ESC = b"\x1b"
CSI = re.compile(rb"\x1b\[[0-?]*[ -/]*[@-~]")
OSC = re.compile(rb"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)")
ROOT = Path(__file__).resolve().parents[1]
R = os.environ.get("PRISM_R", "R")


def clean(data):
    return CSI.sub(b"", OSC.sub(b"", bytes(data))).replace(b"\r", b"")


def fixture(directory):
    (directory / ".Rprofile").write_text(
        'profile_probe <- 21L\n'
        '.First <- function() assign("first_probe", 100L, envir=globalenv())\n',
        encoding="utf-8",
    )
    subprocess.run([R, "--vanilla", "--slave", "-e",
        'restored_probe <- 22L; .First <- function() '
        'assign("first_probe", 23L, envir=globalenv()); '
        'save(restored_probe, .First, file=".RData")'], cwd=directory,
        check=True, timeout=30)


def exercise(directory, restore):
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 120, 0, 0))
    environment = dict(os.environ, TERM="xterm-256color", COLORTERM="truecolor",
        R_PROFILE_USER=str(ROOT / "inst" / "launch" / "prismr.R"),
        PRISMREPL_PREVIOUS_PROFILE="", R_DEFAULT_PACKAGES="", R_TESTS="",
        PRISMREPL_CONFIG_FILE=str(directory / "preferences.dcf"),
        PRISMREPL_COMMANDS_FILE=str(directory / "commands.rds"))
    environment.pop("NO_COLOR", None)
    args = [R, "--quiet", "--no-save", "--no-environ", "--no-site-file"]
    if not restore:
        args.append("--no-restore")
    process = subprocess.Popen(args, cwd=directory, env=environment,
        stdin=slave, stdout=slave, stderr=slave, close_fds=True)
    raw = bytearray()

    def collect():
        ready, _, _ = select.select([master], [], [], 0.05)
        if ready:
            try:
                raw.extend(os.read(master, 65536))
            except OSError:
                pass

    def wait(predicate, label):
        deadline = time.monotonic() + 40
        while time.monotonic() < deadline:
            collect()
            if predicate():
                return
            if process.poll() is not None:
                break
        raise AssertionError(f"Missing {label}:\n{clean(raw)[-12000:].decode('utf-8', 'replace')}")

    def editor_ready(after=0):
        opened = raw.rfind(ESC + b"[?2004h")
        closed = raw.rfind(ESC + b"[?2004l")
        return (opened >= after and opened > closed and
                b"r> " in clean(raw) and
                not termios.tcgetattr(slave)[3] & (termios.ICANON | termios.ECHO))

    def submit(code):
        os.write(master, ESC + b"[200~" + code.encode("utf-8") + ESC + b"[201~")
        time.sleep(0.1)
        os.write(master, b"\r")

    try:
        wait(lambda: editor_ready(), "automatic Prism editor")
        offset = len(raw)
        submit('cat(paste("LAUNCH", profile_probe, get0("restored_probe", ifnotfound=0L), '
               'first_probe, is.function(install.packages), is.function(lm), sep="_"), "\\n")')
        expected = b"LAUNCH_21_22_23_TRUE_TRUE" if restore else b"LAUNCH_21_0_100_TRUE_TRUE"
        wait(lambda: expected in clean(raw[offset:]), "completed R startup")
        wait(lambda: editor_ready(offset), "returned Prism editor")
        offset = len(raw)
        submit(":quit")
        wait(lambda: ESC + b"[?1049l" in raw[offset:], "alternate-screen exit")
        # The base prompt may have been printed before the idle callback. Send
        # an ordinary expression after screen restoration, not another Prism call.
        time.sleep(0.15)
        os.write(master, b'cat(paste0("BASE_RETURN_", profile_probe, "\\n")); q("no")\n')
        wait(lambda: b"BASE_RETURN_21" in clean(raw[offset:]), "ordinary R evaluation")
        process.wait(timeout=10)
        assert process.returncode == 0
        print(f"PASS: deferred startup, restored={restore}, ordinary R return")
    finally:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        os.close(master)
        os.close(slave)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="prism launcher ") as path:
        directory = Path(path)
        fixture(directory)
        exercise(directory, True)
        exercise(directory, False)
