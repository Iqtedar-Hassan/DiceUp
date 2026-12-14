/// Identifies one token: its owner ([playerIndex]) and its index
/// among that player's tokens ([tokenIndex]).
class TokenRef {
  const TokenRef(this.playerIndex, this.tokenIndex);

  final int playerIndex;
  final int tokenIndex;

  @override
  bool operator ==(Object other) =>
      other is TokenRef &&
      playerIndex == other.playerIndex &&
      tokenIndex == other.tokenIndex;

  @override
  int get hashCode => Object.hash(playerIndex, tokenIndex);

  @override
  String toString() => 'TokenRef(p$playerIndex:$tokenIndex)';
}

/// An intended move: the active player moves one of their tokens
/// using the head die of the pending dice queue. A [Move] carries no
/// dice value — the queue lives in the [GameState] that produced the
/// legal-move list (SDD §6.5); the engine consumes exactly the head
/// die atomically with the move, so a move can never be applied to
/// the wrong die.
class Move {
  const Move({required this.playerIndex, required this.tokenIndex});

  final int playerIndex;
  final int tokenIndex;

  TokenRef get tokenRef => TokenRef(playerIndex, tokenIndex);

  @override
  bool operator ==(Object other) =>
      other is Move &&
      playerIndex == other.playerIndex &&
      tokenIndex == other.tokenIndex;

  @override
  int get hashCode => Object.hash(playerIndex, tokenIndex);

  @override
  String toString() => 'Move(p$playerIndex:$tokenIndex)';
}

/// The outcome of applying one [Move] atomically (SDD §6.5, Algorithm 1).
/// The UI animates exactly what this reports — it never re-derives it.
class MoveResult {
  const MoveResult({
    required this.move,
    required this.fromSteps,
    required this.toSteps,
    this.captured = const [],
    this.enteredHomePath = false,
    this.reachedHome = false,
    this.extraTurn = false,
    this.winnerIndex,
    this.dieValue = 0,
    this.remainingDice = const [],
    this.earnedBonusRoll = false,
    this.skippedDice = const [],
    this.landedOnSafeCell = false,
  });

  final Move move;

  /// The moved token's steps before / after the move.
  final int fromSteps;
  final int toSteps;

  /// Opponent tokens sent back to their yard by this move (BR-08).
  final List<TokenRef> captured;

  /// The token entered its home path on this move (BR-10).
  final bool enteredHomePath;

  /// The token reached home on this move (BR-10).
  final bool reachedHome;

  /// The same player rolls again after the queue empties (BR-06):
  /// a bonus roll sequence is owed. False while dice remain in the
  /// queue — the next queued die is used first.
  final bool extraTurn;

  /// The dice value this move consumed (head of the queue).
  final int dieValue;

  /// Dice still pending after this move, in order.
  final List<int> remainingDice;

  /// This move earned a bonus roll sequence (capture/home on a die
  /// that did not already grant the next queued die).
  final bool earnedBonusRoll;

  /// Queued dice skipped after this move because they offered no
  /// legal move.
  final List<int> skippedDice;

  /// The token landed on a safe cell (start/star/home path/centre).
  final bool landedOnSafeCell;

  /// Index of the match winner, if this move ended the match (BR-11).
  final int? winnerIndex;

  bool get isWinningMove => winnerIndex != null;

  @override
  String toString() =>
      'MoveResult($move $fromSteps->$toSteps captured=$captured '
      'extraTurn=$extraTurn winner=$winnerIndex)';
}
