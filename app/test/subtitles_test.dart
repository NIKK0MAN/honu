import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/playback/subtitles.dart';

void main() {
  test('reads WebVTT and SRT cues, italics and tags', () {
    final vtt = parseCues('''WEBVTT

00:00:40.416 --> 00:00:41.584
<i>A face...</i>

2
00:01:06,233 --> 00:01:08,569
Two &amp; <b>lines</b>
of text

01:02:03.000 --> 01:02:04.500 line:90%
Hour cue''');
    expect(vtt.length, 3);
    expect(vtt[0].text, 'A face...');
    expect(vtt[0].italic, isTrue);
    expect(vtt[1].text, 'Two & lines\nof text');
    expect(
      vtt[1].start,
      const Duration(minutes: 1, seconds: 6, milliseconds: 233),
    );
    expect(vtt[2].start, const Duration(hours: 1, minutes: 2, seconds: 3));
    expect(cuesAt(vtt, const Duration(seconds: 41)).single.text, 'A face...');
    expect(cuesAt(vtt, const Duration(seconds: 42)), isEmpty);
    expect(
      cuesAt(vtt, const Duration(minutes: 1, seconds: 7)).single.italic,
      isFalse,
    );
  });

  test('a caption\'s speaker arrows go, or become dashes for two', () {
    final cues = parseCues('''1
00:00:01,000 --> 00:00:02,000
&gt;&gt; Ada: IS IT SERIOUS?

2
00:00:03,000 --> 00:00:04,000
>> NO.
>> YES >> NO.''');
    expect(cues.map((c) => c.text), [
      'Ada: IS IT SERIOUS?',
      '- NO.\n- YES >> NO.',
    ]);
  });

  test('a subtitle file made to be slow isn\'t', () {
    final took = Stopwatch()..start();
    for (final bad in ['<', r'{\', '1', '&gt;']) {
      parseCues('00:00:01,000 --> 00:00:02,000\n${bad * 200000}');
      parseCues('${bad * 200000} --> 00:00:02,000\nHello');
    }
    expect(took.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
