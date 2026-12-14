import 'package:diceup/core/design_system/diceup_theme.dart';
import 'package:diceup/domain/ai/ai_player.dart';
import 'package:diceup/domain/engine/dice_roller.dart';
import 'package:diceup/domain/engine/game_state.dart';
import 'package:diceup/domain/engine/player_colour.dart';
import 'package:diceup/domain/offline_game_controller.dart';
import 'package:diceup/presentation/navigation/app_routes.dart';
import 'package:diceup/presentation/providers/app_providers.dart';
import 'package:diceup/presentation/screens/game_screen.dart';
import 'package:diceup/presentation/widgets/dice_widget.dart';
import 'package:diceup/presentation/widgets/ludo_board.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'engine/test_helpers.dart';
import 'test_providers.dart';

void main() {
  testWidgets('offline match: roll a 6 and release a token', (tester) async {
    // Tall viewport so the board is 480 dp (the tap geometry below
    // assumes it), exactly as the M2.8 tests further down do.
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      withTestProviders(
        diceRoller: FixedDiceRoller([6, 2]),
        child: MaterialApp(
          theme: DiceUpTheme.light(),
          home: const GameScreen(
            initialSetup: GameSetup(playerCount: 2, aiSeats: {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your turn'), findsOneWidget);

    // Roll a 6 (fixed dice). The animation settles after ~540 ms.
    // A six only joins the pending queue: nothing can be allocated
    // yet, the player must roll again first.
    await tester.tap(find.text('Roll dice'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(find.text('Rolled 6 · roll again'), findsOneWidget);

    // The non-six ends collection: queue [6, 2], allocate the 6 first.
    await tester.tap(find.text('Roll dice'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(find.text('Move 6'), findsOneWidget);

    // Tap the first red yard token (yard slot 0: board cell 32px,
    // slot centre at (64, 64) inside the 480 dp board).
    final board = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is LudoBoardPainter,
    );
    expect(board, findsOneWidget);
    final origin = tester.getTopLeft(board);
    await tester.tapAt(origin + const Offset(64, 64));
    await tester.pump();

    // The 6 released the token onto its (safe) start cell; the
    // queued 2 is next, and with exactly one token outside and
    // only one legal move it is allocated automatically.
    expect(find.text('Safe cell · next 2'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();
    expect(find.text('Moved 2'), findsOneWidget);
  });

  // -- M2.8: illegal-tap feedback + tappable dice (FR-21, M-02) ------
  //
  // The dice taps exactly as the Roll button does, under the same
  // guards — a tap that cannot roll is never queued and never rolls
  // the dice: it gets a SnackBar + status update naming the reason,
  // and the game state is untouched. A tap on a token that cannot
  // move gets the short message ("Can't move");
  // taps on empty board area stay silent, as the plan requires
  // feedback for token taps only. No haptic: the plan names the
  // SnackBar + status only, and haptics are reserved for completed
  // moves (M1.7, D-32).
  //
  // Test-framework notes: a SnackBar lives 2 s in fake time, so
  // tests assert it right after the tap with a bounded pump — a
  // later `pumpAndSettle` would dismiss it first. While a roll is
  // tumbling the turn banner shows a `CircularProgressIndicator`
  // (an infinite animation), so mid-tumble tests use bounded pumps
  // only, never `pumpAndSettle` (M2.7 note) — and a settle after
  // the turn passes to the AI would fire its pacing timer, so dice
  // taps on the AI turn are made with no settle at all.

  const boardSize = Size(480, 480);

  /// All eight tokens at the given step counts, in seat order.
  List<BoardToken> tokensAt(List<int> p1Steps, List<int> p2Steps) {
    return [
      for (var i = 0; i < 4; i++)
        BoardToken(
          id: '0:$i',
          seatIndex: 0,
          stepsTaken: p1Steps[i],
          colour: PlayerColour.red,
        ),
      for (var i = 0; i < 4; i++)
        BoardToken(
          id: '1:$i',
          seatIndex: 1,
          stepsTaken: p2Steps[i],
          colour: PlayerColour.green,
        ),
    ];
  }

  Finder boardFinder() => find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is LudoBoardPainter,
  );

  /// Pumps a [GameScreen] under a [ProviderScope] with a fixed dice
  /// roller and degraded play (no repositories — nothing is
  /// persisted), and returns the provider-owned controller so tests
  /// can assert engine state alongside the feedback. Same shape as
  /// `test/animation_test.dart`'s `pumpGame`, except the viewport
  /// is tall (800x1400) so the whole column fits with no scrolling:
  /// no `ensureVisible` is ever needed, and no helper has to settle
  /// (a settle mid-tumble or on the AI turn would advance fake time
  /// past the state under test).
  Future<OfflineGameController> pumpGame(
    WidgetTester tester, {
    required List<int> dice,
    bool vsAi = false,
    GameState? initialState,
  }) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late final ProviderContainer container;
    await tester.pumpWidget(
      withTestProviders(
        diceRoller: FixedDiceRoller(dice, cycle: true),
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              theme: DiceUpTheme.light(),
              home: GameScreen(
                initialSetup: GameSetup(
                  playerCount: 2,
                  aiSeats: vsAi ? {1: AiDifficulty.easy} : {},
                ),
                initialState: initialState,
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container.read(offlineGameControllerProvider);
  }

  /// Taps Roll and lets the ~540 ms tumble settle.
  Future<void> roll(WidgetTester tester) async {
    await tester.tap(find.text('Roll dice'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  /// Taps the dice and lets the ~540 ms tumble settle (the
  /// happy-path dice roll).
  Future<void> rollByDiceTap(WidgetTester tester) async {
    await tester.tap(find.byType(DiceWidget));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  /// Taps the board at [offset] inside the board (origin at the
  /// board's top-left) and lets the tap land. Ends with one bounded
  /// pump — never a settle, so a SnackBar shown by the tap is still
  /// up when the test asserts on it.
  Future<void> tapBoardAt(WidgetTester tester, Offset offset) async {
    final origin = tester.getTopLeft(boardFinder());
    await tester.tapAt(origin + offset);
    await tester.pump();
  }

  /// Taps the token at [stepsTaken] among [allTokens].
  Future<void> tapToken(
    WidgetTester tester,
    BoardToken token,
    List<BoardToken> allTokens,
  ) async {
    final centre = boardTokenCenter(token, boardSize, allTokens);
    await tapBoardAt(tester, centre);
  }

  /// Taps the dice with no settle — the caller decides the pumps,
  /// so a mid-tumble or AI-turn state can be read first.
  Future<void> tapDice(WidgetTester tester) async {
    await tester.tap(find.byType(DiceWidget));
    await tester.pump();
  }

  /// Plays the human's opening (roll 6, roll 2 to complete the
  /// queue [6, 2], release token 0 with the 6, then the queued 2
  /// auto-moves the only outside token after its 750 ms timer) so
  /// the turn passes to the AI and its pacing timer is pending —
  /// the AI has not acted yet, so the turn still belongs to seat 1.
  /// Returns ~350 ms into the AI's pacing window: the auto-move's
  /// step sequence (250 ms) is over, the AI (700 ms minimum) has
  /// not started.
  Future<void> reachAiTurn(
    WidgetTester tester,
    OfflineGameController controller,
  ) async {
    await roll(tester);
    expect(controller.status, 'Rolled 6 · roll again');
    expect(controller.legalMoves, isEmpty);
    await roll(tester);
    expect(controller.displayedRoll, 2);
    expect(controller.pendingDice, [6, 2]);
    expect(controller.status, 'Move 6');
    await tapToken(
      tester,
      const BoardToken(id: '0:0', seatIndex: 0, stepsTaken: 0),
      tokensAt([0, 0, 0, 0], [0, 0, 0, 0]),
    );
    expect(controller.state.moveCount, 1);
    expect(controller.status, 'Safe cell · next 2');
    expect(controller.autoMovePending, isTrue);
    // The 750 ms auto-move timer fires inside this pump; the AI
    // pacing timer starts then, so only ~50 ms of it has elapsed.
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();
    expect(controller.state.moveCount, 2);
    expect(controller.state.players[0].tokens[0].stepsTaken, 3);
    expect(controller.state.currentPlayerIndex, 1);
    expect(controller.rolling, isFalse);
    expect(controller.status, 'Moved 2');
    // Let the auto-move's step sequence finish (still well inside
    // the AI's 700 ms minimum pacing delay).
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(controller.state.currentPlayerIndex, 1);
    expect(controller.rolling, isFalse);
  }

  /// Exactly one legal move, and it stays manual: token 0 (step
  /// 10) can move 3, token 1 (step 55) would overshoot the exact
  /// centre finish, and the yard tokens need a 6. Two tokens are
  /// outside, so no auto-move is scheduled (auto-move needs
  /// exactly one token outside) — the state is stable for illegal
  /// taps. Built from an exact state because scripted play cannot
  /// reach a stable one-legal-move position any more: with one
  /// token outside the move would auto-allocate after 750 ms.
  Future<OfflineGameController> oneLegalMoveState(WidgetTester tester) async {
    final controller = await pumpGame(
      tester,
      dice: const [3],
      initialState: stateWith(
        tokenSteps: const [
          [10, 55, 0, 0],
          [0, 0, 0, 0],
        ],
        lastRoll: 3,
        phase: TurnPhase.awaitingMove,
      ),
    );
    expect(controller.legalMoves, hasLength(1));
    expect(controller.autoMovePending, isFalse);
    expect(controller.status, 'Move 3');
    return controller;
  }

  /// Asserts the illegal-tap feedback for [message]: the SnackBar
  /// is up carrying it, and the status line shows the same text.
  void expectIllegalFeedback(
    WidgetTester tester,
    OfflineGameController controller,
    String message,
  ) {
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      find.descendant(of: find.byType(SnackBar), matching: find.text(message)),
      findsOneWidget,
    );
    expect(controller.status, message);
  }

  double diceOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.descendant(
          of: find.byType(DiceWidget),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  group('tappable dice (M2.8)', () {
    testWidgets('tapping the dice rolls when allowed', (tester) async {
      final controller = await pumpGame(tester, dice: const [6, 2]);
      expect(
        tester.widget<DiceWidget>(find.byType(DiceWidget)).enabled,
        isTrue,
      );
      expect(find.byTooltip('Tap to roll'), findsOneWidget);
      expect(diceOpacity(tester), 1.0);

      await rollByDiceTap(tester);

      // The six only joins the queue: no token can move yet, the
      // dice stays rollable for the extra roll.
      expect(controller.rolling, isFalse);
      expect(controller.displayedRoll, 6);
      expect(controller.pendingDice, [6]);
      expect(controller.legalMoves, isEmpty);
      expect(controller.state.moveCount, 0);
      expect(find.text('Rolled 6 · roll again'), findsOneWidget);
      expect(
        tester.widget<DiceWidget>(find.byType(DiceWidget)).enabled,
        isTrue,
      );

      // Tapping the dice again rolls the non-six that completes
      // the queue [6, 2]: now the 6 can be allocated.
      await rollByDiceTap(tester);
      expect(controller.displayedRoll, 2);
      expect(controller.pendingDice, [6, 2]);
      expect(controller.legalMoves, hasLength(4));
      expect(controller.state.moveCount, 0);
      expect(find.text('Move 6'), findsOneWidget);
    });

    testWidgets('dice looks disabled while rolling', (tester) async {
      final controller = await pumpGame(tester, dice: const [6]);
      await tester.tap(find.text('Roll dice'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(controller.rolling, isTrue);
      expect(
        tester.widget<DiceWidget>(find.byType(DiceWidget)).enabled,
        isFalse,
      );
      expect(diceOpacity(tester), 0.6);
      expect(find.byTooltip('Tap to roll'), findsNothing);

      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.displayedRoll, 6);
    });

    testWidgets('rapid double-tap on the dice rolls exactly once', (
      tester,
    ) async {
      final controller = await pumpGame(tester, dice: const [6]);

      // Two taps with no pump between: the tightest race — the
      // second tap lands while the first roll's tumble is starting.
      await tester.tap(find.byType(DiceWidget));
      await tester.tap(find.byType(DiceWidget));
      await tester.pump();

      // The second tap was illegal-tap feedback, not a second roll.
      expectIllegalFeedback(tester, controller, 'Please wait…');
      expect(controller.rolling, isTrue);

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(controller.rolling, isFalse);
      expect(controller.displayedRoll, 6);
      // Exactly one roll happened: one six queued, nothing allocated.
      expect(controller.pendingDice, [6]);
      expect(controller.legalMoves, isEmpty);
      expect(controller.state.moveCount, 0);
    });

    testWidgets('Roll button then dice tap rolls exactly once (shared guard)', (
      tester,
    ) async {
      final controller = await pumpGame(tester, dice: const [6]);
      await tester.tap(find.text('Roll dice'));
      await tester.tap(find.byType(DiceWidget));
      await tester.pump();

      expectIllegalFeedback(tester, controller, 'Please wait…');

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(controller.displayedRoll, 6);
      expect(controller.pendingDice, [6]);
      expect(controller.legalMoves, isEmpty);
      expect(controller.state.moveCount, 0);
    });

    testWidgets('dice tap during the AI turn is ignored with feedback', (
      tester,
    ) async {
      final controller = await pumpGame(tester, dice: const [6, 2], vsAi: true);
      await reachAiTurn(tester, controller);
      expect(
        tester.widget<DiceWidget>(find.byType(DiceWidget)).enabled,
        isFalse,
      );
      expect(diceOpacity(tester), 0.45);
      expect(find.byTooltip('Tap to roll'), findsNothing);

      await tapDice(tester);

      expectIllegalFeedback(tester, controller, 'Not your turn');
      expect(controller.rolling, isFalse);
      expect(controller.displayedRoll, 2);
      expect(controller.state.moveCount, 2);
      expect(controller.state.currentPlayerIndex, 1);
      expect(controller.legalMoves, isEmpty);
    });

    testWidgets('dice tap after rolling tells the player to move '
        'a token', (tester) async {
      final controller = await pumpGame(tester, dice: const [6, 2]);
      await roll(tester);
      // A lone six is still collecting: the dice tap would roll
      // again, so complete the queue first.
      await roll(tester);
      expect(controller.displayedRoll, 2);
      expect(controller.pendingDice, [6, 2]);
      expect(controller.legalMoves, hasLength(4));

      await tapDice(tester);

      expectIllegalFeedback(tester, controller, 'Move a token');
      expect(controller.displayedRoll, 2);
      expect(controller.pendingDice, [6, 2]);
      expect(controller.legalMoves, hasLength(4));
      expect(controller.state.moveCount, 0);
      expect(controller.rolling, isFalse);
    });
  });

  group('illegal board taps (M2.8)', () {
    testWidgets("tapping a token that can't move shows the SnackBar + status, "
        'state unchanged', (tester) async {
      final controller = await oneLegalMoveState(tester);
      // Yard token 2: stuck (needs a 6), while token 0 can move.
      await tapToken(
        tester,
        const BoardToken(id: '0:2', seatIndex: 0, stepsTaken: 0),
        tokensAt([10, 55, 0, 0], [0, 0, 0, 0]),
      );

      expectIllegalFeedback(tester, controller, "Can't move");
      expect(controller.state.moveCount, 0);
      expect(controller.displayedRoll, 3);
      expect(controller.legalMoves, hasLength(1));
      expect(controller.state.currentPlayerIndex, 0);
      expect(controller.state.phase, TurnPhase.awaitingMove);
    });

    testWidgets(
      "tapping an opponent's token is illegal feedback, state unchanged",
      (tester) async {
        final controller = await oneLegalMoveState(tester);
        await tapToken(
          tester,
          const BoardToken(
            id: '1:0',
            seatIndex: 1,
            stepsTaken: 0,
            colour: PlayerColour.green,
          ),
          tokensAt([10, 55, 0, 0], [0, 0, 0, 0]),
        );

        expectIllegalFeedback(tester, controller, "Can't move");
        expect(controller.state.moveCount, 0);
        expect(controller.displayedRoll, 3);
        expect(controller.legalMoves, hasLength(1));
        expect(controller.state.currentPlayerIndex, 0);
      },
    );

    testWidgets('tapping a token during the AI turn gives feedback, '
        'state unchanged', (tester) async {
      final controller = await pumpGame(tester, dice: const [6, 2], vsAi: true);
      await reachAiTurn(tester, controller);
      await tapToken(
        tester,
        const BoardToken(id: '0:1', seatIndex: 0, stepsTaken: 0),
        tokensAt([3, 0, 0, 0], [0, 0, 0, 0]),
      );

      expectIllegalFeedback(tester, controller, "Can't move");
      expect(controller.state.moveCount, 2);
      expect(controller.displayedRoll, 2);
      expect(controller.state.currentPlayerIndex, 1);
      expect(controller.rolling, isFalse);
    });

    testWidgets('tapping a token while rolling gives feedback and '
        'the roll still settles', (tester) async {
      final controller = await pumpGame(tester, dice: const [6]);
      await tester.tap(find.text('Roll dice'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.rolling, isTrue);

      // Direct tap at the token's centre: no settle in between,
      // so the tumble is still running when the tap lands.
      final origin = tester.getTopLeft(boardFinder());
      final centre = boardTokenCenter(
        const BoardToken(id: '0:0', seatIndex: 0, stepsTaken: 0),
        boardSize,
        tokensAt([0, 0, 0, 0], [0, 0, 0, 0]),
      );
      await tester.tapAt(origin + centre);
      await tester.pump();

      // Mid-tumble the honest feedback is "wait", not "illegal".
      expectIllegalFeedback(tester, controller, 'Please wait…');
      expect(controller.rolling, isTrue);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(controller.rolling, isFalse);
      expect(controller.displayedRoll, 6);
      expect(controller.pendingDice, [6]);
      expect(controller.legalMoves, isEmpty);
      expect(controller.state.moveCount, 0);
    });

    testWidgets('tapping empty board area stays silent', (tester) async {
      final controller = await pumpGame(tester, dice: const [6, 2]);
      await roll(tester);
      await roll(tester);
      expect(controller.displayedRoll, 2);
      expect(controller.status, 'Move 6');

      // The board centre (home triangle): no token lives there.
      await tapBoardAt(tester, const Offset(240, 240));

      expect(find.byType(SnackBar), findsNothing);
      expect(controller.displayedRoll, 2);
      expect(controller.pendingDice, [6, 2]);
      expect(controller.legalMoves, hasLength(4));
      expect(controller.state.moveCount, 0);
      expect(controller.status, 'Move 6');
    });

    testWidgets('feedback does not consume the turn: a legal tap '
        'still moves afterwards', (tester) async {
      final controller = await pumpGame(tester, dice: const [6, 2]);
      await roll(tester);
      await roll(tester);
      // The queued 6 makes all four releases legal, so the illegal
      // tap is an opponent's token, not a stuck yard token.
      expect(controller.legalMoves, hasLength(4));
      await tapToken(
        tester,
        const BoardToken(
          id: '1:0',
          seatIndex: 1,
          stepsTaken: 0,
          colour: PlayerColour.green,
        ),
        tokensAt([0, 0, 0, 0], [0, 0, 0, 0]),
      );
      expectIllegalFeedback(tester, controller, "Can't move");
      expect(controller.state.moveCount, 0);

      // The SnackBar is still up at the bottom of the screen; the
      // board above it is tappable, and the legal tap still moves.
      await tapToken(
        tester,
        const BoardToken(id: '0:0', seatIndex: 0, stepsTaken: 0),
        tokensAt([0, 0, 0, 0], [0, 0, 0, 0]),
      );
      expect(controller.state.moveCount, 1);
      expect(find.text('Safe cell · next 2'), findsOneWidget);
      // The queued 2 then auto-moves the only outside token.
      expect(controller.autoMovePending, isTrue);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(controller.state.moveCount, 2);
      expect(controller.state.currentPlayerIndex, 1);
      expect(find.text('Moved 2'), findsOneWidget);
    });
  });
}
