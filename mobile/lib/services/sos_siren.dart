import 'package:audioplayers/audioplayers.dart';

abstract interface class SosSiren {
  Stream<void> get completed;
  Future<void> play();
  Future<void> stop();
  Future<void> dispose();
}

class LocalSosSiren implements SosSiren {
  AudioPlayer? _player;
  AudioPlayer get _audio => _player ??= AudioPlayer();

  @override
  Stream<void> get completed => _audio.onPlayerComplete;

  @override
  Future<void> play() =>
      _audio.play(AssetSource('audio/sos_siren.wav'), volume: .75);

  @override
  Future<void> stop() async => _player?.stop();

  @override
  Future<void> dispose() async => _player?.dispose();
}
