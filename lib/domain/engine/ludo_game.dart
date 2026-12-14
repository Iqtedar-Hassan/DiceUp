import '../ai/ai_player.dart';
import 'board.dart';
import 'dice_roller.dart';
import 'game_state.dart';
import 'move.dart';
import 'player.dart';
import 'ruleset_config.dart';
import 'token.dart';

/// The offline Ludo match aggregate (SDD §6, SRS FR-15..FR-32).
///
/// Pure Dart: no Flutter, storage or network dependency (SRS NFR-26).
/// Every transition is atomic — it either applies fully to a new
/// immutable [GameState] or throws before changing anything (FR-21).
///
/// Turn flow (SDD §6.4, sequential dice allocation):
/// a turn first *collects* its dice — every six (with the extra-turn
/// rule on) appends to the pending queue and the player rolls again
/// before any token moves, so a third consecutive six cancels the
/// whole sequence with the board untouched (BR-07). A non-six ends
/// collection; the player then allocates the queued dice one at a
/// time, choosing a token for the head die, moving immediately, and
/// repeating with legal moves recomputed after every allocation.
/// Dice are never summed and never pre-allocated. A capture or a
/// token reaching home earns a bonus roll sequence after the queue
/// empties, unless the die used was a six that already granted the
/// next queued die (no stacking). A queued die with no legal move
/// is skipped and allocation continues with the next die (BR-13).
class LudoGame {
  LudoGame._(
    this._state, {
    required this.board,
    required this.ruleset,
    required this._diceRoller,
  });

  /// Starts a new match (SDD §6.3).
  ///
  /// Validates: 2–4 seats, distinct colours, at least one human seat
  /// (BR-01, FR-14) and a valid ruleset. Throws [InvalidMatchConfig]
  /// or [InvalidRulesetConfig]; no match is created on failure.
  ///
  /// AI seats are built as [AiPlayer]s carrying the seat's
  /// difficulty (M1.6): a plain [Player] of type AI would lose the
  /// difficulty on the first [Player.copyWith] and snapshots written
  /// from the live match would resume every AI seat as easy.
  factory LudoGame.newMatch({
    required List<SeatConfig> seats,
    RulesetConfig ruleset = const RulesetConfig(),
    DiceRoller? diceRoller,
    Board board = const Board(),
  }) {
    ruleset.validate();
    if (seats.length < 2 || seats.length > 4) {
      throw const InvalidMatchConfig('A match needs 2–4 players (FR-13).');
    }
    final colours = seats.map((s) => s.colour).toSet();
    if (colours.length != seats.length) {
      throw const InvalidMatchConfig(
        'Each player needs a distinct colour (BR-01).',
      );
    }
    if (seats.every((s) => s.type != PlayerType.human)) {
      throw const InvalidMatchConfig(
        'A match needs at least one human seat (FR-14).',
      );
    }
    final players = List<Player>.generate(seats.length, (i) {
      final seat = seats[i];
      if (seat.type == PlayerType.ai) {
        return AiPlayer(
          index: i,
          name: seat.name,
          colour: seat.colour,
          difficulty: seat.difficulty ?? AiDifficulty.easy,
        );
      }
      return Player(
        index: i,
        name: seat.name,
        colour: seat.colour,
        type: seat.type,
      );
    });
    final state = GameState.initial(players: players, ruleset: ruleset);
    return LudoGame._(
      state,
      board: board,
      ruleset: ruleset,
      diceRoller: diceRoller ?? RandomDiceRoller(),
    );
  }

  /// Builds a game around an existing [state] — used by snapshot
  /// restore and by tests / rule-vector harnesses that need an exact
  /// board position (SDD §6.9). The state's ruleset version must
  /// match [ruleset].
  factory LudoGame.fromState(
    GameState state, {
    RulesetConfig? ruleset,
    DiceRoller? diceRoller,
    Board board = const Board(),
  }) {
    // Default to the snapshot's own frozen ruleset so a resumed match
    // keeps its variant rules; an explicit [ruleset] must agree with
    // the snapshot version.
    final effective = ruleset ?? state.ruleset;
    effective.validate();
    if (state.rulesetVersion != effective.version) {
      throw ArgumentError(
        'Snapshot ruleset ${state.rulesetVersion} does not match '
        'ruleset ${effective.version}.',
      );
    }
    return LudoGame._(
      state,
      board: board,
      ruleset: effective,
      diceRoller: diceRoller ?? RandomDiceRoller(),
    );
  }

  final Board board;
  final RulesetConfig ruleset;
  final DiceRoller _diceRoller;

  GameState _state;

  /// The current immutable snapshot. Observers (UI, AI, resume)
  /// must treat it as read-only.
  GameState get state => _state;

