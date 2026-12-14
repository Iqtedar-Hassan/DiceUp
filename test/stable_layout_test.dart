import 'package:diceup/core/design_system/diceup_theme.dart';
import 'package:diceup/domain/engine/dice_roller.dart';
import 'package:diceup/presentation/navigation/app_routes.dart';
import 'package:diceup/presentation/screens/game_screen.dart';
import 'package:diceup/presentation/widgets/ludo_board.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_providers.dart';

/// Stable board layout: the board's position and size must not
/// change when dice values appear in the queue strip or the
/// status text changes, at supported mobile sizes.
void main() {
  Finder boardFinder() => find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is LudoBoardPainter,
  );

  for (final size in const [
    Size(320, 568),
    Size(360, 640),
    Size(390, 844),
    Size(430, 932),
  ]) {
    testWidgets('board stays put when dice queue appears at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        withTestProviders(
          diceRoller: FixedDiceRoller([6, 6, 4]),
          child: MaterialApp(
            theme: DiceUpTheme.light(),
            home: const GameScreen(
              initialSetup: GameSetup(playerCount: 2, aiSeats: {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final before = tester.getRect(boardFinder());

      // Roll a 6: it collects into the queue strip (which has
      // reserved height) and the status text changes.
      await tester.tap(find.text('Roll dice').last);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final afterFirst = tester.getRect(boardFinder());
      expect(afterFirst, before);

      // Roll again (6 collects too): queue grows, board unmoved.
      await tester.tap(find.text('Roll dice').last);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(boardFinder()), before);
    });
  }
}
