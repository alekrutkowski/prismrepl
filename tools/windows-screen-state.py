"""Replay ConPTY output on the host without reading the client's CONOUT$.

Only test infrastructure. Reuse the POSIX model's incremental UTF-8/VT
parser; extend its screen operations for the differential frames ConPTY
emits. The real output bytes, not a Prism internal variable, drive readiness.
"""
import argparse
import ast
import codecs
import json
from pathlib import Path
import unicodedata

# The POSIX probe is executable, so load just its pure screen class, as the
# other probes already do. This also works on Windows (no termios import).
source = Path(__file__).with_name('pty-fullscreen.py')
node = next(n for n in ast.parse(source.read_text(encoding='utf-8')).body
            if isinstance(n, ast.ClassDef) and n.name == 'Screen')
namespace = {'codecs': codecs, 'unicodedata': unicodedata}
exec(compile(ast.Module(body=[node], type_ignores=[]), str(source), 'exec'), namespace)


class ConptyScreen(namespace['Screen']):
    """Extra CSI operations used by a Windows terminal host, not by Prism."""

    def __init__(self, rows, columns):
        super().__init__(rows, columns)
        self.saved_cursor = (0, 0)
        self.sync_active = False
        self.scroll_top, self.scroll_bottom = 0, rows - 1

    def resize_preserving(self, rows, columns):
        # ConPTY sends differential updates after resizing. Preserve the
        # overlapping portion until the new frame overwrites it.
        old = self.cells
        super().resize(rows, columns)
        for r, line in enumerate(old[:rows]):
            self.cells[r][:min(columns, len(line))] = line[:columns]
        self.scroll_top, self.scroll_bottom = 0, rows - 1

    def newline(self):
        if self.row == self.scroll_bottom:
            self.cells.pop(self.scroll_top)
            self.cells.insert(self.scroll_bottom, [' '] * self.columns)
            if self.alternate:
                self.alternate_scrolls += 1
        else:
            self.row = min(self.rows - 1, self.row + 1)

    def csi(self, parameters, final):
        if parameters.startswith('?'):
            for mode in parameters[1:].split(';'):
                if mode == '2026' and final in ('h', 'l'):
                    self.sync_active = final == 'h'
                super().csi('?' + mode, final)
            return
        values = [int(x) if x.isdigit() else 0 for x in parameters.split(';')]
        first = values[0]
        count = first or 1
        if final == 'd':
            self.row = min(self.rows - 1, count - 1)
        elif final in ('E', 'F'):
            self.row = max(0, min(self.rows - 1, self.row + (count if final == 'E' else -count)))
            self.column = 0
        elif final in ('a', 'e', '`'):
            super().csi(parameters, {'a': 'C', 'e': 'B', '`': 'G'}[final])
        elif final in ('X', 'P', '@'):
            col = min(self.columns - 1, self.column)
            count = min(count, self.columns - col)
            row = self.cells[self.row]
            if final == 'X':
                row[col:col + count] = [' '] * count
            elif final == 'P':
                row[col:] = row[col + count:] + [' '] * count
            else:
                row[col:] = [' '] * count + row[col:self.columns - count]
        elif final == 'K' and first == 1:
            self.cells[self.row][:self.column + 1] = [' '] * min(self.columns, self.column + 1)
        elif final == 'J' and first == 1:
            for row in range(self.row):
                self.cells[row] = [' '] * self.columns
            self.cells[self.row][:self.column + 1] = [' '] * min(self.columns, self.column + 1)
        elif final in ('L', 'M', 'S', 'T'):
            top = self.row if final in ('L', 'M') else self.scroll_top
            bottom = self.scroll_bottom
            if self.scroll_top <= top <= bottom:
                for _ in range(min(count, bottom - top + 1)):
                    if final in ('L', 'T'):
                        self.cells.pop(bottom)
                        self.cells.insert(top, [' '] * self.columns)
                    else:
                        self.cells.pop(top)
                        self.cells.insert(bottom, [' '] * self.columns)
        elif final == 'r':
            top = max(0, count - 1)
            bottom = (values[1] or self.rows) - 1 if len(values) > 1 else self.rows - 1
            if 0 <= top < bottom < self.rows:
                self.scroll_top, self.scroll_bottom = top, bottom
                self.row = self.column = 0
        elif final == 's':
            self.saved_cursor = (self.row, self.column)
        elif final == 'u':
            row, col = self.saved_cursor
            self.row, self.column = min(row, self.rows - 1), min(col, self.columns - 1)
        else:
            super().csi(parameters, final)


def screen_state(data, rows, columns, resize_offset=None, new_rows=None, new_columns=None):
    model = ConptyScreen(rows, columns)
    if resize_offset is not None:
        if not 0 <= resize_offset <= len(data) or not new_rows or not new_columns:
            raise ValueError('Invalid resize checkpoint')
        model.feed(data[:resize_offset])
        model.resize_preserving(new_rows, new_columns)
        model.feed(data[resize_offset:])
    else:
        model.feed(data)
    # Do not accept a partial escape, UTF-8 character or synchronized frame.
    complete = not (model.pending or model.decoder.getstate()[0] or model.sync_active)
    row = ''.join(model.cells[model.row])
    return {'row': row, 'visible': model.cursor_visible, 'complete': complete,
            'alternate': model.alternate, 'screen': model.text(),
            'cursor_row': model.row, 'cursor_column': model.column}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('capture', type=Path)
    parser.add_argument('rows', type=int)
    parser.add_argument('columns', type=int)
    parser.add_argument('--resize', type=int, nargs=3, metavar=('OFFSET', 'ROWS', 'COLUMNS'))
    args = parser.parse_args()
    kwargs = args.resize or [None, None, None]
    # ASCII JSON keeps PowerShell's native command output encoding irrelevant.
    print(json.dumps(screen_state(args.capture.read_bytes(), args.rows, args.columns, *kwargs)))


if __name__ == '__main__':
    main()
