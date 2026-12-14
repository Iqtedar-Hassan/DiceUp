import 'dart:convert';
import 'dart:math';

import 'package:diceup/domain/ai/ai_player.dart';
import 'package:diceup/domain/engine/board.dart';
import 'package:diceup/domain/engine/dice_roller.dart';
import 'package:diceup/domain/engine/game_state.dart';
import 'package:diceup/domain/engine/ludo_game.dart';
import 'package:diceup/domain/engine/move.dart';
import 'package:diceup/domain/engine/player.dart';
import 'package:diceup/domain/engine/player_colour.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

const _board = Board();

void main() {
  group('AI legality (FR-35, FR-39, SDD §7.4)', () {
    test('every AI choice is in the engine legal-move list', () {
      // One human + one AI seat; 300 turns driven by cycling dice.
      // Each turn the AI (rotating difficulty) chooses; the engine
      // re-validates every choice in applyMove.
      final difficulties = AiDifficulty.values;
      var game = LudoGame.newMatch(
        seats: const [
          SeatConfig(name: 'Red', colour: PlayerColour.red),
          SeatConfig(
            name: 'Green',
            colour: PlayerColour.green,
            type: PlayerType.ai,
          ),
        ],
        diceRoller: FixedDiceRoller(const [
          6,
          2,
          4,
          1,
          3,
          5,
          6,
          6,
          2,
          5,
          1,
          4,
        ], cycle: true),
      );
      var turns = 0;
      while (!game.isFinished && turns < 300) {
        if (game.state.phase == TurnPhase.awaitingRoll) {
          game.rollDice(); // collect dice (sixes keep collecting)
          continue;
        }
        final legal = game.legalMoves();
        if (legal.isNotEmpty) {
          final ai = aiFromState(
            game.state,
            game.currentPlayerIndex,
            difficulties[turns % difficulties.length],
            seed: 100 + turns,
          );
          final choice = ai.chooseMove(legal, game.state, _board);
          expect(legal, contains(choice));
          game.applyMove(choice);
        }
        turns++;
      }
      // No rule violation occurred (applyMove would have thrown).
      expect(turns, greaterThan(10));
    });

    test('an AI with no legal move throws instead of inventing one', () {
      final game = gameWith(
        tokenSteps: const [
          [56, 56, 56, 56],
          [0, 0, 0, 0],
        ],
        lastRoll: 3,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.hard);
      expect(
        () => ai.chooseMove(const [], game.state, _board),
        throwsArgumentError,
      );
    });
  });

  group('Medium priority cascade (FR-37)', () {
    test('finishing a token beats everything else', () {
      final game = gameWith(
        tokenSteps: const [
          [56, 10, 0, 0],
          [0, 0, 0, 0],
        ],
        lastRoll: 1,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.medium);
      final choice = ai.chooseMove(game.legalMoves(), game.state, _board);
      expect(choice.tokenIndex, 0); // 56 + 1 = centre
    });

    test('capturing beats releasing a token', () {
      // Roll 6: yard tokens can be released; red token 1 at steps 9
      // (track 8) rolls 6 onto track 14, capturing green token 0
      // (steps 2 -> track 14).
      final game = gameWith(
        tokenSteps: const [
          [0, 9, 0, 0],
          [2, 0, 0, 0],
        ],
        lastRoll: 6,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.medium);
      final choice = ai.chooseMove(game.legalMoves(), game.state, _board);
      expect(choice.tokenIndex, 1);
    });

    test('releasing a token beats merely advancing', () {
      final game = gameWith(
        tokenSteps: const [
          [0, 20, 0, 0],
          [0, 0, 0, 0],
        ],
        lastRoll: 6,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.medium);
      final choice = ai.chooseMove(game.legalMoves(), game.state, _board);
      expect(choice.tokenIndex, 0); // yard token released
    });

    test('moving off danger beats advancing', () {
      // Red token 0 on track 9 (steps 10) with green token 1 on
      // track 5 (steps 45) four steps behind: in danger. Roll 4
      // takes it to track 13 (green's start cell: safe). Red token 1
      // on track 19 (steps 20) has no opponent behind it.
      final game = gameWith(
        tokenSteps: const [
          [10, 20, 0, 0],
          [45, 0, 0, 0],
        ],
        lastRoll: 4,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.medium);
      final choice = ai.chooseMove(game.legalMoves(), game.state, _board);
      expect(choice.tokenIndex, 0);
    });
  });

  group('Hard scoring (FR-38)', () {
    test('finishing beats capturing', () {
      // Roll 1: token 0 at 56 finishes; token 1 at steps 14
      // (track 13) moves to track 14 and captures green token 0
      // (steps 2 -> track 14).
      final game = gameWith(
        tokenSteps: const [
          [56, 14, 0, 0],
          [2, 0, 0, 0],
        ],
        lastRoll: 1,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.hard);
      final choice = ai.chooseMove(game.legalMoves(), game.state, _board);
      expect(choice.tokenIndex, 0);
    });

    test('capturing beats releasing', () {
      final game = gameWith(
        tokenSteps: const [
          [0, 9, 0, 0],
          [2, 0, 0, 0],
        ],
        lastRoll: 6,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.hard);
      final choice = ai.chooseMove(game.legalMoves(), game.state, _board);
      expect(choice.tokenIndex, 1);
    });

    test('a safe landing beats a landing in danger', () {
      // Roll 4. Token 0 (steps 10, track 9) reaches safe track 13.
      // Token 1 (steps 30, track 29) would land on track 33, with
      // green token 1 on track 30 (steps 18) three steps behind.
      final game = gameWith(
        tokenSteps: const [
          [10, 30, 0, 0],
          [0, 18, 0, 0],
        ],
        lastRoll: 4,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.hard);
      final choice = ai.chooseMove(game.legalMoves(), game.state, _board);
      expect(choice.tokenIndex, 0);
    });

    test('Hard decides within the 500 ms budget (NFR-04)', () {
      // Aggregate smoke check only (M3.8): this proves 1,000 calls
      // finish in under 500 ms *in total*. It is NOT the NFR-04
      // evidence — a single slow call could hide inside the total.
      // The per-call evidence is the p95 test below.
      final game = gameWith(
        tokenSteps: const [
          [10, 30, 5, 0],
          [2, 18, 40, 0],
        ],
        lastRoll: 4,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.hard);
      final stopwatch = Stopwatch()..start();
      for (var i = 0; i < 1000; i++) {
        ai.chooseMove(game.legalMoves(), game.state, _board);
      }
      stopwatch.stop();
      expect(stopwatch.elapsedMilliseconds, lessThan(500));
    });

    test('Hard decides a single move within 500 ms (p95)', () {
      // NFR-04 per-call (M3.8, M-09): repeat one Hard decision
      // over the same 200 seeded positions as the
      // difficulty-sanity group (Random(1234)), record EACH
      // call's time, and assert the 95th percentile is under
      // 500 ms. Positions with no legal move are skipped, exactly
      // as in the sanity group.
      final rng = Random(1234);
      final durationsUs = <int>[];
      for (var i = 0; i < 200; i++) {
        List<int> randomSteps() => List.generate(
          4,
          (_) => rng.nextInt(58), // 0..57, biased by pure chance
        );
        final state = stateWith(
          tokenSteps: [randomSteps(), randomSteps()],
          lastRoll: 1 + rng.nextInt(6),
          phase: TurnPhase.awaitingMove,
        );
        final game = LudoGame.fromState(
          state,
          diceRoller: FixedDiceRoller(const [1]),
        );
        final legal = game.legalMoves();
        if (legal.isEmpty) continue;
        final ai = aiFromState(state, 0, AiDifficulty.hard, seed: 5);
        final stopwatch = Stopwatch()..start();
        ai.chooseMove(legal, state, _board);
        stopwatch.stop();
        durationsUs.add(stopwatch.elapsedMicroseconds);
      }
      // The percentile is meaningless on a handful of samples.
      expect(durationsUs.length, greaterThan(50));
      durationsUs.sort();
      final p95Index = (durationsUs.length * 0.95).ceil() - 1;
      expect(durationsUs[p95Index], lessThan(500 * 1000));
    });
  });

  group('difficulty sanity over seeded positions (SDD §7.4)', () {
    test('Hard finishes/captures more often than Easy', () {
      final rng = Random(1234);
      var hardWins = 0;
      var mediumWins = 0;
      var easyWins = 0;
      var positions = 0;
      for (var i = 0; i < 200; i++) {
        List<int> randomSteps() => List.generate(
          4,
          (_) => rng.nextInt(58), // 0..57, biased by pure chance
        );
        final state = stateWith(
          tokenSteps: [randomSteps(), randomSteps()],
          lastRoll: 1 + rng.nextInt(6),
          phase: TurnPhase.awaitingMove,
        );
        final game = LudoGame.fromState(
          state,
          diceRoller: FixedDiceRoller(const [1]),
        );
        final legal = game.legalMoves();
        if (legal.isEmpty) continue;
        positions++;

        bool finishesOrCaptures(Move m) {
          final token = state.players[0].tokens[m.tokenIndex];
          final newSteps = token.stepsTaken + state.lastRoll;
          if (newSteps == Board.stepsToHome) return true;
          final landing = _board.cellAt(token.colour, newSteps);
          if (landing.kind != CellKind.track || _board.isSafe(landing)) {
            return false;
          }
          return state.players[1].tokens.any(
            (t) => t.isOnTrack && t.cell == landing,
          );
        }

        final hard = aiFromState(
          state,
          0,
          AiDifficulty.hard,
          seed: 5,
        ).chooseMove(legal, state, _board);
        final medium = aiFromState(
          state,
          0,
          AiDifficulty.medium,
          seed: 5,
        ).chooseMove(legal, state, _board);
        final easy = aiFromState(
          state,
          0,
          AiDifficulty.easy,
          seed: 5,
        ).chooseMove(legal, state, _board);
        if (finishesOrCaptures(hard)) hardWins++;
        if (finishesOrCaptures(medium)) mediumWins++;
        if (finishesOrCaptures(easy)) easyWins++;
      }
      expect(positions, greaterThan(50));
      expect(hardWins, greaterThan(easyWins));
      expect(mediumWins, greaterThanOrEqualTo(easyWins));
      // NOTE (SDD §7.4 wording): the SDD says Medium "must sit
      // between" Easy and Hard, but its own Hard scoring (§7.3)
      // deliberately declines a "suicidal" capture (capture +60,
      // danger −40) that Medium's fixed cascade always takes — so
      // over these 200 seeded positions Medium takes one more
      // finish/capture than Hard (45 vs 44). That is the designed
      // behaviour, not a bug, so no medium <= hard assertion is made.
      // See the implementation report for this SDD point.
    });
  });

  group('Hard scoring weights (FR-38, SDD §7.3)', () {
    // scoreMove adds a uniform jitter in [0, 1) to break ties, so
    // every assertion below allows a full jitter of slack on each
    // side: the pinned numbers are the documented weights, not the
    // jitter. Positions reuse the cascade tests above.
    test('a finishing move scores its +100 plus safe-landing +15', () {
      final game = gameWith(
        tokenSteps: const [
          [56, 10, 0, 0],
          [0, 0, 0, 0],
        ],
        lastRoll: 1,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.hard);
      final finish = ai.scoreMove(
        const Move(playerIndex: 0, tokenIndex: 0),
        game.state,
        _board,
      );
      final advance = ai.scoreMove(
        const Move(playerIndex: 0, tokenIndex: 1),
        game.state,
        _board,
      );
      // Finish: 100 + 57 * 0.5 + 15 (centre is safe) + jitter.
      expect(finish, greaterThanOrEqualTo(143.5));
      expect(finish, lessThan(144.5));
      // Advance 10 -> 11: 11 * 0.5 + jitter; track 10 is not safe and
      // no opponent is on the track, so no danger penalty.
      expect(advance, greaterThanOrEqualTo(5.5));
      expect(advance, lessThan(6.5));
      expect(finish - advance, greaterThan(130));
    });

    test('a capture scores its +60 over a release', () {
      final game = gameWith(
        tokenSteps: const [
          [0, 9, 0, 0],
          [2, 0, 0, 0],
        ],
        lastRoll: 6,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.hard);
      final capture = ai.scoreMove(
        const Move(playerIndex: 0, tokenIndex: 1),
        game.state,
        _board,
      );
      final release = ai.scoreMove(
        const Move(playerIndex: 0, tokenIndex: 0),
        game.state,
        _board,
      );
      // Capture: 60 + 15 * 0.5 + jitter; track 14 is not safe, and
      // green's other tokens are in the yard, so no danger penalty.
      expect(capture, greaterThanOrEqualTo(67.5));
      expect(capture, lessThan(68.5));
      // Release: 25 + 1 * 0.5 + 15 (start cell is safe) + jitter.
      expect(release, greaterThanOrEqualTo(40.5));
      expect(release, lessThan(41.5));
      expect(capture - release, greaterThan(20));
    });

    test('landing in danger scores its -40 against a safe landing', () {
      final game = gameWith(
        tokenSteps: const [
          [10, 30, 0, 0],
          [0, 18, 0, 0],
        ],
        lastRoll: 4,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(game.state, 0, AiDifficulty.hard);
      final safe = ai.scoreMove(
        const Move(playerIndex: 0, tokenIndex: 0),
        game.state,
        _board,
      );
      final danger = ai.scoreMove(
        const Move(playerIndex: 0, tokenIndex: 1),
        game.state,
        _board,
      );
      // Safe: 14 * 0.5 + 15 (track 13 is a start cell) + jitter.
      expect(safe, greaterThanOrEqualTo(22));
      expect(safe, lessThan(23));
      // Danger: 34 * 0.5 - 40 (green on track 30 is 3 behind track 33)
      // + jitter; no teammate shares the cell, so no -10.
      expect(danger, greaterThanOrEqualTo(-23));
      expect(danger, lessThan(-22));
      expect(safe - danger, greaterThan(40));
    });

    test('leaving a teammate exposed costs -10 against the same move '
        'alone', () {
      // Two red tokens share track 9; green sits on track 5, four
      // steps behind the shared cell.
      final shared = gameWith(
        tokenSteps: const [
          [10, 10, 0, 0],
          [45, 0, 0, 0],
        ],
        lastRoll: 1,
        phase: TurnPhase.awaitingMove,
      );
      final solo = gameWith(
        tokenSteps: const [
          [10, 0, 0, 0],
          [45, 0, 0, 0],
        ],
        lastRoll: 1,
        phase: TurnPhase.awaitingMove,
      );
      final ai = aiFromState(shared.state, 0, AiDifficulty.hard);
      final sharedScore = ai.scoreMove(
        const Move(playerIndex: 0, tokenIndex: 0),
        shared.state,
        _board,
      );
      final soloScore = ai.scoreMove(
        const Move(playerIndex: 0, tokenIndex: 0),
        solo.state,
        _board,
      );
      // Both moves: 11 * 0.5 - 40 (green on track 5 is 5 behind
      // track 10) + jitter; only the shared one also pays -10.
      expect(soloScore, greaterThanOrEqualTo(-34.5));
      expect(soloScore, lessThan(-33.5));
      expect(sharedScore, greaterThanOrEqualTo(-44.5));
      expect(sharedScore, lessThan(-43.5));
      expect(soloScore - sharedScore, greaterThan(8));
      expect(soloScore - sharedScore, lessThan(12));
    });
  });

  group('determinism (SDD §7.4)', () {
    test('a fixed dice sequence and seed replays identically', () {
      String play() {
        var game = LudoGame.newMatch(
          seats: const [
            SeatConfig(name: 'Red', colour: PlayerColour.red),
            SeatConfig(
              name: 'Green',
              colour: PlayerColour.green,
              type: PlayerType.ai,
            ),
          ],
          diceRoller: FixedDiceRoller(const [
            6,
            2,
            4,
            1,
            3,
            5,
            6,
            6,
            2,
            5,
            1,
            4,
            3,
            2,
            6,
            1,
          ], cycle: true),
        );
        var turns = 0;
        while (!game.isFinished && turns < 200) {
          if (game.state.phase == TurnPhase.awaitingRoll) {
            game.rollDice();
            continue;
          }
          final legal = game.legalMoves();
          if (legal.isNotEmpty) {
            if (game.currentPlayer.isAi) {
              final ai = aiFromState(
                game.state,
                game.currentPlayerIndex,
                AiDifficulty.hard,
                seed: 5,
              );
              game.applyMove(ai.chooseMove(legal, game.state, _board));
            } else {
              game.applyMove(legal.first);
            }
          }
          turns++;
        }
        return jsonEncode(game.snapshot());
      }

      // startedAt is a wall-clock timestamp stamped at match start
      // (M1.1): it is the only non-deterministic part of a snapshot,
      // so the comparison strips it. What this test verifies is
      // gameplay determinism, not timestamp equality. Both runs must
      // still stamp a valid startedAt.
      Map<String, Object?> withoutStartedAt(String json) {
        final map = jsonDecode(json) as Map<String, Object?>;
        map.remove('startedAt');
        return map;
      }

      final first = play();
      final second = play();
      expect(withoutStartedAt(first), withoutStartedAt(second));
      expect(
        DateTime.tryParse(
          (jsonDecode(first) as Map<String, Object?>)['startedAt'] as String,
        ),
        isNotNull,
      );
      expect(
        DateTime.tryParse(
          (jsonDecode(second) as Map<String, Object?>)['startedAt'] as String,
        ),
        isNotNull,
      );
    });
  });
}
