import 'dart:ui' show TextDirection;

import 'package:cinemakom/features/player/subtitle_direction.dart';
import 'package:flutter_test/flutter_test.dart';

const rtl = TextDirection.rtl;
const ltr = TextDirection.ltr;

String srt(List<String> lines) => [
  for (final (i, l) in lines.indexed)
    '${i + 1}\r\n00:00:0$i,000 --> 00:00:0$i,900\r\n$l\r\n',
].join('\r\n');

String ass(List<String> lines) => [
  '[Script Info]\r\nScriptType: v4.00+\r\n\r\n[Events]',
  for (final l in lines) 'Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,$l',
].join('\r\n');

/// The lines are real ones, from Cinemana's files (docs/API.md §3).
void main() {
  group('how a file is written', () {
    test('as it is read, or typed for a left-to-right player', () {
      expect(writtenDirection(srt(['مع السلامة.', 'أين هو؟', 'العشاق.'])), rtl);
      expect(
        writtenDirection(srt(['.عدت', 'أين هو؟', '.أهلاً يا حبيبي'])),
        ltr,
      );
      expect(writtenDirection(srt(['...أيها العميل', 'أجل'])), ltr);
      expect(writtenDirection(srt(['أحاول -', 'توقفوا -'])), ltr);
      expect(writtenDirection(srt(['- أحاول', '- توقفوا'])), rtl);
    });

    test('mixed files go with the most lines', () {
      expect(writtenDirection(srt(['.عدت', 'العشاق.', '.نعم'])), ltr);
      expect(writtenDirection(srt(['.عدت', 'العشاق.', 'نعم.'])), rtl);
    });

    test('nothing to tell: no Arabic, no marks, marks on both sides', () {
      expect(writtenDirection(''), isNull);
      expect(writtenDirection(srt(['Hello.', '- Go.'])), isNull);
      expect(writtenDirection(srt(['مرحبا', 'أين هو؟', '? نعم ?'])), isNull);
    });

    test('markup and lines marked right to left are not votes', () {
      expect(writtenDirection(srt([r'{\an8}<i>.عدت</i>'])), ltr);
      expect(writtenDirection(srt(['\u202Bالعشاق.'])), isNull);
    });

    test('ASS: the text of its events, tags and breaks out of the way', () {
      expect(
        writtenDirection(ass([r'{\c&Hffffff&}لا أملك من الأمر شيء.'])),
        rtl,
      );
      expect(writtenDirection(ass([r'{\i1}.عدت\N.نعم', 'العشاق.'])), ltr);
      expect(writtenDirection('[Script Info]\nDialogue: broken'), isNull);
    });
  });

  group('a line in reading order', () {
    void check(String line, String read, {TextDirection? file}) =>
        expect(inReadingOrder(line, file: file), read, reason: line);

    test('a leading full stop goes to the end, in any file', () {
      for (final file in [null, rtl, ltr]) {
        check('.في الوقت المناسب', 'في الوقت المناسب.', file: file);
        check('!يوكيتشي! يوكيتشي', 'يوكيتشي! يوكيتشي!', file: file);
        check('،كبرى الشركات', 'كبرى الشركات،', file: file);
        check('.لويزيانا، 1973', 'لويزيانا، 1973.', file: file);
        check('.79 حقيبة', '79 حقيبة.', file: file);
        check('.أجل -', '- أجل.', file: file);
        check('- !دبور', '- دبور!', file: file);
      }
    });

    test('a line that ends right is left alone, in any file', () {
      for (final file in [null, rtl, ltr]) {
        for (final line in [
          'مع السلامة.',
          '- هذه كمبوديا.',
          '"أوبرا وينفري"!',
          'ما ذاك؟',
          'يمكن أن تقارن بكِ ..',
          'يا (بافل) تحقق من (اندريه)',
          '\u202B- "أحلام بلبن".',
          '\u202Bكبيراً-',
          '? عقلي مرتاح?',
        ]) {
          check(line, line, file: file);
        }
      }
    });

    test('quotes and brackets follow the words they belong to', () {
      check('."مرحباً، يا "إريكا', 'مرحباً، يا "إريكا".', file: ltr);
      check('.(أحبكِ، يا (ليزا', 'أحبكِ، يا (ليزا).', file: ltr);
      check(',كيلسي) مستقرة الأن)', '(كيلسي) مستقرة الأن,', file: ltr);
      check('«أضــاف السّـيد «نيفيل', 'أضــاف السّـيد «نيفيل»', file: ltr);
      // Already in pairs: only the mark moves.
      check('!"تاكومي"', '"تاكومي"!', file: ltr);
      check('.(جيفري)', '(جيفري).', file: ltr);
      check('.(جيفري) هنا', '(جيفري) هنا.', file: ltr);
    });

    test('what only a left-to-right file means otherwise', () {
      check('كيف كانت (اليونان)؟ -', '- كيف كانت (اليونان)؟', file: ltr);
      check('كيف كانت (اليونان)؟ -', 'كيف كانت (اليونان)؟ -', file: rtl);
      check('...ذلك مُحرج', 'ذلك مُحرج...', file: ltr);
      check('...ذلك مُحرج', '...ذلك مُحرج', file: rtl);
      check('...ذلك مُحرج', '...ذلك مُحرج');
      check('- من أنت؟', '- من أنت؟', file: ltr);
    });

    test('other scripts and empty lines are never touched', () {
      for (final line in ['...and then', '.NET', '- Go.', '', ' ', '...']) {
        check(line, line, file: ltr);
      }
    });
  });
}
