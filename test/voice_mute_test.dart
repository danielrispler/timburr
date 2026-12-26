import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/platform_recording.dart';

void main() {
  /// What reaches Android's side of the sound: 'mute', 'unmute' and 'beep', in order.
  late List<String> sent;

  TtsSpeech make(WidgetTester tester) {
    sent = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => null);
    messenger.setMockMethodCallHandler(const MethodChannel('timburr/tone'), (c) async {
      sent.add(c.method);
      return null;
    });
    return TtsSpeech();
  }

  /// The voice engine reporting [event].
  Future<void> voice(WidgetTester tester, String event) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter_tts', const StandardMethodCodec().encodeMethodCall(MethodCall(event, true)), (_) {});

  Future<void> countdown(WidgetTester tester, TtsSpeech speech) async {
    for (var i = 0; i < 3; i++) {
      speech.beep();
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets('the music is silent only while the voice speaks', (tester) async {
    make(tester);
    await voice(tester, 'speak.onStart');
    expect(sent, ['mute']);
    await voice(tester, 'speak.onComplete');
    expect(sent, ['mute', 'unmute']);
  });

  testWidgets('the music stays silent through the three beeps and the voice after them', (tester) async {
    final speech = make(tester);
    await countdown(tester, speech);
    expect(sent, ['mute', 'beep', 'mute', 'beep', 'mute', 'beep']);
    await voice(tester, 'speak.onStart');
    await tester.pump(const Duration(seconds: 5));
    expect(sent, isNot(contains('unmute')));
    await voice(tester, 'speak.onComplete');
    expect(sent.last, 'unmute');
  });

  testWidgets('the music comes back when a pause cuts the countdown off', (tester) async {
    final speech = make(tester);
    speech.beep();
    await tester.pump(const Duration(seconds: 3));
    expect(sent, ['mute', 'beep', 'unmute']);
  });

  testWidgets('a voice that ends during the countdown does not bring the music back', (tester) async {
    final speech = make(tester);
    await voice(tester, 'speak.onStart');
    speech.beep();
    await tester.pump(const Duration(seconds: 1));
    await voice(tester, 'speak.onComplete');
    expect(sent, isNot(contains('unmute')));
    await tester.pump(const Duration(seconds: 2));
    expect(sent.last, 'unmute');
  });
}
