import 'package:flutter_tts/flutter_tts.dart';

import 'navigation_controller.dart';

/// Mowa przez syntezator systemowy.
///
/// Na Androidzie to `android.speech.tts.TextToSpeech`, czyli silnik
/// wbudowany w system — żadnej chmury, żadnego konta, działa bez zasięgu.
class TtsSpeaker implements Speaker {
  TtsSpeaker({FlutterTts? tts, String language = 'pl-PL'})
      : _tts = tts ?? FlutterTts(),
        _language = language;

  final FlutterTts _tts;

  /// Język syntezatora (BCP-47) — z [Phrases.speechLocale], żeby angielskie
  /// zdania nie szły polskim głosem. Zmiana wchodzi przy następnym zdaniu.
  String get language => _language;
  String _language;
  set language(String value) {
    if (value == _language) return;
    _language = value;
    _configured = false;
  }
  bool _configured = false;

  Future<void> _configure() async {
    if (_configured) return;
    await _tts.setLanguage(_language);
    await _tts.setSpeechRate(0.55);
    // Zapowiedź nawigacyjna przerywa muzykę, zamiast się z nią mieszać —
    // w kasku to różnica między „w prawo” a szumem.
    try {
      await _tts.setQueueMode(1);
    } on Object catch (_) {
      // Symulator iOS nie ma kanału flutter_tts — mowa milczy, nawigacja jedzie.
    }
    _configured = true;
  }

  @override
  Future<void> say(String phrase) async {
    try {
      await _configure();
      await _tts.speak(phrase);
    } on Object catch (_) {
      // Symulator bez TTS — nawigacja jedzie dalej bez mowy.
    }
  }

  @override
  Future<void> stop() => _tts.stop();
}
