import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../config/api_config.dart';

class CloudVoiceService {
  CloudVoiceService(this.token);
  final String? Function() token;
  static const _maxBytes = 16000 * 2 * 24;
  late final _api = Dio(
    BaseOptions(
      baseUrl: ApiConfig.baseUrl,
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 38),
    ),
  );
  AudioRecorder? _recorder;
  AudioPlayer? _player;
  StreamSubscription<Uint8List>? _stream;
  Completer<void>? _recordingEnd;
  Future<void>? get recordingEnded => _recordingEnd?.future;
  Completer<void>? _pause;

  /// Completes when the person has spoken and then gone quiet (or never spoke), so the
  /// recording can end by itself instead of waiting for a tap on Stop.
  Future<void>? get speechPaused => _pause?.future;
  bool _heardSpeech = false;
  double _quietSeconds = 0, _recordedSeconds = 0;
  static const _speechLevel = 1500, _quietLevel = 700;
  static const _pauseAfterSpeech = 1.5, _giveUpWithoutSpeech = 8.0;

  void _watchLevel(Uint8List chunk) {
    final pause = _pause;
    if (pause == null || pause.isCompleted || chunk.length < 2) return;
    // Read samples byte-wise: a chunk may start at an odd offset, which asInt16List rejects.
    final data = ByteData.sublistView(chunk);
    final count = chunk.length ~/ 2;
    var sum = 0.0;
    for (var i = 0; i < count; i++) {
      final sample = data.getInt16(i * 2, Endian.little);
      sum += sample * sample;
    }
    final level = math.sqrt(sum / count);
    final seconds = count / 16000;
    _recordedSeconds += seconds;
    if (level > _speechLevel) {
      _heardSpeech = true;
      _quietSeconds = 0;
    } else if (level < _quietLevel) {
      _quietSeconds += seconds;
    } else {
      _quietSeconds = 0;
    }
    if ((_heardSpeech && _quietSeconds >= _pauseAfterSpeech) ||
        (!_heardSpeech && _recordedSeconds >= _giveUpWithoutSpeech)) {
      pause.complete();
    }
  }

  BytesBuilder? _audio;
  CancelToken? _transcriptRequest, _speechRequest;
  int _recording = 0;
  String? _recordingOwner;
  bool _streamError = false;

  Options _options(String contentType, ResponseType type) {
    final identity = token();
    final uri = Uri.parse(ApiConfig.baseUrl);
    if (identity == null || (kReleaseMode && uri.scheme != 'https')) {
      throw StateError('Cloud voice unavailable');
    }
    return Options(
      contentType: contentType,
      responseType: type,
      headers: {'Authorization': 'Bearer $identity', 'X-Voice-Consent': 'true'},
    );
  }

  Future<bool> begin() async {
    _options('application/octet-stream', ResponseType.json);
    _recordingOwner = token();
    final generation = ++_recording;
    final recorder = _recorder ??= AudioRecorder();
    if (!await recorder.hasPermission() || generation != _recording) {
      return false;
    }
    final stream = await recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ),
    );
    if (generation != _recording) {
      await recorder.cancel();
      return false;
    }
    _audio = BytesBuilder(copy: true);
    _streamError = false;
    final ended = _recordingEnd = Completer<void>();
    _pause = Completer<void>();
    _heardSpeech = false;
    _quietSeconds = _recordedSeconds = 0;
    _stream = stream.listen(
      (chunk) {
        _watchLevel(chunk);
        final audio = _audio;
        if (audio == null) return;
        final remaining = _maxBytes - audio.length;
        if (remaining > 0) {
          audio.add(
            chunk.length <= remaining ? chunk : chunk.sublist(0, remaining),
          );
        }
      },
      onError: (Object _) {
        _streamError = true;
      },
      onDone: () {
        if (!ended.isCompleted) ended.complete();
      },
    );
    return true;
  }

  Future<String> finish() async {
    final generation = _recording;
    final ended = recordingEnded;
    try {
      await _recorder?.stop();
      await ended;
      if (generation != _recording || _recordingOwner != token()) return '';
      final bytes = _audio?.takeBytes();
      if (_streamError) throw StateError('Recording failed');
      if (bytes == null || bytes.isEmpty) return '';
      final request = _transcriptRequest = CancelToken();
      final response = await _api.post<Map<String, dynamic>>(
        '/api/voice/transcribe',
        data: bytes,
        options: _options('application/octet-stream', ResponseType.json),
        cancelToken: request,
      );
      return response.data?['transcript'] as String? ?? '';
    } finally {
      if (generation == _recording) {
        final subscription = _stream;
        _audio = null;
        _stream = null;
        _recordingEnd = null;
        _transcriptRequest = null;
        _recordingOwner = null;
        await subscription?.cancel();
      }
    }
  }

  Future<void> cancelRecording() async {
    ++_recording;
    _recordingOwner = null;
    _transcriptRequest?.cancel();
    _audio = null;
    final ended = _recordingEnd;
    _recordingEnd = null;
    if (ended != null && !ended.isCompleted) ended.complete();
    final subscription = _stream;
    _stream = null;
    try {
      await subscription?.cancel();
    } finally {
      await _recorder?.cancel();
    }
  }

  Future<Uint8List> synthesize(String text, String language) async {
    _speechRequest?.cancel();
    final request = _speechRequest = CancelToken();
    try {
      final response = await _api.post<List<int>>(
        '/api/voice/synthesize',
        data: {'text': text, 'language': language, 'consent': true},
        options: _options('application/json', ResponseType.bytes),
        cancelToken: request,
      );
      return Uint8List.fromList(response.data!);
    } finally {
      if (identical(_speechRequest, request)) _speechRequest = null;
    }
  }

  Future<void> play(Uint8List wav) async {
    final player = _player ??= AudioPlayer();
    await player.play(
      kIsWeb
          ? UrlSource(
              'data:audio/wav;base64,${base64Encode(wav)}',
              mimeType: 'audio/wav',
            )
          : BytesSource(wav, mimeType: 'audio/wav'),
    );
  }

  Future<void> stopPlayback() async {
    _speechRequest?.cancel();
    await _player?.stop();
  }

  Future<void> dispose() async {
    try {
      await cancelRecording();
      await stopPlayback();
    } finally {
      await _recorder?.dispose();
      await _player?.dispose();
      _api.close(force: true);
    }
  }
}
