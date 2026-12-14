// Sequential dice allocation, three-six cancellation, bonus-roll
// anti-stacking, skipped dice, and exact centre entry (57 steps).
import 'package:diceup/domain/engine/board.dart';
import 'package:diceup/domain/engine/dice_roller.dart';
import 'package:diceup/domain/engine/game_state.dart';
import 'package:diceup/domain/engine/ludo_game.dart';
import 'package:diceup/domain/engine/move.dart';
import 'package:diceup/domain/engine/player_colour.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

void main() {
  group('sequential dice allocation', () {
    test('6+6+4 accumulates before any token moves', () {
      final game = freshGame(const [6, 6, 4]);
      game.rollDice();
      expect(game.state.pendingDice, [6]);
      expect(game.state.phase, TurnPhase.awaitingRoll);
      expect(game.legalMoves(), isEmpty);
      game.rollDice();
      expect(game.state.pendingDice, [6, 6]);
      for (final token in game.players[0].tokens) {
        expect(token.stepsTaken, 0, reason: 'no allocation yet');
      }
      game.rollDice();
      expect(game.state.phase, TurnPhase.awaitingMove);
      expect(game.state.pendingDice, [6, 6, 4]);
      expect(game.state.lastRoll, 6);
    });

    test('dice can be distributed among different tokens', () {
      final game = freshGame(const [6, 6, 4]);
      game
        ..rollDice()
        ..rollDice()
        ..rollDice();
      final first = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(first.dieValue, 6);
      expect(first.remainingDice, [6, 4]);
      expect(game.players[0].tokens[0].stepsTaken, 1); // released
      final second = game.applyMove(const Move(playerIndex: 0, tokenIndex: 1));
      expect(second.dieValue, 6);
      expect(game.players[0].tokens[1].stepsTaken, 1); // released
      final third = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(third.dieValue, 4);
      expect(game.players[0].tokens[0].stepsTaken, 5);
      expect(game.state.pendingDice, isEmpty);
      expect(game.currentPlayerIndex, 1); // queue spent, turn passes
    });

    test('the same token can consume consecutive dice, never summed', () {
      final game = gameWith(
        tokenSteps: const [
          [10, 0, 0, 0],
          [0, 0, 0, 0],
        ],
        diceRoller: FixedDiceRoller(const [6, 6, 4]),
      );
      game
        ..rollDice()
        ..rollDice()
        ..rollDice();
      game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(game.players[0].tokens[0].stepsTaken, 16);
      game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(game.players[0].tokens[0].stepsTaken, 22);
      game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(game.players[0].tokens[0].stepsTaken, 26);
    });

    test('legal moves are recomputed after every allocation', () {
      // Queue [6, 2]: the 6 releases a token; only then does the 2
      // offer that token (and no yard release).
      final game = freshGame(const [6, 2]);
      game
        ..rollDice()
        ..rollDice();
      expect(game.legalMoves(), hasLength(4)); // four releases
      game.applyMove(const Move(playerIndex: 0, tokenIndex: 2));
      expect(game.state.pendingDice, [2]);
      expect(game.legalMoves(), [const Move(playerIndex: 0, tokenIndex: 2)]);
    });
  });

  group('three consecutive sixes', () {
    test('cancels the whole sequence with the board untouched', () {
      final game = gameWith(
        tokenSteps: const [
          [10, 20, 0, 0],
          [5, 0, 0, 0],
        ],
        diceRoller: FixedDiceRoller(const [6, 6, 6]),
      );
      final before = game.snapshot();
      game
        ..rollDice()
        ..rollDice()
        ..rollDice();
      expect(game.state.lastRollWasThirdSix, isTrue);
      expect(game.state.pendingDice, isEmpty);
      expect(game.state.usedDice, isEmpty);
      expect(game.state.consecutiveSixes, 0);
      expect(game.currentPlayerIndex, 1);
      expect(game.players[0].tokens.map((t) => t.stepsTaken), [10, 20, 0, 0]);
      expect(game.players[1].tokens.map((t) => t.stepsTaken), [5, 0, 0, 0]);
      expect(game.state.moveCount, 0);
      expect(before['players'], game.snapshot()['players']);
    });

    test('six counter resets for the next player sequence', () {
      final game = freshGame(const [6, 6, 6, 6, 2]);
      game
        ..rollDice()
        ..rollDice()
        ..rollDice(); // cancelled, green to roll
      game.rollDice(); // green 6 collects
      expect(game.state.pendingDice, [6]);
      expect(game.state.consecutiveSixes, 1);
      game.rollDice(); // green 2 ends collection
      expect(game.state.pendingDice, [6, 2]);
      expect(game.currentPlayerIndex, 1);
    });
  });

  group('bonus rolls do not stack', () {
    // Red token at step 12 (track 11), green token at step 2
    // (track 14): red +3 captures.
    LudoGame captureGame(List<int> dice) => gameWith(
      tokenSteps: const [
        [12, 0, 0, 0],
        [2, 0, 0, 0],
      ],
      diceRoller: FixedDiceRoller(dice),
    );

    test('capture on the final die earns a bonus roll', () {
      final game = captureGame(const [3, 5]);
      game.rollDice(); // 3, allocation
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(result.captured, [const TokenRef(1, 0)]);
      expect(result.earnedBonusRoll, isTrue);
      expect(result.extraTurn, isTrue);
      expect(game.currentPlayerIndex, 0);
      expect(game.state.phase, TurnPhase.awaitingRoll);
      game.rollDice(); // bonus 5
      expect(game.state.pendingDice, [5]);
    });

    test('capture with a six that granted the next die earns no bonus', () {
      // Red at step 8 (track 7), green at step 1 (track 13, safe) —
      // use a non-safe landing instead: red step 14 (track 13 is
      // safe, so start red at 15/track 14), green step 8 (track 20).
      final game = gameWith(
        tokenSteps: const [
          [15, 0, 0, 0],
          [8, 0, 0, 0],
        ],
        diceRoller: FixedDiceRoller(const [6, 4]),
      );
      game
        ..rollDice()
        ..rollDice(); // queue [6, 4]
      final result = game.applyMove(
        const Move(playerIndex: 0, tokenIndex: 0),
      ); // 15 + 6 = 21 -> track 20 captures green
      expect(result.captured, [const TokenRef(1, 0)]);
      expect(result.earnedBonusRoll, isFalse);
      expect(game.state.pendingDice, [4]);
      game.applyMove(const Move(playerIndex: 0, tokenIndex: 0)); // +4
      expect(game.currentPlayerIndex, 1); // no stacked bonus roll
    });

    test('reaching centre on the final die earns a bonus roll', () {
      final game = gameWith(
        tokenSteps: const [
          [56, 0, 0, 0],
          [0, 0, 0, 0],
        ],
        diceRoller: FixedDiceRoller(const [1, 3]),
      );
      game.rollDice();
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(result.reachedHome, isTrue);
      expect(result.toSteps, Board.stepsToHome);
      expect(game.currentPlayerIndex, 0);
      expect(game.state.phase, TurnPhase.awaitingRoll);
    });
  });

  group('skipped dice and exact centre entry', () {
    test('an unusable die is skipped, the next die still allocates', () {
      // Token on 55: 6 overshoots, 2 is exact centre.
      final game = gameWith(
        tokenSteps: const [
          [55, 57, 57, 57],
          [0, 0, 0, 0],
        ],
        diceRoller: FixedDiceRoller(const [6, 2]),
      );
      game
        ..rollDice()
        ..rollDice();
      expect(game.state.lastSkippedDice, [6]);
      expect(game.state.pendingDice, [2]);
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(result.toSteps, 57);
      expect(result.isWinningMove, isTrue);
      expect(game.isFinished, isTrue);
    });

    test('centre is one exact step beyond the last lane cell', () {
      for (final colour in PlayerColour.values) {
        final steps = List.generate(4, (_) => List<int>.filled(4, 57));
        steps[colour.index] = [56, 57, 57, 57];
        final game = gameWith(
          tokenSteps: steps,
          current: colour.index,
          diceRoller: FixedDiceRoller(const [2]),
        );
        game.rollDice(); // 2 overshoots centre: no legal move
        expect(game.state.lastRollHadNoLegalMove, isTrue, reason: '$colour');
        expect(
          game.players[colour.index].tokens[0].stepsTaken,
          56,
          reason: '$colour must not finish on an overshoot',
        );
      }
    });

    test('winning mid-queue discards remaining dice', () {
      final game = gameWith(
        tokenSteps: const [
          [51, 57, 57, 57],
          [0, 0, 0, 0],
        ],
        diceRoller: FixedDiceRoller(const [6, 4]),
      );
      game
        ..rollDice()
        ..rollDice(); // queue [6, 4]; 51 + 6 = 57 centre, win
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(result.isWinningMove, isTrue);
      expect(game.state.pendingDice, isEmpty);
      expect(game.state.phase, TurnPhase.finished);
    });

    test('snapshot resumes mid-chain and mid-allocation', () {
      final game = freshGame(const [6, 6, 6]);
      game
        ..rollDice()
        ..rollDice(); // pending [6, 6]
      final restored = LudoGame.restore(
        game.snapshot(),
        diceRoller: FixedDiceRoller(const [6]),
      );
      expect(restored.state.pendingDice, [6, 6]);
      restored.rollDice(); // third six cancels after resume too
      expect(restored.state.lastRollWasThirdSix, isTrue);
      expect(restored.currentPlayerIndex, 1);

      final allocating = freshGame(const [6, 4]);
      allocating
        ..rollDice()
        ..rollDice(); // pending [6, 4]
      final resumed = LudoGame.restore(allocating.snapshot());
      expect(resumed.state.pendingDice, [6, 4]);
      expect(resumed.state.phase, TurnPhase.awaitingMove);
      resumed.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(resumed.state.pendingDice, [4]);
      expect(resumed.state.usedDice, [6]);
    });
  });
}