  List<Player> get players => _state.players;
  Player get currentPlayer => _state.currentPlayer;
  int get currentPlayerIndex => _state.currentPlayerIndex;
  bool get isFinished => _state.isFinished;
  int? get winnerIndex => _state.winnerIndex;
  Player? get winner =>
      winnerIndex == null ? null : _state.players[winnerIndex!];

  /// Rolls one die for the active player (FR-15, BR-02, BR-03).
  ///
  /// Only the active player may roll, and only while a roll is
  /// pending; otherwise throws [StateError] with state unchanged.
  /// Returns the value (1..6). After the call, inspect [state]:
  /// * `phase == awaitingRoll` with non-empty `pendingDice` — a six
  ///   joined the queue; roll again before allocating anything;
  /// * `phase == awaitingMove` — allocate `pendingDice.first` by
  ///   choosing one of [legalMoves];
  /// * `phase == awaitingRoll`, empty queue, player changed — the
  ///   sequence was cancelled by a third six (BR-07) or every queued
  ///   die was skipped for lack of a legal move (BR-13).
  int rollDice() {
    if (_state.isFinished) {
      throw StateError('Cannot roll: the match is finished.');
    }
    if (_state.phase != TurnPhase.awaitingRoll) {
      throw StateError('Cannot roll: a roll is already outstanding.');
    }
    final value = _diceRoller.roll();
    if (value < 1 || value > 6) {
      throw StateError('DiceRoller returned an invalid value: $value.');
    }

    final consecutive = value == 6 ? _state.consecutiveSixes + 1 : 0;
    final isThirdSix =
        value == 6 &&
        ruleset.maxConsecutiveSixes > 0 &&
        consecutive >= ruleset.maxConsecutiveSixes;

    if (isThirdSix) {
      // BR-07: three consecutive sixes cancel the ENTIRE sequence.
      // No die of this sequence has been allocated yet (collection
      // precedes allocation), so the board is untouched; the queued
      // dice and any owed bonus rolls are discarded and the turn
      // passes.
      _state = _advancedTurn(lastRoll: value, lastRollWasThirdSix: true);
      return value;
    }

    final queue = [..._state.pendingDice, value];
    final collectsMore = value == 6 && ruleset.extraTurnOnSix;
    if (collectsMore) {
      _state = _state.copyWith(
        phase: TurnPhase.awaitingRoll,
        lastRoll: value,
        pendingDice: List<int>.unmodifiable(queue),
        consecutiveSixes: consecutive,
        lastRollWasThirdSix: false,
        lastRollHadNoLegalMove: false,
        lastSkippedDice: const [],
      );
      return value;
    }

    // Collection ended: allocate sequentially, skipping any head die
    // that offers no legal move.
    final settled = _state.copyWith(
      phase: TurnPhase.awaitingMove,
      lastRoll: queue.first,
      pendingDice: List<int>.unmodifiable(queue),
      consecutiveSixes: consecutive,
      lastRollWasThirdSix: false,
      lastRollHadNoLegalMove: false,
      lastSkippedDice: const [],
    );
    _state = _normaliseQueue(settled);
    return value;
  }

  /// Skips queued head dice that offer no legal move (BR-13) and
  /// resolves the turn when the queue empties: an owed bonus roll
  /// keeps the same player rolling, otherwise the turn passes.
  /// [state] must be in `awaitingMove` with the board already updated.
  GameState _normaliseQueue(GameState state) {
    var current = state;
    final skipped = <int>[];
    while (current.pendingDice.isNotEmpty) {
      final head = current.pendingDice.first;
      final moves = legalMovesFor(current, head, ruleset, board);
      if (moves.isNotEmpty) break;
      skipped.add(head);
      current = current.copyWith(
        pendingDice: List<int>.unmodifiable(current.pendingDice.sublist(1)),
        usedDice: List<int>.unmodifiable([...current.usedDice, head]),
      );
    }
    if (current.pendingDice.isNotEmpty) {
      return current.copyWith(
        phase: TurnPhase.awaitingMove,
        lastRoll: current.pendingDice.first,
        lastSkippedDice: List<int>.unmodifiable(skipped),
        lastRollHadNoLegalMove: false,
      );
    }
    // Queue exhausted.
    if (current.bonusRolls > 0) {
      return current.copyWith(
        phase: TurnPhase.awaitingRoll,
        lastRoll: 0,
        usedDice: const [],
        bonusRolls: current.bonusRolls - 1,
        consecutiveSixes: 0,
        lastSkippedDice: List<int>.unmodifiable(skipped),
        lastRollHadNoLegalMove: skipped.isNotEmpty,
      );
    }
    return _advancedTurn(
      from: current,
      lastRoll: skipped.isEmpty ? current.lastRoll : skipped.last,
      lastRollHadNoLegalMove: skipped.isNotEmpty,
      lastSkippedDice: skipped,
    );
  }

