import 'package:citadel/features/attachments/attachment_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('splitFileName', () {
    test('splits on the last dot', () {
      expect(splitFileName('report.final.pdf'), ('report.final', '.pdf'));
      expect(splitFileName('photo.JPG'), ('photo', '.JPG'));
    });
    test('no usable extension', () {
      expect(splitFileName('README'), ('README', ''));
      expect(splitFileName('.env'), ('.env', ''), reason: 'leading dot is not an extension');
      expect(splitFileName('trailing.'), ('trailing.', ''));
      expect(splitFileName('notes.thisisnotanextension'), ('notes.thisisnotanextension', ''));
    });
    test('ignores directories', () => expect(splitFileName('/tmp/x/scan.png'), ('scan', '.png')));
  });

  group('renamedFileName', () {
    test('keeps the original extension', () {
      expect(renamedFileName('Passport scan', 'IMG_2041.jpg'), 'Passport scan.jpg');
    });
    test('does not double an extension the user typed', () {
      expect(renamedFileName('Tax return.PDF', 'scan.pdf'), 'Tax return.pdf');
    });
    test('strips path separators and invalid characters', () {
      expect(renamedFileName('../../etc/passwd', 'a.txt'), 'etc passwd.txt');
      expect(renamedFileName('a:b*c?"<d>|e', 'x.png'), 'a b c d e.png');
      expect(renamedFileName('tab\there\nnewline', 'x.txt'), 'tab here newline.txt');
    });
    test('falls back to the original when nothing usable is left', () {
      expect(renamedFileName('   ', 'scan.pdf'), 'scan.pdf');
      expect(renamedFileName('///', 'scan.pdf'), 'scan.pdf');
      expect(renamedFileName('...', 'scan.pdf'), 'scan.pdf');
    });
    test('is length-bounded', () {
      final name = renamedFileName('x' * 500, 'a.pdf');
      expect(name.length, 124);
      expect(name.endsWith('.pdf'), isTrue);
    });
    test('files without an extension stay without one', () {
      expect(renamedFileName('Recovery codes', 'codes'), 'Recovery codes');
    });
  });
}
