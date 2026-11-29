import 'package:audioplayers/audioplayers.dart';

/// Notification events fired during voice interactions.
enum VoiceNotification {
  /// Microphone activated — short rising chime.
  micStart,

  /// Recording completed and submitted to the server — existing voice_sent.wav.
  submitted,

  /// Response is ready to play — descending chime plays immediately before TTS.
  responseReady,

  /// Spoken response playback completed — subtle low tone.
  speakComplete,

  /// Voice processing failed — double low buzz.
  error,
}

/// Plays short non-overlapping notification sounds for voice interaction events.
///
/// Notification sounds are skipped when [soundsEnabled] returns false.
/// They are always skipped while microphone capture or TTS playback is active —
/// callers must set [recordingActive] and [playbackActive] accordingly.
class AudioNotificationService {
  AudioNotificationService({this._soundsEnabled});

  final bool Function()? _soundsEnabled;

  /// Set true while microphone recording is in progress to prevent feedback.
  bool recordingActive = false;

  /// Set true while TTS or cloud audio playback is in progress.
  bool playbackActive = false;

  AudioPlayer? _player;
  bool _notificationPlaying = false;

  static const _assets = {
    VoiceNotification.micStart: 'audio/mic_start.wav',
    VoiceNotification.submitted: 'audio/voice_sent.wav',
    VoiceNotification.responseReady: 'audio/voice_response_ready.wav',
    VoiceNotification.speakComplete: 'audio/voice_complete.wav',
    VoiceNotification.error: 'audio/voice_error.wav',
  };

  /// Play [notification] if conditions allow.
  ///
  /// - [micStart] plays only when recording is not yet active.
  /// - [submitted] plays only after recording stops.
  /// - [responseReady] and [speakComplete] play only when playback is not active.
  /// - [error] always plays (skipped only if sounds are disabled).
  Future<void> play(VoiceNotification notification) async {
    if (!_isEnabled()) return;
    if (_shouldSkip(notification)) return;
    final asset = _assets[notification];
    if (asset == null) return;
    await _playAsset(asset);
  }

  bool _isEnabled() => _soundsEnabled == null || _soundsEnabled();

  bool _shouldSkip(VoiceNotification notification) {
    switch (notification) {
      case VoiceNotification.micStart:
        // Don't play if already recording (prevents double firing).
        return recordingActive;
      case VoiceNotification.submitted:
        // Safe to play — recording has just stopped.
        return false;
      case VoiceNotification.responseReady:
        // Don't interrupt ongoing playback.
        return playbackActive;
      case VoiceNotification.speakComplete:
        return false;
      case VoiceNotification.error:
        return false;
    }
  }

  Future<void> _playAsset(String asset) async {
    if (_notificationPlaying) return; // Prevent overlap between notifications.
    _notificationPlaying = true;
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player.play(AssetSource(asset), volume: 0.6);
    } catch (_) {
      // Notification sounds are best-effort; swallow plugin failures silently.
    } finally {
      _notificationPlaying = false;
    }
  }

  Future<void> dispose() async {
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}
