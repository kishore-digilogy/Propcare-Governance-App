import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

abstract class VoiceInputService {
  bool get isListening;

  Future<bool> startListening({
    required ValueChanged<String> onResult,
    ValueChanged<String>? onError,
    VoidCallback? onDone,
  });

  Future<void> stopListening();
}

/// Native Speech-to-Text bridge using Android `SpeechRecognizer` and iOS `SFSpeechRecognizer`.
class NativeVoiceInputService implements VoiceInputService {
  static const MethodChannel _channel = MethodChannel('propcare/speech');

  bool _isListening = false;
  bool _handlerRegistered = false;
  ValueChanged<String>? _onResult;
  ValueChanged<String>? _onError;
  VoidCallback? _onDone;

  @override
  bool get isListening => _isListening;

  void _ensureHandler() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onPartialResult':
        case 'onFinalResult':
          final text = (call.arguments ?? '').toString().trim();
          if (text.isNotEmpty) {
            _onResult?.call(text);
          }
          if (call.method == 'onFinalResult') {
            _isListening = false;
            _onDone?.call();
          }
          break;
        case 'onDone':
          _isListening = false;
          _onDone?.call();
          break;
        case 'onError':
          _isListening = false;
          final err = (call.arguments ?? 'Voice input failed').toString();
          _onError?.call(err);
          _onDone?.call();
          break;
      }
    });
  }

  @override
  Future<bool> startListening({
    required ValueChanged<String> onResult,
    ValueChanged<String>? onError,
    VoidCallback? onDone,
  }) async {
    _ensureHandler();
    _onResult = onResult;
    _onError = onError;
    _onDone = onDone;

    // Check only. Callers must show the in-app disclosure and request first.
    final micStatus = await Permission.microphone.status;
    if (!micStatus.isGranted) {
      onError?.call('Microphone permission is required for voice input.');
      return false;
    }

    try {
      final started = await _channel.invokeMethod<bool>('startListening');
      _isListening = started ?? false;
      if (!_isListening) {
        onError?.call('Speech recognition is unavailable on this device.');
      }
      return _isListening;
    } on PlatformException catch (e) {
      _isListening = false;
      onError?.call(e.message ?? 'Speech recognition is unavailable.');
      return false;
    } on MissingPluginException {
      _isListening = false;
      onError?.call('Voice input is supported only on mobile devices.');
      return false;
    } catch (e) {
      _isListening = false;
      onError?.call(e.toString());
      return false;
    }
  }

  @override
  Future<void> stopListening() async {
    _isListening = false;
    try {
      await _channel.invokeMethod<void>('stopListening');
    } catch (_) {}
    _onDone?.call();
  }
}