  /// Legal moves for the head die of the pending queue (FR-16).
  /// Empty unless the phase is [TurnPhase.awaitingMove].
  List<Move> legalMoves() {
    if (_state.phase != TurnPhase.awaitingMove) return const [];
    return legalMovesFor(_state, _state.lastRoll, ruleset, board);
  }

  /// Pure legal-move computation, shared by the engine and the
  /// AI (FR-35) and usable standalone in rule-vector tests.
  static List<Move> legalMovesFor(
    GameState state,
    int roll,
    RulesetConfig ruleset,
    Board board,
  ) {
    final player = state.currentPlayer;
    final moves = <Move>[];
    for (final token in player.tokens) {
      final canMove = token.canMove(
        roll,
        releaseRolls: ruleset.releaseRolls,
        exactFinish: ruleset.exactFinish,
      );
      if (canMove) {
        moves.add(Move(playerIndex: player.index, tokenIndex: token.index));
      }
    }
    return moves;
  }

  /// Applies one move atomically (FR-17, SDD §6.5, Algorithm 1).
  ///
  /// Throws [StateError] if no move is pending and [ArgumentError]
  /// if [move] is not in [legalMoves] — in both cases the state is
  /// unchanged (FR-21). On success returns a [MoveResult]
  /// describing exactly what happened (captures, extra turn, winner).
  MoveResult applyMove(Move move) {
    if (_state.isFinished) {
      throw StateError('Cannot move: the match is finished.');
    }
    if (_state.phase != TurnPhase.awaitingMove) {
      throw StateError('Cannot move: roll the dice first.');
    }
    if (move.playerIndex != _state.currentPlayerIndex) {
      throw ArgumentError('Cannot move: it is not that player\'s turn.');
    }
    final legal = legalMoves();
    if (!legal.contains(move)) {
      throw ArgumentError('Illegal move: $move is not a legal move.');
    }

    final player = _state.currentPlayer;
    final token = player.tokens[move.tokenIndex];
    final fromSteps = token.stepsTaken;
    // A release spends the roll entering the board: the token lands
    // on its start cell (step 1), it does not advance by the roll
    // (BR-04). Any other move advances by exactly the roll (BR-05).
    final dieValue = _state.pendingDice.first;
    var toSteps = token.isInYard ? 1 : fromSteps + dieValue;
    if (!ruleset.exactFinish && toSteps > Board.stepsToHome) {
      toSteps = Board.stepsToHome; // Non-exact variant: overshoot lands home.
    }

    // BR-08: capture opponent tokens on the landing cell, unless it
    // is a safe cell (BR-09). Passing over tokens never captures.
    final captured = <TokenRef>[];
    final landing = board.cellAt(token.colour, toSteps);
    final isCaptureCell =
        landing.kind == CellKind.track && !board.isSafe(landing);
    // Mutable working copies; new immutable Players are built below.
    final tokenLists = _state.players
        .map((p) => List<Token>.of(p.tokens))
        .toList();
    if (isCaptureCell) {
      for (var pi = 0; pi < tokenLists.length; pi++) {
        if (pi == player.index) continue;
        for (var i = 0; i < tokenLists[pi].length; i++) {
          final other = tokenLists[pi][i];
          if (other.isOnTrack && other.cell == landing) {
            tokenLists[pi][i] = other.sentToYard;
            captured.add(TokenRef(pi, i));
          }
        }
      }
    }

    tokenLists[player.index][move.tokenIndex] = token.copyWith(
      stepsTaken: toSteps,
    );
    final updatedPlayers = List<Player>.generate(
      _state.players.length,
      (i) => _state.players[i].copyWith(tokens: tokenLists[i]),
    );

    final enteredHomePath =
        fromSteps <= Board.lastTrackStep &&
        toSteps > Board.lastTrackStep &&
        toSteps < Board.stepsToHome;
    final reachedHome = toSteps == Board.stepsToHome;
    final won = updatedPlayers[player.index].hasWon;

    // Bonus-roll accounting (BR-06, anti-stacking): a capture or a
    // token reaching home earns a bonus roll sequence after the
    // queue empties — except when the die just used was a six that
    // already granted the next queued die; that die IS the extra
    // roll for this move, so no second bonus stacks on top.
    final remainingQueue = _state.pendingDice.sublist(1);
    final sixAlreadyGrantedNext =
        dieValue == 6 && ruleset.extraTurnOnSix && remainingQueue.isNotEmpty;
    final earnedBonusRoll =
        !won &&
        !sixAlreadyGrantedNext &&
        ((ruleset.extraTurnOnCapture && captured.isNotEmpty) ||
            (ruleset.extraTurnOnHome && reachedHome));
    final bonusRolls = _state.bonusRolls + (earnedBonusRoll ? 1 : 0);

    if (won) {
      // BR-11: first player with all four tokens home wins; the
      // match ends immediately and any remaining queued dice and
      // owed bonuses are discarded.
      _state = _state.copyWith(
        players: updatedPlayers,
        phase: TurnPhase.finished,
        winnerIndex: player.index,
        moveCount: _state.moveCount + 1,
        lastRoll: dieValue,
        pendingDice: const [],
        usedDice: List<int>.unmodifiable([..._state.usedDice, dieValue]),
        bonusRolls: 0,
        lastSkippedDice: const [],
      );
      return MoveResult(
        move: move,
        fromSteps: fromSteps,
        toSteps: toSteps,
        captured: captured,
        enteredHomePath: enteredHomePath,
        reachedHome: reachedHome,
        extraTurn: false,
        winnerIndex: player.index,
        dieValue: dieValue,
        remainingDice: const [],
        earnedBonusRoll: false,
        landedOnSafeCell: board.isSafe(landing),
      );
    }

    final allocated = _state.copyWith(
      players: updatedPlayers,
      phase: TurnPhase.awaitingMove,
      lastRoll: remainingQueue.isEmpty ? dieValue : remainingQueue.first,
      pendingDice: List<int>.unmodifiable(remainingQueue),
      usedDice: List<int>.unmodifiable([..._state.usedDice, dieValue]),
      bonusRolls: bonusRolls,
      moveCount: _state.moveCount + 1,
      lastSkippedDice: const [],
    );
    _state = _normaliseQueue(allocated);
    return MoveResult(
      move: move,
      fromSteps: fromSteps,
      toSteps: toSteps,
      captured: captured,
      enteredHomePath: enteredHomePath,
      reachedHome: reachedHome,
      // A bonus roll is owed once the queue has emptied into a fresh
      // roll for the same player.
      extraTurn:
          _state.phase == TurnPhase.awaitingRoll &&
          _state.currentPlayerIndex == player.index,
      winnerIndex: null,
      dieValue: dieValue,
      remainingDice: _state.pendingDice,
      earnedBonusRoll: earnedBonusRoll,
      skippedDice: _state.lastSkippedDice,
      landedOnSafeCell: board.isSafe(landing),
    );
  }

