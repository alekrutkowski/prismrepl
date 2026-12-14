"""Offline fixtures for ConPTY output replay; no Windows or R required."""
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('windows_screen', TOOLS / 'windows-screen-state.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
state = module.screen_state
ESC = b'\x1b'


class ConptyScreenTests(unittest.TestCase):
    def test_native_roundtrip_prompt(self):
        data = b'NATIVE_RECORDS_READY\r\n [42] r> '
        view = state(data, 24, 100)
        self.assertEqual(view['row'].strip(), '[42] r>')
        self.assertTrue(view['complete'] and view['visible'])

    def test_differential_frame_preserves_prompt_and_clears_draft(self):
        data = (ESC + b'[?1049h' + ESC + b'[4;1H [1] r> this_must_not_run(' +
                ESC + b'[4;9H' + ESC + b'[K' + ESC + b'[?25h')
        view = state(data, 8, 40)
        self.assertEqual(view['row'].strip(), '[1] r>')
        self.assertTrue(view['alternate'])
        self.assertNotIn('this_must_not_run(', view['screen'])

    def test_diff_updates_and_sidebar(self):
        data = (ESC + b'[?1049h' + ESC + b'[5;1H [2] r> /import' +
                ESC + b'[30G' + '│'.encode() + b' FILES' + ESC + b'[5;16H')
        view = state(data, 10, 50)
        self.assertEqual(view['row'].split('│')[0].strip(), '[2] r> /import')
        self.assertEqual(view['cursor_row'], 4)

    def test_erase_characters_and_cursor_movement(self):
        data = (ESC + b'[2;1H [3] r> xyzzz' + ESC + b'[3D' + ESC + b'[3X' +
                ESC + b'[2D' + ESC + b'[2P' + ESC + b'[?25h')
        self.assertEqual(state(data, 5, 40)['row'].strip(), '[3] r>')

    def test_restored_prompt_with_forwarded_alternate_exit(self):
        data = b'> ' + ESC + b'[?1049h' + ESC + b'[4;1H [2] r> :quit' + ESC + b'[?1049l'
        self.assertEqual(state(data, 10, 40)['row'].strip(), '>')
        self.assertFalse(state(data, 10, 40)['alternate'])

    def test_restored_prompt_when_conpty_redraws_primary_buffer(self):
        data = (ESC + b'[?1049h' + ESC + b'[4;1H [2] r> :quit' + ESC +
                b'[2J' + ESC + b'[1;1HPrism launcher\r\n> 0\r\n[1] 0\r\n> ')
        # On the observed x86-64 runner the buffer is redrawn without the
        # exact alternate-buffer reset in the captured output.
        view = state(data, 10, 40)
        self.assertEqual(view['row'].strip(), '>')
        self.assertTrue(view['complete'] and view['visible'])

    def test_primary_marker_is_hidden_and_restored_with_buffer_switches(self):
        marker = b'PRISM_PRIMARY_BUFFER_SENTINEL'
        seed = ESC + b'[2J' + ESC + b'[H' + marker + b'\r\nNATIVE_FULLSCREEN_READY\r\n'
        fullscreen = (ESC + b'[2J' + ESC + b'[HPRISM REPL' +
                      ESC + b'[5;1H [1] r> ' + ESC + b'[?25h')
        self.assertIn(marker.decode(), state(seed, 10, 60)['screen'])
        view = state(seed + ESC + b'[?1049h' + fullscreen, 10, 60)
        self.assertIn('PRISM REPL', view['screen'])
        self.assertNotIn(marker.decode(), view['screen'])
        returned = state(seed + ESC + b'[?1049h' + fullscreen + ESC + b'[?1049l', 10, 60)
        self.assertIn(marker.decode(), returned['screen'])
        self.assertNotIn('PRISM REPL', returned['screen'])

    def test_primary_marker_is_hidden_and_restored_with_conpty_redraws(self):
        marker = b'PRISM_PRIMARY_BUFFER_SENTINEL'
        seed = ESC + b'[2J' + ESC + b'[H' + marker + b'\r\nNATIVE_FULLSCREEN_READY\r\n'
        fullscreen = (ESC + b'[2J' + ESC + b'[HPRISM REPL' +
                      ESC + b'[5;1H [1] r> ' + ESC + b'[?25h')
        # Older ConPTY can send rendered screen changes without either
        # literal DECSET/DECRST. The preserved primary content is the proof.
        view = state(seed + fullscreen, 10, 60)
        self.assertIn('PRISM REPL', view['screen'])
        self.assertNotIn(marker.decode(), view['screen'])
        returned = state(seed + fullscreen + seed + b'WINDOWS_SESSION_RESTORE_OK', 10, 60)
        self.assertIn(marker.decode(), returned['screen'])
        self.assertNotIn('PRISM REPL', returned['screen'])
        self.assertTrue(returned['complete'] and returned['visible'])

    def test_exit_message_alone_does_not_restore_primary_screen(self):
        seed = ESC + b'[HPRISM_PRIMARY_BUFFER_SENTINEL\r\n'
        overwritten = ESC + b'[2J' + ESC + b'[HPRISM REPL' + ESC + b'[5;1H [1] r> '
        # A check of the success text in the accumulated transcript would
        # falsely pass if Prism painted over the original primary buffer.
        broken = state(seed + overwritten + b'WINDOWS_SESSION_RESTORE_OK', 10, 60)
        self.assertNotIn('PRISM_PRIMARY_BUFFER_SENTINEL', broken['screen'])
        self.assertIn('PRISM REPL', broken['screen'])

    def test_cursor_reset_accepts_empty_osc_payload_and_both_terminators(self):
        # Older Windows OSC parsers require the separator before BEL. The
        # host replay must recognize its reset semantics, including chunks.
        for reset in (b'112', b'112;'):
            for terminator in (b'\x07', ESC + b'\\'):
                model = module.ConptyScreen(5, 40)
                model.feed(ESC + b']12;#D4E5F6\x07')
                self.assertEqual(model.cursor_color, '#D4E5F6')
                model.feed(ESC + b']' + reset)
                self.assertEqual(model.cursor_color, '#D4E5F6')
                model.feed(terminator)
                self.assertEqual(model.cursor_color, 'profile')

    def test_fragmented_utf8_escape_and_hidden_cursor_are_not_ready(self):
        data = ESC + b'[2;1H [2] r> '
        for suffix in (ESC + b'[?25', b'\xe6\xbc', ESC + b'[?2026h' + b'partial'):
            self.assertFalse(state(data + suffix, 5, 40)['complete'])
        self.assertFalse(state(data + ESC + b'[?25l', 5, 40)['visible'])
        self.assertTrue(state(data + ESC + b'[?25l' + ESC + b'[?25h', 5, 40)['visible'])

    def test_resize_preserves_cells_and_replays_new_geometry(self):
        old = ESC + b'[?1049h' + ESC + b'[5;1H [7] r> '
        new = ESC + b'[2J' + ESC + b'[3;1H [8] r> '
        self.assertEqual(state(old + new, 8, 100, len(old), 6, 90)['row'].strip(), '[8] r>')
        self.assertEqual(state(old, 8, 100, len(old), 6, 90)['row'].strip(), '[7] r>')
        with self.assertRaises(ValueError):
            state(old, 8, 100, len(old) + 1, 6, 90)

    def test_cli_reads_raw_bytes_and_returns_ascii_json(self):
        with tempfile.TemporaryDirectory() as path:
            capture = Path(path) / 'screen.bin'
            capture.write_bytes(ESC + b'[2;1H [1] r> ' + '漢'.encode())
            out = subprocess.run([sys.executable, str(TOOLS / 'windows-screen-state.py'),
                                  str(capture), '5', '40'], capture_output=True, check=True)
            self.assertEqual(json.loads(out.stdout.decode('ascii'))['row'].strip(), '[1] r> 漢')


if __name__ == '__main__':
    unittest.main(verbosity=2)
