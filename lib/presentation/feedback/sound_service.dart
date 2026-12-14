import 'dart:async';
import 'dart:developer';

import 'package:audioplayers/audioplayers.dart';

import '../../domain/offline_game_controller.dart' show GameSoundEvent;

/// Gameplay sound effects behind a small abstraction, mirroring
/// [FeedbackService] for haptics: the controller emits
/// [GameSoundEvent]s, tests inject a recording fake, and the
/// production implementation plays bundled assets. Playback is
/// fire-and-forget and must never delay gameplay or crash the app
/// when an asset or the audio backend is unavailable.
abstract class SoundService {
  /// Plays the sound for [event] at [volume] (0.0–1.0).
  Future<void> play(GameSoundEvent event, {double volume = 1.0});

  /// Releases audio resources.
  Future<void> dispose();
}

/// Asset path (relative to `assets/`) for each sound event. The
/// WAV files are original synthesized effects generated for
/// DiceUp (no third-party recordings), bundled via pubspec.
const Map<GameSoundEvent, String> kSoundAssets = {
  GameSoundEvent.diceRolling: 'sounds/dice_roll.wav',
  GameSoundEvent.diceStops: 'sounds/dice_stop.wav',
  GameSoundEvent.tokenMove: 'sounds/token_move.wav',
  GameSoundEvent.capture: 'sounds/capture.wav',
  GameSoundEvent.tokenHome: 'sounds/token_home.wav',
  GameSoundEvent.playerWins: 'sounds/player_wins.wav',
  GameSoundEvent.extraTurn: 'sounds/extra_turn.wav',
};

/// Production sound service backed by `audioplayers`.
///
/// Sounds are serialized through a small queue so short effects
/// (move → capture → extra turn) play one after another instead
/// of overlapping into noise, and a repeated event never stacks
/// on itself. Every failure is swallowed and logged: missing
/// assets or a broken audio backend must never crash the game.
class AudioplayersSoundService implements SoundService {
  AudioplayersSoundService({AudioPlayer? player})
    : _player = player ?? AudioPlayer();

  final AudioPlayer _player;
  Future<void> _queue = Future<void>.value();
  bool _disposed = false;

  @override
  Future<void> play(GameSoundEvent event, {double volume = 1.0}) {
    if (_disposed) return Future<void>.value();
    final asset = kSoundAssets[event];
    if (asset == null) return Future<void>.value();
    _queue = _queue.then((_) async {
      if (_disposed) return;
      try {
        await _player.stop();
        await _player.play(AssetSource(asset), volume: volume.clamp(0.0, 1.0));
        // Wait for the short effect to finish before the next
        // queued sound starts, with a safety timeout so a stuck
        // backend can never wedge the queue.
        await _player.onPlayerComplete.first.timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
      } catch (error) {
        log(
          'DiceUp sound playback failed for $event ($error)',
          name: 'DiceUpSoundService',
        );
      }
    });
    return _queue;
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    try {
      await _player.dispose();
    } catch (_) {
      // Disposal must never throw into app shutdown.
    }
  }
}