  /// Passes the turn to the next player clockwise (FR-19).
  /// Only valid between turns (phase [TurnPhase.awaitingRoll]).
  void nextTurn() {
    if (_state.isFinished) {
      throw StateError('Cannot pass the turn: the match is finished.');
    }
    if (_state.phase != TurnPhase.awaitingRoll ||
        _state.pendingDice.isNotEmpty) {
      throw StateError('Cannot pass the turn while a roll or move is pending.');
    }
    _state = _advancedTurn(lastRoll: 0);
  }

  /// Serialises the current snapshot to JSON (SRS FR-29 resume).
  Map<String, Object?> snapshot() => _state.toJson();

  /// Restores a game from a [snapshot] produced by [snapshot].
  /// The snapshot's ruleset version must match [ruleset].
  static LudoGame restore(
    Map<String, Object?> snapshot, {
    RulesetConfig ruleset = const RulesetConfig(),
    DiceRoller? diceRoller,
    Board board = const Board(),
  }) {
    return LudoGame.fromState(
      GameState.fromJson(snapshot),
      ruleset: ruleset,
      diceRoller: diceRoller,
      board: board,
    );
  }

  /// Advances to the next player clockwise, clearing turn state.
  GameState _advancedTurn({
    GameState? from,
    required int lastRoll,
    bool lastRollWasThirdSix = false,
    bool lastRollHadNoLegalMove = false,
    List<int> lastSkippedDice = const [],
  }) {
    final base = from ?? _state;
    final nextPlayer = (base.currentPlayerIndex + 1) % base.players.length;
    return base.copyWith(
      currentPlayerIndex: nextPlayer,
      phase: TurnPhase.awaitingRoll,
      lastRoll: lastRoll,
      pendingDice: const [],
      usedDice: const [],
      bonusRolls: 0,
      lastSkippedDice: List<int>.unmodifiable(lastSkippedDice),
      consecutiveSixes: 0,
      lastRollWasThirdSix: lastRollWasThirdSix,
      lastRollHadNoLegalMove: lastRollHadNoLegalMove,
    );
  }
}
