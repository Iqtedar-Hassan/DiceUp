import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/design_system/diceup_colors.dart';
import '../../domain/engine/board.dart';
import '../../domain/engine/player_colour.dart';

/// Ludo board rendering (SDD §6.2, §11.4; SRS CON-01, FR-23).
///
/// The board is a 15x15 grid drawn with [CustomPainter]. Geometry lives
/// here — and only here — so the engine never knows about pixels.
/// The painter derives its logical geometry from the engine's [Board]
/// (M3.5, M-08): safe cells and start cells come from [Board], and
/// tokens are mapped by their chosen colour, not by `seatIndex * 13`
/// — so a colour swap (M2.2) moves the token's whole journey (yard,
/// start cell, home path). The pixel tables ([_trackCells],
/// [_homePaths], [_yardSlots]) stay in presentation as the pixel
/// mapping, guarded by the geometry tests in
/// `test/board_geometry_test.dart`.
///
/// Coordinate contract (agrees with the engine's [Board] in logical
/// track-index space — by derivation from [Board]):
/// * the 52-cell outer track is numbered clockwise from the red start
///   cell (track index 0). Start cells are indices 0 (red), 13 (green),
///   26 (yellow), 39 (blue). Safe cells are the 4 starts plus the 4 star
///   cells at indices 8, 21, 34, 47 (D-15 confirmed) — the painter draws
///   the stars from [safeTrackIndices], which defaults to
///   [Board.safeCells] (M3.5 derives them from [Board]).
/// * a token's [BoardToken.stepsTaken] is 0 in the yard, 1..51 on the
///   outer track (track index = (start + steps - 1) % 52), 52..56 on its
///   five home-path cells, and 57 means centre home (51 + 5 + 1 = 57;
///   the centre is one additional exact step).

/// Token data the board needs. The game screen adapts the engine's
/// [Token] into this. The painter imports only [Board] (pure geometry
/// constants); it never imports the engine's [Token] or game state.
class BoardToken {
  const BoardToken({
    required this.id,
    required this.seatIndex,
    required this.stepsTaken,
    this.colour,
  });

  final String id;
  final int seatIndex;

  /// 0 = yard, 1..57 = progress along the token's path (57 = centre).
  final int stepsTaken;

  /// The token's chosen colour (M2.2). Null means "seat-order
  /// default" — older call sites omit it and render exactly as
  /// before. Deliberately excluded from equality: [boardTokenCenter]
  /// locates tokens by id/seat/steps, while [shouldRepaint] compares
  /// the colour separately so restored matches still repaint.
  final PlayerColour? colour;

  /// The colour this token travels as: its chosen colour, or the
  /// seat-order default when none was chosen (M3.5). All board
  /// mapping keys off this, never off [seatIndex] — so a token whose
  /// seat picked green travels green's path even from seat 0.
  PlayerColour get effectiveColour =>
      colour ?? PlayerColour.values[seatIndex % PlayerColour.values.length];

  // Value equality: [boardTokenCenter] locates a token among its peers
  // with List.indexOf, which needs this (an earlier version silently
  // returned -1 and mapped every yard token to the same slot).
  @override
  bool operator ==(Object other) =>
      other is BoardToken &&
      id == other.id &&
      seatIndex == other.seatIndex &&
      stepsTaken == other.stepsTaken;

  @override
  int get hashCode => Object.hash(id, seatIndex, stepsTaken);
}

/// 15x15-grid position of every track cell, clockwise from red start.
const List<math.Point<int>> _trackCells = [
  math.Point(6, 1),
  math.Point(6, 2),
  math.Point(6, 3),
  math.Point(6, 4),
  math.Point(6, 5),
  math.Point(5, 6),
  math.Point(4, 6),
  math.Point(3, 6),
  math.Point(2, 6),
  math.Point(1, 6),
  math.Point(0, 6),
  math.Point(0, 7),
  math.Point(0, 8),
  math.Point(1, 8),
  math.Point(2, 8),
  math.Point(3, 8),
  math.Point(4, 8),
  math.Point(5, 8),
  math.Point(6, 9),
  math.Point(6, 10),
  math.Point(6, 11),
  math.Point(6, 12),
  math.Point(6, 13),
  math.Point(6, 14),
  math.Point(7, 14),
  math.Point(8, 14),
  math.Point(8, 13),
  math.Point(8, 12),
  math.Point(8, 11),
  math.Point(8, 10),
  math.Point(8, 9),
  math.Point(9, 8),
  math.Point(10, 8),
  math.Point(11, 8),
  math.Point(12, 8),
  math.Point(13, 8),
  math.Point(14, 8),
  math.Point(14, 7),
  math.Point(14, 6),
  math.Point(13, 6),
  math.Point(12, 6),
  math.Point(11, 6),
  math.Point(10, 6),
  math.Point(9, 6),
  math.Point(8, 5),
  math.Point(8, 4),
  math.Point(8, 3),
  math.Point(8, 2),
  math.Point(8, 1),
  math.Point(8, 0),
  math.Point(7, 0),
  math.Point(6, 0),
];

