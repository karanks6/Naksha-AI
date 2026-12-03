import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Platform abstraction over microphone audio file capture for testability.
abstract class AudioRecorderAdapter {
  Future<void> startWav(String path);
  Future<String?> stop();
  Future<void> cancel();
  Future<void> dispose();
}

class DeviceAudioRecorderAdapter implements AudioRecorderAdapter {
  DeviceAudioRecorderAdapter({AudioRecorder? recorder})
      : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;

  @override
  Future<void> startWav(String path) async {
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: path,
    );
  }

  @override
  Future<String?> stop() => _recorder.stop();

  @override
  Future<void> cancel() => _recorder.cancel();

  @override
  Future<void> dispose() => _recorder.dispose();
}

/// Captures hold-to-talk / tap-to-talk audio directly into a local 16 kHz mono WAV
/// file, bypassing device-specific OS SpeechRecognizer issues when Gemini STT is enabled.
class AudioCaptureService {
  AudioCaptureService({
    AudioRecorderAdapter? adapter,
    Future<Directory> Function()? tempDirProvider,
  })  : _adapter = adapter ?? DeviceAudioRecorderAdapter(),
        _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final AudioRecorderAdapter _adapter;
  final Future<Directory> Function() _tempDirProvider;
  bool _isRecording = false;
  String? _currentPath;

  bool get isRecording => _isRecording;

  Future<bool> startRecording() async {
    try {
      if (_isRecording) {
        await cancelRecording();
      }
      final tempDir = await _tempDirProvider();
      final outPath = p.join(
        tempDir.path,
        'naksha_qa_${DateTime.now().millisecondsSinceEpoch}.wav',
      );
      _currentPath = outPath;
      _isRecording = true;
      await _adapter.startWav(outPath);
      return true;
    } catch (_) {
      _isRecording = false;
      _currentPath = null;
      return false;
    }
  }

  /// Stops recording and returns the WAV path if valid (> 44-byte RIFF header).
  Future<String?> stopRecording() async {
    _isRecording = false;
    try {
      final path = (await _adapter.stop()) ?? _currentPath;
      _currentPath = null;
      if (path == null || path.isEmpty) return null;
      final file = File(path);
      if (file.existsSync() && file.lengthSync() > 44) {
        return path;
      }
      return null;
    } catch (_) {
      _currentPath = null;
      return null;
    }
  }

  Future<void> cancelRecording() async {
    _isRecording = false;
    final oldPath = _currentPath;
    _currentPath = null;
    try {
      await _adapter.cancel();
    } catch (_) {}
    if (oldPath != null) {
      try {
        final f = File(oldPath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await cancelRecording();
    try {
      await _adapter.dispose();
    } catch (_) {}
  }
}

final audioCaptureServiceProvider = Provider<AudioCaptureService>((ref) {
  final service = AudioCaptureService();
  ref.onDispose(service.dispose);
  return service;
});
