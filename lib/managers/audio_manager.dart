import 'dart:async';
import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'settings_manager.dart';

enum _BgmMode { none, title, gameplay, gameOver }

/// Platform audio adapter so [AudioManager] playback state can be unit-tested
/// deterministically without hardware audio codecs.
abstract class BgmBackend {
  PlayerState get state;
  Stream<void> get onPlayerComplete;
  Future<void> setVolume(double volume);
  Future<void> setReleaseMode(ReleaseMode mode);
  Future<void> play(Source source, {double? volume});
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
}

class _FlameBgmBackend implements BgmBackend {
  final AudioPlayer _player = AudioPlayer();

  @override
  PlayerState get state => _player.state;

  @override
  Stream<void> get onPlayerComplete => _player.onPlayerComplete;

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setReleaseMode(ReleaseMode mode) => _player.setReleaseMode(mode);

  @override
  Future<void> play(Source source, {double? volume}) =>
      _player.play(source, volume: volume);

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() => _player.resume();

  @override
  Future<void> stop() => _player.stop();
}

/// Manages dual background music tracks & sequence for Dino Run Epochs:
/// - Title Screen Music: pixel_jump_1.mp3 (loops infinitely on title/menu)
/// - Gameplay Music Sequence: pixel_jump_1.mp3 -> pixel_jump.mp3 (loops infinitely during gameplay)
class AudioManager {
  static bool _initialized = false;
  static double _currentVolume = 0.6;
  static bool _musicEnabled = true;
  static bool _gameSfxEnabled = true;
  static bool _hudSoundsEnabled = true;
  static _BgmMode _mode = _BgmMode.none;
  static String? _currentTrack;
  static bool _currentLoop = false;
  static bool _paused = false;
  static bool _hasLoadedSource = false;
  static int _generation = 0;
  static Future<void> _opChain = Future<void>.value();
  static BgmBackend? _bgmPlayer;
  static StreamSubscription<void>? _playerCompleteSub;
  static final Map<String, int> _lastSfxMs = <String, int>{};

  @visibleForTesting
  static BgmBackend Function() backendFactory = _FlameBgmBackend.new;

  @visibleForTesting
  static void Function(String fileName, double volume)? sfxHandlerForTest;