/// Public read-only view of the painter's track table (M3.5): the
/// geometry tests pin the table's properties (52 unique cells, closed
/// loop) through this, so the painter's pixel mapping stays testable
/// without exposing the private table itself.
List<math.Point<int>> get trackCells => _trackCells;

/// Home-path cells drawn for [colour], in travel order (M3.5).
/// Keyed by colour, not seat: a token that picked green travels
/// green's path whatever seat it sits on.
List<math.Point<int>> homePathCells(PlayerColour colour) => _homePaths[colour]!;

/// The last home-path cell for [colour], between the rest of the
/// lane and the centre home. It is a real token cell (step 56);
/// the centre itself is one further exact step (step 57).
math.Point<int> homeApproachCell(PlayerColour colour) =>
    _homePaths[colour]!.last;

/// Home-path cells per colour, in travel order. Exactly
/// [Board.homePathLength] (5) per colour: steps 52..56 are indices
/// 0..4 and step 57 is the centre. Every drawn home-column cell is
/// occupiable — the token walks the whole lane, then takes one
/// exact final step into the centre.
const Map<PlayerColour, List<math.Point<int>>> _homePaths = {
  PlayerColour.red: [
    math.Point(7, 1),
    math.Point(7, 2),
    math.Point(7, 3),
    math.Point(7, 4),
    math.Point(7, 5),
  ],
  PlayerColour.green: [
    math.Point(1, 7),
    math.Point(2, 7),
    math.Point(3, 7),
    math.Point(4, 7),
    math.Point(5, 7),
  ],
  PlayerColour.yellow: [
    math.Point(7, 13),
    math.Point(7, 12),
    math.Point(7, 11),
    math.Point(7, 10),
    math.Point(7, 9),
  ],
  PlayerColour.blue: [
    math.Point(13, 7),
    math.Point(12, 7),
    math.Point(11, 7),
    math.Point(10, 7),
    math.Point(9, 7),
  ],
};

/// Track index → colour for the four start cells, derived from
/// [Board.startCells] (M3.5) so a start-cell change moves the tint
/// with it — no second copy of the mapping lives here.
final Map<int, PlayerColour> _colourByStartCell = {
  for (final entry in Board.startCells.entries) entry.value: entry.key,
};

/// Yard token slots per colour position (2x2 inside each yard),
/// indexed by [PlayerColour.index] (M3.5): the quadrants are fixed
/// colour positions — red top-left, green top-right, yellow
/// bottom-right, blue bottom-left — so a token yards with its
/// colour, not its seat. This coincides with seat order only for
/// the default colour assignment.
const List<List<math.Point<double>>> _yardSlots = [
  [
    math.Point(1.5, 1.5),
    math.Point(1.5, 3.5),
    math.Point(3.5, 1.5),
    math.Point(3.5, 3.5),
  ],
  [
    math.Point(1.5, 10.5),
    math.Point(1.5, 12.5),
    math.Point(3.5, 10.5),
    math.Point(3.5, 12.5),
  ],
  [
    math.Point(10.5, 10.5),
    math.Point(10.5, 12.5),
    math.Point(12.5, 10.5),
    math.Point(12.5, 12.5),
  ],
  [
    math.Point(10.5, 1.5),
    math.Point(10.5, 3.5),
    math.Point(12.5, 1.5),
    math.Point(12.5, 3.5),
  ],
];

