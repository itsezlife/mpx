import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/mpx_ui.dart';

const _blue = FileBadgeFamily.blue;
const _green = FileBadgeFamily.green;
const _red = FileBadgeFamily.red;
const _yellow = FileBadgeFamily.yellow;

void main() {
  test('the family and the label of a name', () {
    for (final (name, label, family) in const [
      // Named extensions.
      ('a.doc', 'doc', _blue),
      ('a.docx', 'docx', _blue),
      ('a.txt', 'txt', _blue),
      ('a.psd', 'psd', _blue),
      ('a.xls', 'xls', _green),
      ('a.xlsx', 'xlsx', _green),
      ('a.csv', 'csv', _green),
      ('a.pdf', 'pdf', _red),
      ('a.ppt', 'ppt', _red),
      ('a.pptx', 'pptx', _red),
      ('a.key', 'key', _red),
      ('a.zip', 'zip', _yellow),
      ('a.rar', 'rar', _yellow),
      ('a.ai', 'ai', _yellow),
      ('a.mp3', 'mp3', _yellow),
      ('a.mov', 'mov', _yellow),
      ('a.avi', 'avi', _yellow),
      // Others go by the first character: d, a, b, c.
      ('a.dart', 'dart', _blue),
      ('a.apk', 'apk', _green),
      ('a.bin', 'bin', _red),
      ('a.c', 'c', _yellow),
      // The extension is the last one, not any in the name.
      ('report.pdf.zip', 'zip', _yellow),
      ('my.document.bin', 'bin', _red),
      // Upper case reads as lower case.
      ('SCAN.PDF', 'pdf', _red),
      ('A.BIN', 'bin', _red),
      // Longer than four is cut in the label only.
      ('a.torrent', 'torr', _blue),
      ('a.жпегжпег', 'жпег', _red),
      // No extension: the name's first character, no label.
      ('Makefile', '', _green),
      ('archive.', '', _green),
      ('.bashrc', '', _red),
      ('Mr. Brown letter', '', _green),
      ('', '', _blue),
    ]) {
      expect(FileBadgeFamily.ofName(name), family, reason: name);
      expect(FileBadge.labelOf(name), label, reason: name);
    }
  });
}
