"""Shared state snapshots for the POSIX integration harnesses."""
import fcntl
import re
import struct
import sys
import termios


def terminal_snapshot(fd):
    """Return complete termios attributes after Darwin resolves pending input.

    XNU sets PENDIN when TCSANOW restores canonical input. FIONREAD resolves
    that transient state through ttnread()/ttypend(), without reading or
    flushing input. Query before both snapshots; never mask flags or replace
    the full equality check. Other operating systems retain direct snapshots.

    Primary source: apple-oss-distributions/xnu, bsd/kern/tty.c, FIONREAD,
    ttioctl_locked, ttnread, and ttypend; bsd/sys/termios.h defines PENDIN.
    https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/tty.c
    """
    if sys.platform == "darwin":
        fcntl.ioctl(fd, termios.FIONREAD, struct.pack("i", 0))
    return termios.tcgetattr(fd)


def matches_repl_prompt(line, staged=""):
    """Match one complete numbered prompt, not an earlier or partial draft."""
    return re.fullmatch(r"\[[1-9][0-9]*\] " + re.escape(("r> " + staged).rstrip()),
                        line.strip()) is not None


def fullscreen_editor_ready(model, raw, fd, staged_prefix=None):
    """Recognize an editable draft, not a parent frame painted during close.

    On POSIX, input typed before the native handle reopens can be translated
    from CR to LF by canonical tty input. In the native editor LF means
    newline rather than submit. Check both the actual tty mode and the
    bracketed-paste lifetime before sending any text or Enter.
    """
    if (not model.cursor_visible or not model.alternate or
            not model.text().splitlines()[0].lstrip().startswith("PRISM REPL") or
            raw.rfind(b"\x1b[?2004h") <= raw.rfind(b"\x1b[?2004l")):
        return False
    if termios.tcgetattr(fd)[3] & (termios.ICANON | termios.ECHO):
        return False
    # The sidebar occupies the right side of the same physical terminal row.
    current = "".join(model.cells[model.row]).split("│", 1)[0].strip()
    if staged_prefix is None:
        return matches_repl_prompt(current)
    # The cursor may be on a wrapped row. Locate the nearest preceding prompt
    # within the editor, never a numbered command in the transcript.
    for row in reversed(model.cells[:model.row + 1]):
        line = "".join(row).split("│", 1)[0].strip()
        found = re.match(r"\[[1-9][0-9]*\] r> ?(.*)$", line)
        if found:
            return found.group(1).startswith(staged_prefix)
        if line.startswith("R  edit") or line.startswith("R edit") or "─" in line:
            break
    return False


def isolated_clipboard(directory, environment):
    """Supply a deterministic local clipboard provider, never the desktop."""
    import os
    helpers = directory / "bin"
    helpers.mkdir()
    clipboard = directory / "clipboard.txt"
    helper = (
        "#!/usr/bin/env python3\n"
        "import os, sys\nfrom pathlib import Path\n"
        'path = Path(os.environ["PRISM_TEST_CLIPBOARD_FILE"])\n'
        'if Path(sys.argv[0]).name == "wl-copy":\n'
        "    path.write_bytes(sys.stdin.buffer.read())\n"
        "else:\n"
        '    sys.stdout.buffer.write(path.read_bytes() if path.exists() else b"")\n'
    )
    for name in ("wl-copy", "wl-paste"):
        target = helpers / name
        target.write_text(helper, encoding="utf-8")
        target.chmod(0o755)
    environment.update(WAYLAND_DISPLAY="prism-test-clipboard", DISPLAY="",
                       PRISM_TEST_CLIPBOARD_FILE=str(clipboard),
                       PATH=str(helpers) + os.pathsep + environment.get("PATH", ""))
    return clipboard


def wait_process_exit(process, timeout, pump=None):
    """Reap a child using nonblocking waitpid (Popen.poll), not timed wait.

    On Darwin, a timed Popen.wait can use a kqueue process notification;
    the 2026-12-11 CI log shows that path timing out after R had completed
    the restoration checkpoint. Poll also drains terminal output while R
    exits, so an output-producing child cannot block on a full PTY.
    """
    import subprocess
    import time
    deadline = time.monotonic() + timeout
    while True:
        status = process.poll()
        if status is not None:
            if pump is not None:
                pump(0.05)
            return status
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise subprocess.TimeoutExpired(process.args, timeout)
        interval = min(0.05, remaining)
        if pump is None:
            time.sleep(interval)
        else:
            pump(interval)
            # PTY EOF can return immediately while the child is still exiting.
            time.sleep(min(0.005, interval))


def terminate_process_group(process):
    """Terminate a private PTY session, including any foreground children.

    A group can disappear between poll and killpg. Ignore that race only
    after reaping the leader; an actual failure to stop a live group remains
    an error. Never use a PID after the leader has already been reaped.
    """
    import os
    import signal
    import subprocess
    if process.poll() is not None:
        return
    for sig, timeout in ((signal.SIGTERM, 3), (signal.SIGKILL, 5)):
        if process.poll() is not None:
            return
        try:
            os.killpg(process.pid, sig)
        except (ProcessLookupError, PermissionError):
            # macOS can return EPERM when the controlling session vanishes.
            # A real permission failure on a live child must not be hidden.
            wait_process_exit(process, 0.5)
            return
        try:
            wait_process_exit(process, timeout)
            return
        except subprocess.TimeoutExpired:
            if sig == signal.SIGKILL:
                raise