/// Screen centre of a token inside a board of [size], using exactly the
/// same grouping math as [LudoBoardPainter] (yard slots, home cluster,
/// stacked tokens share a cell). The game screen uses this for tap
/// hit-testing; the painter never handles input itself.
/// Yard slots group by the token's colour (M3.5), not its seat.
Offset boardTokenCenter(
  BoardToken token,
  Size size,
  List<BoardToken> allTokens, [
  Board board = const Board(),
]) {
  final cell = size.width / 15;
  final cellPos = boardCellForToken(token, board);
  if (token.stepsTaken == 0) {
    // Yard: slot index among this colour's yard tokens, in list order.
    final yardTokens = allTokens
        .where(
          (t) =>
              t.effectiveColour == token.effectiveColour && t.stepsTaken == 0,
        )
        .toList();
    final slotIndex = yardTokens.indexOf(token);
    final slot = _yardSlots[token.effectiveColour.index][slotIndex % 4];
    return Offset((slot.y + 0.5) * cell, (slot.x + 0.5) * cell);
  }
  if (token.stepsTaken >= Board.stepsToHome) {
    return homeWedgeCenter(token, size, allTokens);
  }
  final centre = Offset((cellPos!.y + 0.5) * cell, (cellPos.x + 0.5) * cell);
  final sharing = allTokens
      .where(
        (t) =>
            t.stepsTaken > 0 &&
            t.stepsTaken < Board.stepsToHome &&
            boardCellForToken(t, board) == cellPos,
      )
      .toList();
  if (sharing.length == 1) return centre;
  final i = sharing.indexOf(token);
  return centre + stackOffset(i, sharing.length, cell);
}

/// Centre of a finished token inside its mapped centre wedge:
/// Red finishes in the left (blue) wedge, Green in the top (red),
/// Yellow in the right (green), Blue in the bottom (yellow) — the
/// same own-colour mapping as [Board.centralExitColours]. Up to four tokens
/// of one colour sit in a small 2x2 cluster inside the wedge, so a
/// finished token visibly rests in the section it entered.
Offset homeWedgeCenter(
  BoardToken token,
  Size size,
  List<BoardToken> allTokens,
) {
  final cell = size.width / 15;
  final centre = Offset(size.width / 2, size.height / 2);
  final sameColour = allTokens
      .where(
        (t) =>
            t.effectiveColour == token.effectiveColour &&
            t.stepsTaken >= Board.stepsToHome,
      )
      .toList();
  final i = sameColour.indexOf(token);
  final slot = Offset(
    (i % 2 == 0 ? -1 : 1) * cell * 0.34,
    (i < 2 ? -1 : 1) * cell * 0.34,
  );
  final wedgeOffset = switch (token.effectiveColour) {
    PlayerColour.red => Offset(-cell * 0.95, 0),
    PlayerColour.green => Offset(0, -cell * 0.95),
    PlayerColour.yellow => Offset(cell * 0.95, 0),
    PlayerColour.blue => Offset(0, cell * 0.95),
  };
  return centre + wedgeOffset + slot;
}

/// Offset of one token among [count] sharing a cell (M3 premium,
/// research §2.2.5 — flutter_ludo fan-out). Two tokens keep the
/// existing horizontal fan; 3+ fan into a tiny 2x2 cluster inside
/// the cell, so no token is pushed outside it. Beyond 4 tokens the
/// slots repeat (overlap rather than leave the cell) — 5+ tokens on
/// one cell needs a capture to have failed, which the engine
/// forbids on non-safe cells, and safe cells cap at 4 same-colour
/// tokens plus visitors in practice.
Offset stackOffset(int index, int count, double cell) {
  if (count <= 1) return Offset.zero;
  if (count == 2) return Offset((index - 0.5) * cell * 0.4, 0);
  final dx = (index % 2 == 0 ? -1 : 1) * cell * 0.22;
  final dy = (index < 2 ? -1 : 1) * cell * 0.22;
  return Offset(dx, dy);
}

/// Grid cell of a token, or null when the token is in the yard or home.
/// Maps by the token's colour (M3.5), mirroring the engine's
/// [Board.cellAt] exactly: track index = (start + steps - 1) % 52,
/// home-path index = steps - 52 for steps 52..56, centre at 57.
math.Point<double>? boardCellForToken(
  BoardToken token, [
  Board board = const Board(),
]) {
  final colour = token.effectiveColour;
  if (token.stepsTaken <= 0) return null; // yard — handled by _yardSlots
  if (token.stepsTaken <= Board.lastTrackStep) {
    final cell =
        _trackCells[(board.startCell(colour) + token.stepsTaken - 1) %
            Board.trackSize];
    return math.Point(cell.x.toDouble(), cell.y.toDouble());
  }
  if (token.stepsTaken <= Board.lastTrackStep + Board.homePathLength) {
    final cell = _homePaths[colour]![token.stepsTaken - 52];
    return math.Point(cell.x.toDouble(), cell.y.toDouble());
  }
  return null; // home — centre
}

