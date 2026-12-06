import 'package:citadel/core/util/email_typos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fixes common provider typos', () {
    expect(suggestEmailFix('ravi@gmial.com'), 'ravi@gmail.com');
    expect(suggestEmailFix('ravi@gmail.con'), 'ravi@gmail.com');
    expect(suggestEmailFix('Ravi@GMAIL.CO'), 'ravi@gmail.com');
    expect(suggestEmailFix('a@hotmial.com'), 'a@hotmail.com');
    expect(suggestEmailFix('a@outlok.com'), 'a@outlook.com');
    expect(suggestEmailFix('a@yahoo.co.inn'), 'a@yahoo.co.in');
  });
  test('leaves correct and unrelated addresses alone', () {
    expect(suggestEmailFix('a@gmail.com'), isNull);
    expect(suggestEmailFix('a@yahoo.co.in'), isNull);
    expect(suggestEmailFix('me@mycompany.io'), isNull);
    expect(suggestEmailFix('me@university.edu'), isNull);
    expect(suggestEmailFix('not-an-email'), isNull);
    expect(suggestEmailFix('a@'), isNull);
  });
}
