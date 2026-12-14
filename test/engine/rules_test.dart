import 'package:diceup/domain/engine/board.dart';
import 'package:diceup/domain/engine/dice_roller.dart';
import 'package:diceup/domain/engine/game_state.dart';
import 'package:diceup/domain/engine/ludo_game.dart';
import 'package:diceup/domain/engine/move.dart';
import 'package:diceup/domain/engine/player.dart';
import 'package:diceup/domain/engine/player_colour.dart';
import 'package:diceup/domain/engine/ruleset_config.dart';
import 'package:test/test.dart';

import 'test_helpers.dart';

void main() {
  group('match setup (SDD §6.3, BR-01, FR-13/FR-14)', () {
    test('starts with 2–4 players, 4 tokens each in the yard', () {
      final game = LudoGame.newMatch(
        seats: const [
          SeatConfig(name: 'Red', colour: PlayerColour.red),
          SeatConfig(name: 'Green', colour: PlayerColour.green),
          SeatConfig(name: 'Blue', colour: PlayerColour.blue),
        ],
        diceRoller: FixedDiceRoller(const [1]),
      );
      expect(game.players.length, 3);
      for (final player in game.players) {
        expect(player.tokens.length, 4);
        expect(player.tokens.every((t) => t.isInYard), isTrue);
      }
      expect(game.currentPlayerIndex, 0);
      expect(game.state.phase, TurnPhase.awaitingRoll);
    });

    test('rejects fewer than 2 or more than 4 players', () {
      expect(
        () => LudoGame.newMatch(
          seats: const [SeatConfig(name: 'Solo', colour: PlayerColour.red)],
        ),
        throwsA(isA<InvalidMatchConfig>()),
      );
    });

    test('rejects duplicate colours', () {
      expect(
        () => LudoGame.newMatch(
          seats: const [
            SeatConfig(name: 'A', colour: PlayerColour.red),
            SeatConfig(name: 'B', colour: PlayerColour.red),
          ],
        ),
        throwsA(isA<InvalidMatchConfig>()),
      );
    });

    test('rejects a match with no human seat', () {
      expect(
        () => LudoGame.newMatch(
          seats: const [
            SeatConfig(
              name: 'AI 1',
              colour: PlayerColour.red,
              type: PlayerType.ai,
            ),
            SeatConfig(
              name: 'AI 2',
              colour: PlayerColour.green,
              type: PlayerType.ai,
            ),
          ],
        ),
        throwsA(isA<InvalidMatchConfig>()),
      );
    });
  });

  group('dice (FR-15, BR-02)', () {
    test('dice values are always 1..6', () {
      final roller = RandomDiceRoller.seeded(7);
      for (var i = 0; i < 600; i++) {
        final value = roller.roll();
        expect(value, inInclusiveRange(1, 6));
      }
    });

    test('a seeded roller replays the same sequence', () {
      final a = RandomDiceRoller.seeded(99);
      final b = RandomDiceRoller.seeded(99);
      for (var i = 0; i < 50; i++) {
        expect(a.roll(), b.roll());
      }
    });

    test('a second roll while one is outstanding is rejected', () {
      final game = freshGame(const [6, 4]);
      game.rollDice(); // 6 joins the queue; roll again to collect.
      game.rollDice(); // 4 ends collection; allocation is pending.
      expect(game.state.phase, TurnPhase.awaitingMove);
      expect(() => game.rollDice(), throwsStateError);
      expect(game.state.lastRoll, 6);
    });

    test('a fixed roller rejects out-of-range values at construction', () {
      expect(() => FixedDiceRoller(const [0]), throwsArgumentError);
      expect(() => FixedDiceRoller(const [7]), throwsArgumentError);
    });
  });

  group('token release (FR-18, BR-04)', () {
    test('a token leaves the yard only on a 6', () {
      final game = freshGame(const [3]);
      game.rollDice();
      expect(game.legalMoves(), isEmpty);
      // No legal move and no six: the turn passes to player 2.
      expect(game.currentPlayerIndex, 1);
    });

    test('a 6 offers all four yard tokens', () {
      final game = freshGame(const [6, 2]);
      game.rollDice(); // 6 collects; no allocation yet.
      expect(game.legalMoves(), isEmpty);
      game.rollDice(); // 2 ends collection; head die is the 6.
      expect(game.state.pendingDice, [6, 2]);
      expect(game.legalMoves().length, 4);
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 2));
      expect(result.fromSteps, 0);
      expect(result.toSteps, 1);
      expect(
        game.players[0].tokens[2].cell,
        const Cell.track(0),
      ); // red start cell
    });

    test('release on 1 works only when the variant is enabled', () {
      const variant = RulesetConfig(releaseOnOne: true, version: '1.1.0');
      final game = freshGame(const [1], ruleset: variant);
      game.rollDice();
      expect(game.legalMoves().length, 4);
    });

    test('each selected colour releases and moves on its own track', () {
      const colours = [
        PlayerColour.blue,
        PlayerColour.yellow,
        PlayerColour.red,
        PlayerColour.green,
      ];
      final game = LudoGame.newMatch(
        seats: [
          for (var i = 0; i < colours.length; i++)
            SeatConfig(name: 'Player $i', colour: colours[i]),
        ],
        diceRoller: FixedDiceRoller(const [6, 1, 6, 1, 6, 1, 6, 1]),
      );

      for (var playerIndex = 0; playerIndex < colours.length; playerIndex++) {
        final colour = colours[playerIndex];
        final player = game.players[playerIndex];
        expect(player.tokens.every((token) => token.colour == colour), isTrue);

        game.rollDice(); // 6 collects.
        game.rollDice(); // 1 ends collection; queue is [6, 1].
        game.applyMove(Move(playerIndex: playerIndex, tokenIndex: 0));
        expect(
          game.players[playerIndex].tokens[0].cell,
          Cell.track(const Board().startCell(colour)),
        );

        // The queued 1 is allocated next, sequentially.
        game.applyMove(Move(playerIndex: playerIndex, tokenIndex: 0));
        expect(
          game.players[playerIndex].tokens[0].cell,
          Cell.track((const Board().startCell(colour) + 1) % Board.trackSize),
        );
      }
    });
  });

  group('valid moves and exact finish (FR-16, BR-10)', () {
    test('exact-finish overshoot is illegal for that token', () {
      // Red token 0 is 2 steps from centre (55); roll 6. The 6 releases
      // the three yard tokens but cannot move token 0 (55 + 6 > 57).
      final game = gameWith(
        tokenSteps: const [
          [55, 0, 0, 0],
          [0, 0, 0, 0],
        ],
        lastRoll: 6,
        phase: TurnPhase.awaitingMove,
      );
      final moves = game.legalMoves();
      expect(moves.any((m) => m.tokenIndex == 0), isFalse);
      expect(moves.length, 3);
    });

    test('an exact roll to 57 is legal and reaches the centre', () {
      final game = gameWith(
        tokenSteps: const [
          [55, 0, 0, 0],
          [0, 0, 0, 0],
        ],
        lastRoll: 2,
        phase: TurnPhase.awaitingMove,
      );
      expect(
        game.legalMoves(),
        contains(const Move(playerIndex: 0, tokenIndex: 0)),
      );
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(result.reachedHome, isTrue);
      expect(result.toSteps, 57);
    });

    test('one remaining step wins with a roll of one for every colour', () {
      for (final colour in PlayerColour.values) {
        final tokenSteps = List.generate(
          PlayerColour.values.length,
          (_) => List<int>.filled(4, 0),
        );
        tokenSteps[colour.index][0] = Board.stepsToHome - 1;
        final game = gameWith(
          tokenSteps: tokenSteps,
          current: colour.index,
          lastRoll: 1,
          phase: TurnPhase.awaitingMove,
        );

        final result = game.applyMove(
          Move(playerIndex: colour.index, tokenIndex: 0),
        );

        expect(result.toSteps, Board.stepsToHome, reason: '$colour');
        expect(result.reachedHome, isTrue, reason: '$colour');
        expect(
          game.players[colour.index].tokens[0].isHome,
          isTrue,
          reason: '$colour',
        );
        expect(
          game.players[colour.index].tokens[0].cell,
          Cell.home(exitColour: const Board().centralExitColour(colour)),
          reason: '$colour',
        );
      }
    });

    test('a roll of two overshoots a token with one step remaining', () {
      for (final colour in PlayerColour.values) {
        final tokenSteps = List.generate(
          PlayerColour.values.length,
          (_) => List<int>.filled(4, 0),
        );
        tokenSteps[colour.index][0] = Board.stepsToHome - 1;
        final game = gameWith(
          tokenSteps: tokenSteps,
          current: colour.index,
          lastRoll: 2,
          phase: TurnPhase.awaitingMove,
        );

        expect(
          game.legalMoves(),
          isNot(contains(Move(playerIndex: colour.index, tokenIndex: 0))),
          reason: '$colour',
        );
        expect(
          game.players[colour.index].tokens[0].stepsTaken,
          Board.stepsToHome - 1,
          reason: '$colour',
        );
      }
    });
  });

  group('capture and safe cells (FR-22/FR-23, BR-08/BR-09)', () {
    test('landing on an opponent on a normal cell captures it', () {
      // Green token 0 at steps 2 sits on track 14 (not safe).
      // Red token 0 at steps 12 sits on track 11; roll 3 -> track 14.
      final game = gameWith(
        tokenSteps: const [
          [12, 0, 0, 0],
          [2, 0, 0, 0],
        ],
        lastRoll: 3,
        phase: TurnPhase.awaitingMove,
      );
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(result.captured, [const TokenRef(1, 0)]);
      expect(game.players[1].tokens[0].isInYard, isTrue);
      expect(result.extraTurn, isTrue); // capture grants an extra roll
    });

    test('tokens on safe cells cannot be captured', () {
      // Green token 0 on its start cell (track 13, steps 1) — safe.
      // Red token 0 at steps 11 rolls 3 and lands on track 13.
      final game = gameWith(
        tokenSteps: const [
          [11, 0, 0, 0],
          [1, 0, 0, 0],
        ],
        lastRoll: 3,
        phase: TurnPhase.awaitingMove,
      );
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(result.captured, isEmpty);
      expect(game.players[1].tokens[0].stepsTaken, 1);
    });

    test('all 8 safe cells are start cells + star cells', () {
      expect(Board.safeCells, {0, 8, 13, 21, 26, 34, 39, 47});
      const board = Board();
      expect(board.isSafeTrackCell(8), isTrue);
      expect(board.isSafeTrackCell(9), isFalse);
    });
  });

  group('home path (FR-24, BR-10)', () {
    test('a token completing the track enters its home path', () {
      final game = gameWith(
        tokenSteps: const [
          [50, 0, 0, 0],
          [0, 0, 0, 0],
        ],
        lastRoll: 3,
        phase: TurnPhase.awaitingMove,
      );
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 0));
      expect(result.enteredHomePath, isTrue);
      expect(result.toSteps, 53);
      expect(game.players[0].tokens[0].cell, const Cell.homePath(1));
    });

    test('all four colours enter and finish through their own home lanes', () {
      for (final colour in PlayerColour.values) {
        for (
          var steps = Board.lastTrackStep;
          steps < Board.stepsToHome;
          steps++
        ) {
          final tokenSteps = List.generate(
            PlayerColour.values.length,
            (_) => List<int>.filled(4, 0),
          );
          tokenSteps[colour.index][0] = steps;
          final game = gameWith(
            tokenSteps: tokenSteps,
            current: colour.index,
            lastRoll: 1,
            phase: TurnPhase.awaitingMove,
          );

          game.applyMove(Move(playerIndex: colour.index, tokenIndex: 0));

          expect(
            game.players[colour.index].tokens[0].cell,
            const Board().cellAt(colour, steps + 1),
            reason: '$colour at step $steps used the wrong finish lane',
          );
        }
      }
    });
  });

  group('winning (FR-25, BR-11)', () {
    test('all four tokens home wins and ends the match', () {
      final game = gameWith(
        tokenSteps: const [
          [57, 57, 57, 55],
          [0, 0, 0, 0],
        ],
        lastRoll: 2,
        phase: TurnPhase.awaitingMove,
      );
      final result = game.applyMove(const Move(playerIndex: 0, tokenIndex: 3));
      expect(result.isWinningMove, isTrue);
      expect(game.isFinished, isTrue);
      expect(game.winnerIndex, 0);
      expect(() => game.rollDice(), throwsStateError);
    });
  });

  group('extra turns and consecutive sixes (FR-20, BR-06/BR-07)', () {
    test('a six grants an extra roll before allocation', () {
      final game = freshGame(const [6, 2]);
      game.rollDice(); // 6 joins the queue; roll again first
      expect(game.currentPlayerIndex, 0);
      expect(game.state.phase, TurnPhase.awaitingRoll);
      expect(game.state.pendingDice, [6]);
      expect(game.legalMoves(), isEmpty); // nothing allocated yet
      game.rollDice(); // 2 ends collection
      expect(game.state.phase, TurnPhase.awaitingMove);
      expect(game.state.pendingDice, [6, 2]);
    });

    test('allocating every queued die passes the turn clockwise', () {
      final game = freshGame(const [6, 3]);
      game.rollDice(); // 6 queued
      game.rollDice(); // 3 queued, allocation starts
      game.applyMove(const Move(playerIndex: 0, tokenIndex: 0)); // release
      expect(game.state.pendingDice, [3]);
      game.applyMove(const Move(playerIndex: 0, tokenIndex: 0)); // +3
      expect(game.players[0].tokens[0].stepsTaken, 4);
      expect(game.currentPlayerIndex, 1);
    });

    test('three consecutive sixes cancel the whole sequence', () {
      final game = freshGame(const [6, 6, 6]);
      game.rollDice();
      game.rollDice();
      expect(game.state.pendingDice, [6, 6]);
      final third = game.rollDice();
      expect(third, 6);
      expect(game.state.lastRollWasThirdSix, isTrue);
      expect(game.state.pendingDice, isEmpty);
      expect(game.currentPlayerIndex, 1); // turn passed
      expect(game.state.phase, TurnPhase.awaitingRoll);
      // No movement from the sequence was ever committed.
      for (final player in game.players) {
        for (final token in player.tokens) {
          expect(token.stepsTaken, 0);
        }
      }
    });

    test('reaching home grants an extra roll', () {
      final game = gameWith(
        tokenSteps: const [
          [57, 57, 0, 55],
          [0, 0, 0, 0],
        ],
        lastRoll: 2,
        phase: TurnPhase.awaitingMove,
        diceRoller: FixedDiceRoller(const [4]),
      );
      game.applyMove(const Move(playerIndex: 0, tokenIndex: 3));
      expect(game.isFinished, isFalse);
      expect(game.currentPlayerIndex, 0); // extra roll for reaching home
    });
  });

  group('no legal move (FR-21, BR-13)', () {
    test('a roll with no legal move passes the turn', () {
      // All red tokens are 1 step from home; roll 3 overshoots all.
      final game = gameWith(
        tokenSteps: const [
          [56, 56, 56, 56],
          [0, 0, 0, 0],
        ],
        diceRoller: FixedDiceRoller(const [3]),
      );
      game.rollDice();
      expect(game.state.lastRollHadNoLegalMove, isTrue);
      expect(game.currentPlayerIndex, 1);
    });

    test('a six with no legal move still grants its extra roll', () {
      // All red tokens are 1 step from centre: a 6 cannot move any
      // of them, but it joins the queue and the player rolls again;
      // the following 1 is then usable and the 6 is skipped.
      final game = gameWith(
        tokenSteps: const [
          [56, 56, 56, 56],
          [0, 0, 0, 0],
        ],
        diceRoller: FixedDiceRoller(const [6, 1]),
      );
      game.rollDice();
      expect(game.currentPlayerIndex, 0); // same player rolls again
      expect(game.state.phase, TurnPhase.awaitingRoll);
      expect(game.state.pendingDice, [6]);
      game.rollDice(); // 1 ends collection; 6 skipped, 1 usable
      expect(game.state.phase, TurnPhase.awaitingMove);
      expect(game.state.pendingDice, [1]);
      expect(game.state.lastSkippedDice, [6]);
    });
  });

  group('invalid moves (FR-21)', () {
    test('an illegal move is rejected and the state is unchanged', () {
      final game = gameWith(
        tokenSteps: const [
          [55, 0, 0, 0],
          [0, 0, 0, 0],
        ],
        lastRoll: 3,
        phase: TurnPhase.awaitingMove,
      );
      final before = game.snapshot();
      // Token 0 cannot move on a 3 (55 + 3 overshoots 57).
      expect(
        () => game.applyMove(const Move(playerIndex: 0, tokenIndex: 0)),
        throwsArgumentError,
      );
      expect(game.snapshot(), before);
    });

    test('moving before rolling is rejected', () {
      final game = freshGame(const [6]);
      expect(
        () => game.applyMove(const Move(playerIndex: 0, tokenIndex: 0)),
        throwsStateError,
      );
    });

    test('moving another player\'s token is rejected', () {
      final game = gameWith(
        tokenSteps: const [
          [5, 0, 0, 0],
          [5, 0, 0, 0],
        ],
        lastRoll: 2,
        phase: TurnPhase.awaitingMove,
      );
      expect(
        () => game.applyMove(const Move(playerIndex: 1, tokenIndex: 0)),
        throwsArgumentError,
      );
    });
  });
}