class LudoBoardPainter extends CustomPainter {
  LudoBoardPainter({
    required this.tokens,
    required this.legalTokenIds,
    required this.currentSeat,
    this.board = const Board(),
    this.safeTrackIndices = Board.safeCells,
    // Legal-move pulse (M2.7, CON-01): 0..1, driven by the game
    // screen's 1,200 ms pulse controller — one cycle per legal-move
    // appearance — the legal ring's radius grows and its alpha fades
    // as [pulse] rises. Defaults to 0, which renders exactly the
    // static ring M2.3 drew, so existing call sites and tests keep
    // working.
    this.pulse = 0.0,
    // Token-hop override (M2.7, re-driven per cell in M3): while a
    // step sequence is in flight the screen animates one token's
    // *rendered* centre between two adjacent cells and passes it
    // here, one segment per step. The engine state is already final
    // — this only moves the drawing, never the game. Both null
    // means "draw every token at its computed centre". [hopScale]
    // is the per-step lift (1.0 at rest, ~1.12 mid-step).
    this.hopTokenId,
    this.hopCenter,
    this.hopScale = 1.0,
    // Capture-return override (M3 premium, research §2.3): while a
    // capture animation is in flight the captured token is drawn
    // at [captureCenter] — an arc from its cell to its yard slot —
    // at [captureScale] and [captureOpacity] (lift → shrink/fade →
    // arc → pop-in). The engine state is already final (the token
    // is in the yard); this only animates the return.
    this.captureTokenId,
    this.captureCenter,
    this.captureScale = 1.0,
    this.captureOpacity = 1.0,
    // Last-moved highlight (M3 premium, research §2.2.6): after a
    // move settles, a thin teal ring is drawn under the moved
    // token at [lastMovedOpacity] (1.0 → 0.0 over ~1.5 s), so
    // "where did it just go" is answerable after a fast AI move.
    // Null id (or 0.0 opacity) draws no ring.
    this.lastMovedTokenId,
    this.lastMovedOpacity = 0.0,
    // Illegal-tap shake (M3 premium, research §2.5.4): a tapped
    // token that cannot move shakes by [shakeOffset] (±1.5 dp,
    // two oscillations over ~150 ms). Null id draws no shake.
    this.shakeTokenId,
    this.shakeOffset = Offset.zero,
    // Dice value the legal tokens would move by (head of the pending
    // queue). Drawn as a small badge on each legal token so the
    // player sees exactly which die a tap would spend.
    this.legalMoveValue,
  });

  final List<BoardToken> tokens;
  final Set<String> legalTokenIds;
  final int currentSeat;

  /// The engine board this painter derives its logical geometry from
  /// (M3.5, M-08): start cells, safe cells and the home-path length.
  final Board board;
  final Set<int> safeTrackIndices;
  final double pulse;
  final String? hopTokenId;
  final Offset? hopCenter;
  final double hopScale;
  final String? captureTokenId;
  final Offset? captureCenter;
  final double captureScale;
  final double captureOpacity;
  final String? lastMovedTokenId;
  final double lastMovedOpacity;
  final String? shakeTokenId;
  final Offset shakeOffset;
  final int? legalMoveValue;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 15;
    final boardPaint = Paint()..style = PaintingStyle.fill;
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..color = DiceUpColors.border
      ..strokeWidth = 1;

    // Board background: warm ivory (Stage 2 redesign, F2) — the
    // board reads as an object on the navy table field, not a
    // white square on grey.
    boardPaint.color = DiceUpColors.surface;
    canvas.drawRect(Offset.zero & size, boardPaint);

