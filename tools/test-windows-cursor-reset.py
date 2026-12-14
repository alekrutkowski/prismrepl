"""Exercise the C reset producers against the older Windows OSC parser rule.

The production C functions run with small R/OS I/O stubs, not a Windows
console. Hosted ConPTY smoke tests remain the end-to-end gate. The parser
rule is from Microsoft's release-1.18 StateMachine::_EventOscParam:
https://github.com/microsoft/terminal/blob/release-1.18/src/terminal/parser/stateMachine.cpp
BEL in OscParam discards the command; ';' enters OscString, where BEL
dispatches it. Both reset paths must therefore include the empty parameter.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


def definition(source, signature):
    start = source.index(signature)
    return source[start:source.index('\n}', start) + 2]


def legacy_osc_dispatch(data):
    """The two relevant OSC states, with the older ConHost BEL transition."""
    calls = []
    for raw in data.split(b'\x1b]')[1:]:
        raw = raw.split(b'\x07', 1)[0]
        if b';' in raw:
            code, payload = raw.split(b';', 1)
            if code.isdigit():
                calls.append((int(code), payload))
    return calls


STUBS = r'''
#include <assert.h>
#include <errno.h>
#include <limits.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <wchar.h>
typedef struct { int type; const char *text; int flag; } object;
typedef object *SEXP;
enum { STRSXP = 1, LGLSXP = 2, NA_LOGICAL = -1 };
#define R_NilValue NULL
#define NA_STRING NULL
#define TYPEOF(x) ((x)->type)
#define XLENGTH(x) 1
#define STRING_ELT(x, i) ((x)->text)
#define LOGICAL(x) (&(x)->flag)
#define PROTECT(x) (x)
#define UNPROTECT(x) ((void) (x))
#define Rf_translateCharUTF8(x) (x)
static void *R_alloc(size_t count, size_t width) { return calloc(count, width); }
static SEXP Rf_ScalarReal(double x) { static object answer; (void) x; return &answer; }
static void Rf_error(const char *format, ...) {
    va_list ap; va_start(ap, format); vfprintf(stderr, format, ap); va_end(ap); exit(2);
}
typedef unsigned long DWORD;
typedef int HANDLE;
typedef wchar_t WCHAR;
enum { CP_UTF8 = 65001, MB_ERR_INVALID_CHARS = 8, STD_OUTPUT_HANDLE = -11, STDOUT_FILENO = 1 };
typedef struct { int active; char cursor_color[8]; SEXP owner; HANDLE output; } output_state;
typedef struct { HANDLE output; } terminal_state;
static output_state *active_output;
static char capture[1024];
static size_t used;
static int supported_output(void) { return 1; }
static HANDLE GetStdHandle(int kind) { (void) kind; return 1; }
static DWORD GetLastError(void) { return 0; }
static void append(const char *bytes, size_t length) {
    assert(used + length < sizeof(capture)); memcpy(capture + used, bytes, length); used += length;
}
static void write_control(terminal_state *state, const char *bytes) {
    (void) state; append(bytes, strlen(bytes));
}
static int MultiByteToWideChar(int page, DWORD flags, const char *bytes, int length,
                             WCHAR *wide, int count) {
    (void) page; (void) flags; (void) count;
    if (wide) for (int i = 0; i < length; ++i) wide[i] = (unsigned char) bytes[i];
    return length;
}
static int WriteConsoleW(HANDLE output, const WCHAR *wide, DWORD count, DWORD *written, void *unused) {
    (void) output; (void) unused;
    /* Exercise the production loop as well as a single successful write. */
    *written = count > 3 ? 3 : count;
    for (DWORD i = 0; i < *written; ++i) { char byte = (char) wide[i]; append(&byte, 1); }
    return 1;
}
static ssize_t capture_write(int fd, const char *bytes, size_t count) {
    (void) fd; size_t length = count > 3 ? 3 : count; append(bytes, length); return (ssize_t) length;
}
#define write capture_write
'''

DRIVER = r'''
static void report(const char *name) {
    printf("%s:", name);
    for (size_t i = 0; i < used; ++i) printf("%02x", (unsigned char) capture[i]);
    putchar('\n'); used = 0;
}
int main(void) {
    output_state state = {0};
    state.active = 1; active_output = &state;
    reset_cursor_color(&state); report("untouched");
    strcpy(state.cursor_color, "#A1B2C3");
    reset_cursor_color(&state); report("cleanup");
    assert(state.cursor_color[0] == '\0');
    reset_cursor_color(&state); report("repeated");
    object text = {STRSXP, "FRAME", 0}, sync = {LGLSXP, NULL, 0}, empty = {STRSXP, "", 0};
    strcpy(state.cursor_color, "#D4E5F6");
    C_term_write(&text, &sync, &empty); report("buffered");
    assert(state.cursor_color[0] == '\0');
    strcpy(state.cursor_color, "#D4E5F6"); sync.flag = 1;
    C_term_write(&text, &sync, &empty); report("synchronized");
    assert(state.cursor_color[0] == '\0');
    strcpy(state.cursor_color, "#D4E5F6"); state.active = 0;
    reset_cursor_color(&state); report("inactive");
    return 0;
}
'''


class CursorResetTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        compiler = shutil.which('cc') or shutil.which('gcc')
        if not compiler:
            raise RuntimeError('A C compiler is required for the cursor reset regression.')
        source = (ROOT / 'src/terminal.c').read_text(encoding='utf-8')
        reset = re.search(r'static const char cursor_reset_control\[\] =\n.*?\n#endif',
                          source, re.S).group(0)
        fixture = '\n'.join((STUBS, reset,
                             definition(source, 'static void reset_cursor_color('),
                             definition(source, 'SEXP C_term_write('), DRIVER))
        cls.output = {}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / 'fixture.c').write_text(fixture, encoding='utf-8')
            for platform in ('windows', 'posix'):
                binary = path / platform
                flags = ['-D_WIN32'] if platform == 'windows' else []
                subprocess.run([compiler, '-std=c99', *flags, str(path / 'fixture.c'),
                                '-o', str(binary)], check=True, capture_output=True)
                run = subprocess.run([str(binary)], check=True, capture_output=True, text=True)
                cls.output[platform] = {name: bytes.fromhex(value) for name, value in
                                       (line.split(':', 1) for line in run.stdout.splitlines())}

    def test_windows_producers_reach_the_legacy_reset_dispatch(self):
        self.assertEqual(legacy_osc_dispatch(b'\x1b]112\x07'), [])
        for name in ('cleanup', 'buffered', 'synchronized'):
            with self.subTest(path=name):
                self.assertEqual(legacy_osc_dispatch(self.output['windows'][name]), [(112, b'')])

    def test_buffered_reset_and_partial_writes_keep_frame_order(self):
        for platform, control in (('windows', b'\x1b]112;\x07'), ('posix', b'\x1b]112\x07')):
            with self.subTest(platform=platform):
                self.assertEqual(self.output[platform]['cleanup'], control)
                self.assertEqual(self.output[platform]['buffered'], control + b'FRAME')
                self.assertEqual(self.output[platform]['synchronized'],
                                 b'\x1b[?2026h' + control + b'FRAME\x1b[?2026l')

    def test_untouched_inactive_and_already_reset_cursors_are_preserved(self):
        for platform in self.output:
            for name in ('untouched', 'repeated', 'inactive'):
                with self.subTest(platform=platform, path=name):
                    self.assertEqual(self.output[platform][name], b'')


if __name__ == '__main__':
    unittest.main(verbosity=2)
