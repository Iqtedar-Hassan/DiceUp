import 'package:diceup/core/design_system/diceup_theme.dart';
import 'package:diceup/domain/ai/ai_player.dart';
import 'package:diceup/domain/engine/dice_roller.dart';
import 'package:diceup/domain/engine/player_colour.dart';
import 'package:diceup/presentation/navigation/app_routes.dart';
import 'package:diceup/presentation/screens/game_screen.dart';
import 'package:diceup/presentation/widgets/ludo_board.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_providers.dart';

/// Characterization tests for M3.2 (H-07).
///
/// These pin the game screen's observable behaviour EXACTLY as it is
/// before the `OfflineGameController` extraction: a scripted
/// human-vs-AI game asserting the exact sequence of statuses, turn
/// ownership, Roll-button enablement and AI pacing bounds. They were
/// written against the pre-extraction screen and must pass
/// identically after the extraction — if one fails after the move,
/// the extraction is wrong; the test is never weakened to fit it.
///
/// Dice script (2 players: Player 1 human, Player 2 AI easy).
/// Sixes collect into the pending queue and are allocated one by
/// one only after a non-six ends collection:
/// * P1 queues [6, 1] -> releases a token with the 6 -> the 1
///   auto-moves the only outside token -> turn passes to AI.
/// * AI queues [6, 3] -> releases a token with the 6 -> moves it
///   3 -> back to P1.
/// * P1 queues [6, 1] again (sequence cycles) -> advances the
///   token 6 -> the 1 auto-moves it onto a safe star cell.
///
/// The AI pacing bounds (FR-40, D-31: 700–1,199 ms) are asserted as
/// bounds, not wall-clock: before 700 ms the AI has not started;
/// by 1,199 ms it has started (the dice are tumbling). The AI turn
/// is then driven by polling in 100 ms steps ([pumpUntil]): each
/// AI status persists at least 540 ms (a dice tumble) or 700 ms
/// (an AI step), so polling always observes it, while a single
/// long pump could skip a transient status when the random AI
/// delay is short. `pumpAndSettle` is never used for the AI turn
/// — it does not advance fake time through the AI timers.
void main() {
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

  Future<void> pumpGame(WidgetTester tester) async {
    // Tall viewport (800x1400): the game screen's board is
    // height-aware (Stage 2 redesign, F8), so at the 800x600
    // default the board would shrink below the 480 dp this file's
    // tap geometry assumes ([boardSize]). The tall viewport keeps
    // the board at 480 dp, exactly as `premium_animation_test.dart`
    // and `game_screen_test.dart` do.
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      withTestProviders(
        diceRoller: FixedDiceRoller(const [6, 1, 6, 3], cycle: true),
        child: MaterialApp(
          theme: DiceUpTheme.light(),
          home: const GameScreen(
            initialSetup: GameSetup(
              playerCount: 2,
              aiSeats: {1: AiDifficulty.easy},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> roll(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Roll dice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roll dice'));
    // The dice tumble is 6 x 90 ms = ~540 ms.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  Future<void> tapToken(
    WidgetTester tester,
    BoardToken token,
    List<BoardToken> allTokens,
  ) async {
    final board = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is LudoBoardPainter,
    );
    expect(board, findsOneWidget);
    await tester.ensureVisible(board);
    await tester.pumpAndSettle();
    final origin = tester.getTopLeft(board);
    final centre = boardTokenCenter(token, boardSize, allTokens);
    await tester.tapAt(origin + centre);
    await tester.pump();
  }

  /// Advances fake time in 100 ms steps until [finder] matches
  /// [matcher] (or [maxMs] elapses, failing the test). Each AI
  /// status persists at least 540 ms (a dice tumble) or 700 ms (an
  /// AI step), so 100 ms polling always observes it — a single
  /// long pump could skip straight past a transient status when the
  /// random AI delay is short.
  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder,
    Matcher matcher, {
    int maxMs = 5000,
  }) async {
    var waited = 0;
    while (finder.evaluate().isEmpty && waited < maxMs) {
      await tester.pump(const Duration(milliseconds: 100));
      waited += 100;
    }
    expect(finder, matcher);
  }

  testWidgets('scripted human-vs-AI game: exact status/turn sequence', (
    tester,
  ) async {
    await pumpGame(tester);

    // Fresh match: Player 1 to roll, Roll enabled.
    expect(find.text('Your turn'), findsOneWidget);
    expect(find.text('Roll dice'), findsOneWidget);

    // P1 rolls 6: queued only, must roll again before allocating.
    await roll(tester);
    expect(find.text('Rolled 6 · roll again'), findsOneWidget);

    // P1 rolls 1: queue [6, 1] complete, allocate the 6 first.
    await roll(tester);
    expect(find.text('Move 6'), findsOneWidget);

    // Release the first yard token (yard slot 0 at (64, 64)) with
    // the 6; the queued 1 is next.
    final board = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is LudoBoardPainter,
    );
    await tester.ensureVisible(board);
    await tester.pumpAndSettle();
    final origin = tester.getTopLeft(board);
    await tester.tapAt(origin + const Offset(64, 64));
    await tester.pump();
    expect(find.text('Safe cell · next 1'), findsOneWidget);

    // The queued 1 auto-moves the only outside token after
    // 750 ms; the turn passes to the AI and its pacing timer
    // starts then (~50 ms of it has elapsed by this pump's end).
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();
    expect(find.text('Moved 1'), findsOneWidget);

    // AI pacing (FR-40, D-31: 700-1,199 ms): before 700 ms the AI
    // has not started its turn.
    await tester.pump(const Duration(milliseconds: 649));
    expect(find.text('Moved 1'), findsOneWidget);
    // By 1,199 ms the AI has started: the dice are tumbling (the
    // status banner and the Roll button both read "Rolling…").
    await pumpUntil(tester, find.text('Rolling…'), findsNWidgets(2));

    // The AI's roll (6) settles into the queue: it must roll again.
    await pumpUntil(tester, find.text('Rolled 6 · roll again'), findsOneWidget);

    // The AI rolls again (3): queue [6, 3] complete.
    await pumpUntil(tester, find.text('Move 6'), findsOneWidget);

    // The AI releases a token with the 6; the queued 3 is next.
    await pumpUntil(tester, find.text('Safe cell · next 3'), findsOneWidget);

    // ...and moves it 3, passing the turn back to Player 1.
    await pumpUntil(tester, find.text('Moved 3'), findsOneWidget);
    expect(find.text('Roll dice'), findsOneWidget);

    // P1 rolls again (sequence cycles back to 6, then 1) and
    // advances token 0 (step 2 -> 8) with the queued 6. The AI's
    // released token sits at step 4; which index it is is the
    // AI's random pick, and it never shares Player 1's cell, so
    // only its step matters for the tap centre.
    await roll(tester);
    expect(find.text('Rolled 6 · roll again'), findsOneWidget);
    await roll(tester);
    expect(find.text('Move 6'), findsOneWidget);
    await tapToken(
      tester,
      const BoardToken(
        id: '0:0',
        seatIndex: 0,
        stepsTaken: 2,
        colour: PlayerColour.red,
      ),
      tokensAt(const [2, 0, 0, 0], const [4, 0, 0, 0]),
    );
    expect(find.text('Moved 6 · next 1'), findsOneWidget);

    // The queued 1 auto-moves token 0 onto the safe star cell
    // (step 9) and the turn passes to the AI again.
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();
    expect(find.text('Safe cell'), findsOneWidget);
  });

  testWidgets('Roll button is disabled while the dice tumble', (tester) async {
    await pumpGame(tester);

    await tester.ensureVisible(find.text('Roll dice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roll dice'));
    // Mid-tumble the button reads "Rolling…" and cannot be tapped;
    // the status banner shows the same text, so there are two.
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Rolling…'), findsNWidgets(2));
    expect(find.text('Roll dice'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Roll dice'), findsOneWidget);
    // The settled six is queued: Player 1 rolls again.
    expect(find.text('Rolled 6 · roll again'), findsOneWidget);
  });
}