    // Yards (premium pass): the coloured quadrant keeps its flat
    // base, and the ivory inner panel becomes a rounded plate with a
    // thin outline in the player colour — the classic "yard plate"
    // look. The plate still spans the same area (the same 1.1-cell
    // deflate), so the fixed yard token slots sit exactly where they
    // did and the geometry is untouched.
    for (var seat = 0; seat < 4; seat++) {
      final yardRect = _yardRect(seat, cell);
      boardPaint.color = DiceUpColors.playerColor(seat);
      canvas.drawRect(yardRect, boardPaint);
      final innerRRect = RRect.fromRectAndRadius(
        yardRect.deflate(cell * 1.1),
        Radius.circular(cell * 0.45),
      );
      boardPaint.color = DiceUpColors.surface;
      canvas.drawRRect(innerRRect, boardPaint);
      canvas.drawRRect(
        innerRRect,
        Paint()
          ..color = DiceUpColors.playerColor(seat).withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    // Current-seat yard glow (Stage 2 turn system, F3): a teal
    // outline around the current player's yard only, drawn from
    // [currentSeat] — the board-anchored turn signal, in the
    // action colour regardless of seat, so the signal is "this
    // seat's turn", not "this colour is special". The quadrant is
    // the current player's COLOUR quadrant, not their seat
    // quadrant: yards are colour-keyed positions (M3.5), so after
    // a colour swap the seat-order quadrant is the wrong yard —
    // e.g. seat 0 playing blue yards bottom-left, and a glow
    // around the top-left (red) yard would mark the wrong player.
    var currentColourIndex = currentSeat;
    for (final token in tokens) {
      if (token.seatIndex == currentSeat) {
        currentColourIndex = token.effectiveColour.index;
        break;
      }
    }
    canvas.drawRect(
      _yardRect(currentColourIndex, cell).deflate(1),
      Paint()
        ..color = DiceUpColors.teal
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    // Track + home-path cells.
    for (var i = 0; i < 52; i++) {
      _drawCell(canvas, _trackCells[i], cell, gridPaint, boardPaint, i);
    }
    for (final colour in PlayerColour.values) {
      // Final lanes carry the player's own colour at full strength:
      // Red's lane is red, Green's green, Yellow's yellow, Blue's
      // blue — the lane flows into the centre arrow/section of the
      // same colour (Board.centralExitColours).
      boardPaint.color = DiceUpColors.forColour(
        board.centralExitColour(colour),
      );
      for (final cellPos in _homePaths[colour]!) {
        canvas.drawRRect(_cellRRect(cellPos, cell), boardPaint);
        canvas.drawRRect(_cellRRect(cellPos, cell), gridPaint);
      }
    }

    // Centre home: four triangles, one per seat.
    _drawCentre(canvas, size, cell);

    // Tokens, grouped by cell so stacked tokens share visibly.
    final byCell = <String, List<BoardToken>>{};
    for (final token in tokens) {
      final cellPos = boardCellForToken(token, board);
      final key = cellPos == null
          ? (token.stepsTaken == 0
                ? 'yard-${token.effectiveColour.index}'
                : 'home')
          : '${cellPos.x},${cellPos.y}';
      (byCell[key] ??= []).add(token);
    }
    byCell.forEach((key, group) {
      if (key.startsWith('yard-')) {
        final colourIndex = int.parse(key.split('-').last);
        for (var i = 0; i < group.length; i++) {
          final slot = _yardSlots[colourIndex][i % 4];
          _drawToken(
            canvas,
            _centreFor(
              group[i],
              Offset((slot.y + 0.5) * cell, (slot.x + 0.5) * cell),
            ),
            cell,
            group[i],
            scale: _scaleFor(group[i]),
            opacity: _opacityFor(group[i]),
          );
        }
      } else if (key == 'home') {
        // Finished tokens rest in their mapped centre wedge.
        for (var i = 0; i < group.length; i++) {
          _drawToken(
            canvas,
            _centreFor(group[i], homeWedgeCenter(group[i], size, tokens)),
            cell,
            group[i],
            scale: _scaleFor(group[i]),
            opacity: _opacityFor(group[i]),
          );
        }
      } else {
        final parts = key.split(',');
        final centre = Offset(
          (double.parse(parts[1]) + 0.5) * cell,
          (double.parse(parts[0]) + 0.5) * cell,
        );
        for (var i = 0; i < group.length; i++) {
          final offset = stackOffset(i, group.length, cell);
          _drawToken(
            canvas,
            _centreFor(group[i], centre + offset),
            cell,
            group[i],
            scale: _scaleFor(group[i]),
            opacity: _opacityFor(group[i]),
          );
        }
      }
    });
  }

  /// The centre a token is drawn at: the step override when this is
  /// the moving token and a step is in flight, the capture override
  /// when this is the captured token, the shake offset when this is
  /// the illegally tapped token, else the computed centre. The
  /// overrides are rendering-only — the token's engine position
  /// (and the hit-test geometry in [boardTokenCenter]) already sit
  /// at the destination cell.
  Offset _centreFor(BoardToken token, Offset computed) {
    final hop = hopCenter;
    if (hop != null && token.id == hopTokenId) return hop;
    final capture = captureCenter;
    if (capture != null && token.id == captureTokenId) return capture;
    if (token.id == shakeTokenId) return computed + shakeOffset;
    return computed;
  }

  /// The draw scale for a token: the per-step lift for the moving
  /// token, the shrink/pop for the captured token, a slight lift
  /// (~1.06) for a legal token at rest — so a legal token reads as
  /// a piece that can be picked up even after the one-shot pulse
  /// has finished — and 1.0 otherwise.
  double _scaleFor(BoardToken token) {
    if (token.id == hopTokenId && hopCenter != null) return hopScale;
    if (token.id == captureTokenId && captureCenter != null) {
      return captureScale;
    }
    if (legalTokenIds.contains(token.id)) return 1.06;
    return 1.0;
  }

  /// The draw opacity for a token: the fade for the captured token,
  /// 1.0 otherwise.
  double _opacityFor(BoardToken token) {
    if (token.id == captureTokenId && captureCenter != null) {
      return captureOpacity;
    }
    return 1.0;
  }

  Rect _yardRect(int seat, double cell) {
    return switch (seat) {
      0 => Rect.fromLTWH(0, 0, 6 * cell, 6 * cell),
      1 => Rect.fromLTWH(9 * cell, 0, 6 * cell, 6 * cell),
      2 => Rect.fromLTWH(9 * cell, 9 * cell, 6 * cell, 6 * cell),
      _ => Rect.fromLTWH(0, 9 * cell, 6 * cell, 6 * cell),
    };
  }

  Rect _cellRect(math.Point<int> cellPos, double cell) =>
      Rect.fromLTWH(cellPos.y * cell, cellPos.x * cell, cell, cell);

  /// The same cell rect as [_cellRect], with softly rounded corners
  /// (premium pass): every cell fill and outline is drawn as a rounded
  /// rectangle so the track reads as a crafted path rather than a raw
  /// grid. Purely visual — the rect and its centre are identical, so
  /// the geometry contract ([boardCellForToken]/[boardTokenCenter]) is
  /// untouched.
  RRect _cellRRect(math.Point<int> cellPos, double cell) =>
      RRect.fromRectAndRadius(
        _cellRect(cellPos, cell),
        Radius.circular(cell * 0.12),
      );

  void _drawCell(
    Canvas canvas,
    math.Point<int> cellPos,
    double cell,
    Paint gridPaint,
    Paint fillPaint,
    int trackIndex,
  ) {
    final rect = _cellRect(cellPos, cell);
    final rrect = _cellRRect(cellPos, cell);
    // Start cells get their seat colour at FULL strength (Stage 2,
    // F2 — the audit found them at 0.35 alpha), looked up from
    // [Board] (M3.5) — never `trackIndex ~/ 13`. A start cell is
    // also a safe cell, so it keeps its star: a white star with a
    // navy outline, readable on every player colour including
    // yellow (white on yellow is 2.38:1; the navy outline is what
    // separates the star from the yellow fill).
    final startColour = _colourByStartCell[trackIndex];
    if (startColour != null) {
      fillPaint.color = DiceUpColors.forColour(startColour);
      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect, gridPaint);
      _drawStar(
        canvas,
        rect.center,
        cell * 0.28,
        Paint()..color = Colors.white,
        outline: Paint()
          ..color = DiceUpColors.navy
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      return;
    }
    if (safeTrackIndices.contains(trackIndex)) {
      // Safe cells (Stage 2, F2): the audit's amber star on
      // amberLight measured 2.86:1. The fill is now the ivory
      // board surface and the star is amber on it (3.19:1 — above
      // the 3:1 floor for a non-text marker), reinforced by an
      // amber ring around the cell, so the safe marker no longer
      // depends on a pale fill.
      fillPaint.color = DiceUpColors.surface;
      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect.deflate(0.75),
          Radius.circular(cell * 0.12),
        ),
        Paint()
          ..color = DiceUpColors.amber
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      _drawStar(
        canvas,
        rect.center,
        cell * 0.28,
        Paint()..color = DiceUpColors.amber,
      );
    } else {
      fillPaint.color = DiceUpColors.surface;
      canvas.drawRRect(rrect, fillPaint);
    }
    canvas.drawRRect(rrect, gridPaint);
  }

  void _drawStar(
    Canvas canvas,
    Offset centre,
    double radius,
    Paint paint, {
    Paint? outline,
  }) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.45;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final point = centre + Offset(math.cos(angle) * r, math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
    if (outline != null) canvas.drawPath(path, outline);
  }

  void _drawCentre(Canvas canvas, Size size, double cell) {
    final centre = Offset(size.width / 2, size.height / 2);
    final half = 1.5 * cell;
    final corners = [
      centre + Offset(-half, -half),
      centre + Offset(half, -half),
      centre + Offset(half, half),
      centre + Offset(-half, half),
    ];
    for (var seat = 0; seat < 4; seat++) {
      final path = Path()
        ..moveTo(centre.dx, centre.dy)
        ..lineTo(corners[seat].dx, corners[seat].dy)
        ..lineTo(corners[(seat + 1) % 4].dx, corners[(seat + 1) % 4].dy)
        ..close();
      // Wedges are drawn top, right, bottom, left; those lane entries
      // are green, yellow, blue, red respectively, and each wedge is
      // coloured to match its lane/player (top green, right yellow,
      // bottom blue, left red).
      final laneColour = PlayerColour.values[(seat + 1) % 4];
      final exitColour = board.centralExitColour(laneColour);
      canvas.drawPath(
        path,
        Paint()..color = DiceUpColors.forColour(exitColour),
      );
      // A thin ivory seam between the triangles, so the four
      // home colours read as four pieces meeting in the centre
      // rather than one flat block.
      canvas.drawPath(
        path,
        Paint()
          ..color = DiceUpColors.surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    // Home medallion (premium pass): a small ivory disc with a gold
    // ring at the exact centre — the finishing eye of the board, in
    // the sparing gold accent. It is drawn beneath the tokens: home
    // tokens cluster across the centre and cover it as they arrive,
    // exactly as before.
    canvas.drawCircle(
      centre,
      cell * 0.42,
      Paint()..color = DiceUpColors.surface,
    );
    canvas.drawCircle(
      centre,
      cell * 0.42,
      Paint()
        ..color = DiceUpColors.gold.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _drawToken(
    Canvas canvas,
    Offset centre,
    double cell,
    BoardToken token, {
    double scale = 1.0,
    double opacity = 1.0,
  }) {
    // The token dot takes the player's *chosen* colour (M2.2); the
    // board geometry itself (yards, start cells, home paths) is
    // keyed by colour too (M3.5) — the quadrants are fixed colour
    // positions, and a token's yard, start cell and home path all
    // follow its colour.
    final color = token.colour == null
        ? DiceUpColors.playerColor(token.seatIndex)
        : DiceUpColors.forColour(token.colour!);
    final radius = cell * 0.36 * scale;
    // Legal-move highlight: amber ring + slight lift (FR-17). The
    // ring pulses with [pulse] (M2.7): its radius grows and its
    // alpha fades as the pulse rises; at pulse 0 it is the static
    // ring as before.
    if (legalTokenIds.contains(token.id)) {
      canvas.drawCircle(
        centre,
        radius + 3 + pulse * 2.5,
        Paint()
          ..color = DiceUpColors.amber.withValues(alpha: 1.0 - pulse * 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
    // Last-moved highlight (M3 premium, §2.2.6): a thin teal ring
    // under the moved token, fading with [lastMovedOpacity]. It is
    // drawn for the token the screen names, never for a token that
    // is currently stepping or being captured (those carry their
    // own overrides).
    if (token.id == lastMovedTokenId &&
        lastMovedOpacity > 0.0 &&
        token.id != hopTokenId &&
        token.id != captureTokenId) {
      canvas.drawCircle(
        centre,
        radius + 3,
        Paint()
          ..color = DiceUpColors.teal.withValues(alpha: lastMovedOpacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    // Token body. Shape differs per seat so players are distinguishable
    // by more than colour (NFR-08): circle, square, diamond, triangle.
    // Depth (Stage 2, F2): a soft offset shadow under the piece and
    // a small top-left highlight, so tokens read as game pieces
    // sitting on the board rather than flat dots — a subtle
    // top-light edge only, no bevel or texture. The shadow and
    // highlight follow the token's scale and opacity, so a hopping
    // or captured token keeps its depth through the animation.
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.18 * opacity);
    final highlight = Paint()
      ..color = Colors.white.withValues(alpha: 0.30 * opacity);
    final shadowCentre = centre + Offset(0, radius * 0.18);
    final fill = Paint()..color = color.withValues(alpha: opacity);
    final edge = Paint()
      ..color = Colors.white.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    // Builds the token's shape path for the given centre/radius,
    // so the shadow, fill, edge and highlight all share one shape.
    Path shapePath(Offset at, double r) {
      switch (token.seatIndex % 4) {
        case 1:
          return Path()..addRect(Rect.fromCircle(center: at, radius: r * 0.92));
        case 2:
          return Path()
            ..moveTo(at.dx, at.dy - r)
            ..lineTo(at.dx + r, at.dy)
            ..lineTo(at.dx, at.dy + r)
            ..lineTo(at.dx - r, at.dy)
            ..close();
        case 3:
          return Path()
            ..moveTo(at.dx, at.dy - r)
            ..lineTo(at.dx + r, at.dy + r * 0.8)
            ..lineTo(at.dx - r, at.dy + r * 0.8)
            ..close();
        default:
          return Path()..addOval(Rect.fromCircle(center: at, radius: r));
      }
    }

    canvas.drawPath(shapePath(shadowCentre, radius * 0.95), shadow);
    canvas.drawPath(shapePath(centre, radius), fill);
    canvas.drawPath(shapePath(centre, radius), edge);
    canvas.drawCircle(
      centre + Offset(-radius * 0.32, -radius * 0.32),
      radius * 0.26,
      highlight,
    );
    // Current-player marker (Stage 2 turn system, F3): the old
    // small white dot inside the token is gone. A token of the
    // current player now carries a teal ring — the same action
    // colour as the yard glow, the banner accent and the chip
    // turn badge — so the turn signal is one system in three
    // places, and the marker is a ring + shape cue (the token's
    // own shape), never colour alone.
    if (token.seatIndex == currentSeat) {
      canvas.drawCircle(
        centre,
        radius + 1.5,
        Paint()
          ..color = DiceUpColors.teal.withValues(alpha: opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    // Move-value badge on legal tokens: the head die value this
    // token would spend if tapped, so sequential allocation is
    // unambiguous when several dice are queued.
    final moveValue = legalMoveValue;
    if (moveValue != null && legalTokenIds.contains(token.id)) {
      final badgeCentre = centre + Offset(radius * 0.85, -radius * 0.85);
      final badgeRadius = cell * 0.21;
      canvas.drawCircle(
        badgeCentre,
        badgeRadius,
        Paint()..color = DiceUpColors.navy.withValues(alpha: opacity),
      );
      canvas.drawCircle(
        badgeCentre,
        badgeRadius,
        Paint()
          ..color = Colors.white.withValues(alpha: opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      final textPainter = TextPainter(
        text: TextSpan(
          text: '$moveValue',
          style: TextStyle(
            color: Colors.white.withValues(alpha: opacity),
            fontSize: cell * 0.26,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        badgeCentre - Offset(textPainter.width / 2, textPainter.height / 2),
      );
    }
  }

  /// Content-based repaint (M2.7, NFR-02): the board repaints only
  /// when what it draws actually changed. The old version compared
  /// the token list and the legal-move set by identity, so a new
  /// list (which the screen builds on every rebuild) always
  /// repainted. [BoardToken] implements value equality for position
  /// lookup, and the chosen colour is compared separately below.
  @override
  bool shouldRepaint(covariant LudoBoardPainter oldDelegate) {
    return oldDelegate.currentSeat != currentSeat ||
        oldDelegate.board != board ||
        oldDelegate.pulse != pulse ||
        oldDelegate.hopTokenId != hopTokenId ||
        oldDelegate.hopCenter != hopCenter ||
        oldDelegate.hopScale != hopScale ||
        oldDelegate.captureTokenId != captureTokenId ||
        oldDelegate.captureCenter != captureCenter ||
        oldDelegate.captureScale != captureScale ||
        oldDelegate.captureOpacity != captureOpacity ||
        oldDelegate.lastMovedTokenId != lastMovedTokenId ||
        oldDelegate.lastMovedOpacity != lastMovedOpacity ||
        oldDelegate.shakeTokenId != shakeTokenId ||
        oldDelegate.shakeOffset != shakeOffset ||
        oldDelegate.legalMoveValue != legalMoveValue ||
        !_tokenListsEqual(oldDelegate.tokens, tokens) ||
        !setEquals(oldDelegate.legalTokenIds, legalTokenIds) ||
        !setEquals(oldDelegate.safeTrackIndices, safeTrackIndices);
  }
}

bool _tokenListsEqual(List<BoardToken> a, List<BoardToken> b) {
  if (!listEquals(a, b)) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].colour != b[i].colour) return false;
  }
  return true;
}