  static double get volume => _currentVolume;
  static bool get musicEnabled => _musicEnabled;
  static bool get gameSfxEnabled => _gameSfxEnabled;
  static bool get hudSoundsEnabled => _hudSoundsEnabled;
  @visibleForTesting
  static bool get isPausedForTest => _paused;
  @visibleForTesting
  static String? get currentTrackForTest => _currentTrack;

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _opChain.then((_) async {
      try {
        await action();
      } catch (_) {}
    });
    _opChain = next;
    return next;
  }

  @visibleForTesting
  static Future<void> resetForTest({double initialVolume = 0.6}) async {
    await _opChain;
    await _playerCompleteSub?.cancel();
    _playerCompleteSub = null;
    _bgmPlayer = null;
    _initialized = false;
    _currentVolume = initialVolume;
    _musicEnabled = true;
    _gameSfxEnabled = true;
    _hudSoundsEnabled = true;
    _mode = _BgmMode.none;
    _currentTrack = null;
    _currentLoop = false;
    _paused = false;
    _hasLoadedSource = false;
    _generation++;
    backendFactory = _FlameBgmBackend.new;
    sfxHandlerForTest = null;
    _lastSfxMs.clear();
    _opChain = Future<void>.value();
  }

  static Future<void> preloadAll() async {
    await FlameAudio.audioCache.loadAll([
      'one_more_try.mp3',
      'pixel_jump_1.mp3',
      'pixel_jump.mp3',
      'biome_sting.wav',
      'milestone_chime.wav',
      'sfx_button.wav',
      'sfx_coin.wav',
      'sfx_double_jump.wav',
      'sfx_frog_hop.wav',
      'sfx_game_over.wav',
      'sfx_hit.wav',
      'sfx_jump.wav',
      'sfx_land.wav',
      'sfx_near_miss.wav',
      'sfx_powerup.wav',
      'sfx_rocket_launch.wav',
      'sfx_roll_slam.wav',
      'sfx_shield_break.wav',
      'sfx_smash.wav',
      'sfx_spin_dash.wav',
      'sfx_splash_blast.wav',
      'sfx_upgrade.wav',
    ]);
  }

  static Future<void> _ensureBackend() async {
    if (_initialized || _currentVolume <= 0) return;
    _initialized = true;
    try {
      _bgmPlayer = backendFactory();
      await _bgmPlayer?.setVolume(_currentVolume);
    } catch (_) {
      _initialized = false;
    }
  }

  static Future<void> init() => _enqueue(_ensureBackend);

  static void setVolume(double newVolume) {
    final prev = _currentVolume;
    _currentVolume = newVolume.clamp(0.0, 1.0);
    _enqueue(() async {
      try {
        await _bgmPlayer?.setVolume(_currentVolume);
        if (prev <= 0 &&
            _currentVolume > 0 &&
            _musicEnabled &&
            !_paused &&
            _mode != _BgmMode.none &&
            _bgmPlayer?.state != PlayerState.playing) {
          await _recoverPlayback();
        } else if (_currentVolume <= 0 &&
            _bgmPlayer?.state == PlayerState.playing) {
          await _bgmPlayer?.pause();
        }
      } catch (_) {}
    });
  }

  static void setChannelToggles({
    bool? musicEnabled,
    bool? gameSfxEnabled,
    bool? hudSoundsEnabled,
  }) {
    if (musicEnabled != null && musicEnabled != _musicEnabled) {
      _musicEnabled = musicEnabled;
      _enqueue(() async {
        try {
          if (!_musicEnabled) {
            await _bgmPlayer?.pause();
          } else if (_currentVolume > 0 && !_paused && _mode != _BgmMode.none) {
            await _recoverPlayback();
          }
        } catch (_) {}
      });
    }
    if (gameSfxEnabled != null) _gameSfxEnabled = gameSfxEnabled;
    if (hudSoundsEnabled != null) _hudSoundsEnabled = hudSoundsEnabled;
  }

  static Future<void> _startTrack(
    String fileName, {
    required bool loop,
    required int generation,
  }) async {
    if (_currentVolume <= 0 ||
        !_musicEnabled ||
        _paused ||
        generation != _generation) {
      return;
    }
    await _ensureBackend();
    final player = _bgmPlayer;
    if (player == null || generation != _generation || _paused) return;

    await _playerCompleteSub?.cancel();
    _playerCompleteSub = null;

    if (_hasLoadedSource &&
        _currentTrack == fileName &&
        _currentLoop == loop &&
        player.state == PlayerState.playing) {
      return;
    }

    if (_hasLoadedSource ||
        player.state == PlayerState.playing ||
        player.state == PlayerState.paused) {
      await player.stop();
      _hasLoadedSource = false;
    }
    if (generation != _generation || _paused) return;

    _currentTrack = fileName;
    _currentLoop = loop;
    await player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
    await player.play(AssetSource('audio/$fileName'), volume: _currentVolume);
    _hasLoadedSource = true;

    if (_mode == _BgmMode.gameplay && fileName == 'pixel_jump_1.mp3') {
      _playerCompleteSub = player.onPlayerComplete.listen((_) {
        _enqueue(() async {
          if (generation != _generation ||
              _mode != _BgmMode.gameplay ||
              _paused) {
            return;
          }
          await _startTrack(
            'pixel_jump.mp3',
            loop: true,
            generation: generation,
          );
        });
      });
    }
  }

  static Future<void> _recoverPlayback() async {
    if (_currentVolume <= 0 ||
        !_musicEnabled ||
        _paused ||
        _mode == _BgmMode.none) {
      return;
    }
    await _ensureBackend();
    final player = _bgmPlayer;
    if (player == null) return;
    if (player.state == PlayerState.playing) return;

    if (_hasLoadedSource && player.state == PlayerState.paused) {
      await player.resume();
      if (player.state == PlayerState.playing) return;
    }

    final gen = _generation;
    switch (_mode) {
      case _BgmMode.none:
        return;
      case _BgmMode.title:
        await _startTrack('pixel_jump_1.mp3', loop: true, generation: gen);
      case _BgmMode.gameplay:
        final track = _currentTrack == 'pixel_jump.mp3'
            ? 'pixel_jump.mp3'
            : 'pixel_jump_1.mp3';
        await _startTrack(
          track,
          loop: track == 'pixel_jump.mp3',
          generation: gen,
        );
      case _BgmMode.gameOver:
        await _startTrack('one_more_try.mp3', loop: true, generation: gen);
    }
  }

  /// Play title screen song (pixel_jump_1.mp3) looping indefinitely.
  static Future<void> playTitleBgm() {
    if (_mode == _BgmMode.title && !_paused && _hasLoadedSource) {
      return ensureAudioPlaying();
    }
    _mode = _BgmMode.title;
    _paused = false;
    final gen = ++_generation;
    return _enqueue(() async {
      await _startTrack('pixel_jump_1.mp3', loop: true, generation: gen);
    });
  }

  /// Play game over song (one_more_try.mp3) looping indefinitely.
  static Future<void> playGameOverBgm() {
    if (_mode == _BgmMode.gameOver && !_paused && _hasLoadedSource) {
      return ensureAudioPlaying();
    }
    _mode = _BgmMode.gameOver;
    _paused = false;
    final gen = ++_generation;
    return _enqueue(() async {
      await _startTrack('one_more_try.mp3', loop: true, generation: gen);
    });
  }

  /// Play gameplay music sequence: `pixel_jump_1.mp3` -> `pixel_jump.mp3` loop.
  static Future<void> playGameplayBgm() {
    _mode = _BgmMode.gameplay;
    _paused = false;
    final gen = ++_generation;
    return _enqueue(() async {
      await _startTrack('pixel_jump_1.mp3', loop: false, generation: gen);
    });
  }

  /// Ensures active BGM plays/resumes on user gesture unless intentionally paused.
  static Future<void> ensureAudioPlaying() {
    if (_currentVolume <= 0 ||
        !_musicEnabled ||
        _paused ||
        _mode == _BgmMode.none) {
      return Future<void>.value();
    }
    if (_bgmPlayer?.state == PlayerState.playing && _hasLoadedSource) {
      return Future<void>.value();
    }
    return _enqueue(_recoverPlayback);
  }

  static Future<void> pauseBgm() {
    _paused = true;
    return _enqueue(() async {
      if (!_paused) return;
      await _bgmPlayer?.pause();
    });
  }

  static Future<void> resumeBgm() {
    _paused = false;
    if (_currentVolume <= 0 || !_musicEnabled || _mode == _BgmMode.none) {
      return Future<void>.value();
    }
    return _enqueue(_recoverPlayback);
  }

  static Future<void> stopBgm() {
    _mode = _BgmMode.none;
    _paused = false;
    _currentTrack = null;
    _currentLoop = false;
    _hasLoadedSource = false;
    _generation++;
    return _enqueue(() async {
      await _playerCompleteSub?.cancel();
      _playerCompleteSub = null;
      await _bgmPlayer?.stop();
    });
  }

  // --- Sound Effects & UI Audio Helpers ---

  static void _playSfx(
    String fileName, {
    double volumeScale = 1.0,
    int cooldownMs = 0,
    bool isHud = false,
  }) {
    if (_currentVolume <= 0) return;
    if (isHud && !_hudSoundsEnabled) return;
    if (!isHud && !_gameSfxEnabled) return;
    if (cooldownMs > 0) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final prev = _lastSfxMs[fileName];
      if (prev != null && now - prev < cooldownMs) return;
      _lastSfxMs[fileName] = now;
    }
    final vol = (_currentVolume * volumeScale).clamp(0.0, 1.0);
    if (vol <= 0) return;
    final handler = sfxHandlerForTest;
    if (handler != null) {
      handler(fileName, vol);
      return;
    }
    try {
      FlameAudio.play(fileName, volume: vol);
    } catch (_) {}
  }

  static void playButton() {
    ensureAudioPlaying();
    _playSfx('sfx_button.wav', volumeScale: 0.75, cooldownMs: 40, isHud: true);
    SettingsManager.triggerVibration(duration: 15);
  }

  static void playCoin() {
    ensureAudioPlaying();
    _playSfx('sfx_coin.wav', volumeScale: 0.80, cooldownMs: 45);
    SettingsManager.triggerVibration(duration: 25);
  }

  static void playJump({bool doubleJump = false}) {
    ensureAudioPlaying();
    _playSfx(
      doubleJump ? 'sfx_double_jump.wav' : 'sfx_jump.wav',
      volumeScale: 0.85,
      cooldownMs: 45,
    );
    SettingsManager.triggerVibration(duration: 20);
  }

  static void playLand() {
    _playSfx('sfx_land.wav', volumeScale: 0.72, cooldownMs: 70);
  }

  static void playSpinDash() {
    ensureAudioPlaying();
    _playSfx('sfx_spin_dash.wav', volumeScale: 0.90, cooldownMs: 120);
    SettingsManager.triggerVibration(duration: 25);
  }

  static void playRollSlam() {
    ensureAudioPlaying();
    _playSfx('sfx_roll_slam.wav', volumeScale: 0.82, cooldownMs: 90);
    SettingsManager.triggerVibration(duration: 20);
  }

  static void playPowerup() {
    ensureAudioPlaying();
    _playSfx('sfx_powerup.wav', volumeScale: 0.92, cooldownMs: 90);
    SettingsManager.triggerVibration(duration: 35);
  }

  static void playRocketLaunch() {
    ensureAudioPlaying();
    _playSfx('sfx_rocket_launch.wav', volumeScale: 0.95, cooldownMs: 250);
    SettingsManager.triggerVibration(duration: 45);
  }

  static void playSmash() {
    _playSfx('sfx_smash.wav', volumeScale: 0.92, cooldownMs: 65);
    SettingsManager.triggerVibration(duration: 30);
  }

  static void playHit() {
    ensureAudioPlaying();
    _playSfx('sfx_hit.wav', volumeScale: 0.95, cooldownMs: 120);
    SettingsManager.triggerVibration(duration: 50);
  }

  static void playShieldBreak() {
    _playSfx('sfx_shield_break.wav', volumeScale: 0.92, cooldownMs: 120);
    SettingsManager.triggerVibration(duration: 40);
  }

  static void playNearMiss() {
    _playSfx('sfx_near_miss.wav', volumeScale: 0.78, cooldownMs: 140);
  }

  static void playSplashBlast() {
    _playSfx('sfx_splash_blast.wav', volumeScale: 0.80, cooldownMs: 220);
  }

  static void playFrogHop() {
    _playSfx('sfx_frog_hop.wav', volumeScale: 0.70, cooldownMs: 160);
  }

  static void playUpgrade() {
    ensureAudioPlaying();
    _playSfx('sfx_upgrade.wav', volumeScale: 0.90, cooldownMs: 80, isHud: true);
    SettingsManager.triggerVibration(duration: 40);
  }

  static void playBiomeSting() {
    _playSfx('biome_sting.wav', volumeScale: 1.0, cooldownMs: 250, isHud: true);
    SettingsManager.triggerVibration(duration: 40);
  }

  static void playMilestoneChime() {
    _playSfx('milestone_chime.wav', volumeScale: 1.0, cooldownMs: 150, isHud: true);
    SettingsManager.triggerVibration(duration: 25);
  }

  static void playGameOver() {
    _playSfx('sfx_game_over.wav', volumeScale: 0.92, cooldownMs: 400);
  }
}

