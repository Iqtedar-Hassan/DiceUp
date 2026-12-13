import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/design_system/diceup_colors.dart';
import '../../core/design_system/diceup_components.dart';
import '../../core/design_system/diceup_shadows.dart';
import '../../core/design_system/diceup_spacing.dart';
import '../../core/design_system/diceup_typography.dart';
import '../../data/local/app_startup.dart';
import '../../data/local/snapshot_recovery.dart';
import '../../domain/engine/game_state.dart';
import '../../domain/repositories/local_match_repository.dart';
import '../../domain/repositories/local_statistics_repository.dart';
import '../../domain/repositories/snapshot_repository.dart';
import '../../l10n/app_strings.dart';
import '../app_dependencies_scope.dart';
import '../navigation/app_routes.dart';
import '../widgets/dice_widget.dart';

/// Main lobby / home screen (SRS UI-01, FR-01).
///
/// Guests reach every offline feature from here with no account and no
/// internet. Online entries are present but not yet functional: the Play
/// Online entry is enabled and shows the login-prompt dialog (M2.10,
/// M-13) — online play itself lands in Phase 5, so the dialog is
/// honest about what exists today rather than navigating anywhere.
///
/// Startup notices (M1.6) are shown here, exactly once, after the
/// first frame: the database-recovery message, the corrupt-snapshot
/// message, or the startup-failure message — each a snackbar, per
/// the app's existing snackbar usage. When a valid snapshot exists,
/// this screen offers the resume choice (SDD §6.6 "on launch"):
/// the dialog lives on Home, not on the splash, because the splash
/// is a brand moment that must never host a decision — Home is the
/// first interactive screen, so the choice is made where the user
/// can act on it. Resume navigates to the game with the restored
/// state; Discard deletes the snapshot and starts no match.
///
/// Lobby presentation (premium pass, REDESIGN §2): the screen is a
/// gaming lobby, not a dashboard. A navy brand panel — the DiceUp dice
/// mark (the same [DiceWidget] the splash shows, so the brand mark is
/// one thing everywhere), the four seat shapes in their on-dark player
/// colours, the "Ready to play?" headline and tagline in white on the
/// table field, and one restrained gold rule — opens the screen. The
/// Play action stays the single primary button, directly under the
/// hero. The two playable modes follow as showcase cards with the
/// mode accents (teal for Play vs AI, navy for Local multiplayer),
/// deep-linking straight to setup with the mode preselected — the
/// full mode-selection screen is still one Play tap away and remains
/// the canonical chooser. The online entry stays honest (M-13) and
/// visually quiet: a muted text row, never a card styled like the
/// playable modes. The player's real record ([LocalStatistics],
/// lifetime, persisted by `recordMatch`) and the latest recorded
/// match ([LocalMatchRepository.listMatches]) are shown when the
/// repositories are available — real data only, never invented
/// (D-24: wins count human wins; no XP/level exists, so none is
/// shown). Everything scrolls in a
/// [DiceUpSpacing.maxContentWidth] column on wide screens; navigation,
/// resume and settings behaviour are unchanged.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Guards the one-shot startup handling in [didChangeDependencies]
  /// (which can run more than once): notices and the resume dialog
  /// are offered exactly once per Home lifetime.
  bool _startupHandled = false;

  /// Guards the one-shot lobby-record load: the lifetime statistics
  /// and the latest match are read once per Home lifetime.
  bool _recordLoaded = false;

  /// The persisted lifetime statistics (FR-32), or null when the
  /// repositories are unavailable (degraded startup) or the load
  /// failed — the record section is then simply not shown.
  LocalStatistics? _statistics;

  /// The most recent completed match, or null when none is recorded,
  /// the repositories are unavailable, or the load failed.
  LocalMatch? _latestMatch;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startupHandled) return;
    _startupHandled = true;
    final startup = AppDependenciesScope.maybeOf(context)?.startup;
    if (startup == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showStartupNotices(startup);
    });
    _loadLobbyRecord(startup);
  }

  /// Reads the real persisted record for the lobby: the lifetime
  /// statistics and the newest match. Degraded startup (no
  /// repositories) and load failures leave both null — the sections
  /// disappear instead of showing invented zeros (D-24 honesty).
  Future<void> _loadLobbyRecord(StartupResult startup) async {
    if (_recordLoaded) return;
    _recordLoaded = true;
    final dependencies = startup.dependencies;
    if (dependencies == null) return;
    try {
      final statistics = await dependencies.statistics.getStatistics();
      final matches = await dependencies.matches.listMatches();
      if (!mounted) return;
      setState(() {
        _statistics = statistics;
        _latestMatch = matches.isEmpty ? null : matches.first;
      });
    } catch (_) {
      // The lobby degrades quietly: no record section, no error
      // dialog — the Statistics screen reports load failures there.
    }
  }

  Future<void> _showStartupNotices(StartupResult startup) async {
    final l10n = stringsOf(context);
    if (startup.startupError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.homeDatabaseError)));
    } else if (startup.databaseRecovered) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.homeDatabaseRecovered)));
    }
    final outcome = startup.snapshotOutcome;
    if (outcome is CorruptSnapshotDiscarded) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.homeSnapshotCorrupt)));
    } else if (outcome is ValidSnapshot) {
      await _offerResume(startup, outcome);
    }
  }

  /// Offers the saved match. Returns after the user chooses (or
  /// dismisses): Resume navigates to the game with the restored
  /// state, Discard deletes the snapshot and starts no match, a
  /// dismiss leaves the snapshot in place for the next launch.
  ///
  /// Re-check (M2.6): the startup outcome is frozen at launch, but
  /// the snapshot may have been deleted since — a match that
  /// finished, or was exited from the pause menu, after startup
  /// (the exit lands on a fresh Home mid-lifetime, which re-runs
  /// this offer). Never offer a snapshot that no longer exists:
  /// resuming it would restore — and, at completion, re-record —
  /// a match that is already gone. When there is nothing to check
  /// against (degraded startup, no repositories) the frozen
  /// outcome is offered as before.
  Future<void> _offerResume(
    StartupResult startup,
    ValidSnapshot outcome,
  ) async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final snapshots = startup.dependencies?.snapshots;
    if (snapshots != null) {
      final stillThere = await snapshots.hasSnapshot(kCurrentMatchKey);
      if (!mounted || !stillThere) return;
    }
    final l10n = stringsOf(context);
    // DiceUpDialog shell (redesign Stage 2, F7): same copy, same
    // non-dismissible barrier, same Discard/Resume actions.
    final resume = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => DiceUpDialog(
        title: l10n.homeResumeTitle,
        content: Text(l10n.homeResumeMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.homeResumeDiscard),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.homeResumeResume),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (resume == true) {
      final decoded = jsonDecode(outcome.snapshot.snapshotJson);
      final state = GameState.fromJson(decoded as Map<String, Object?>);
      Navigator.of(context).pushNamed(AppRoutes.game, arguments: state);
    } else if (resume == false) {
      // Discard through the saver so a queued snapshot write can
      // never resurrect the discarded match.
      await startup.dependencies?.snapshotSaver.discard();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = stringsOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appName),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: l10n.homeSettingsTooltip,
            onPressed: () =>
                Navigator.of(context).pushNamed(AppRoutes.settings),
          ),
        ],
      ),
      body: SafeArea(
        // NFR-09 (M2.12): the lobby scrolls when it cannot fit
        // (320x568 with a wide font, or a large system text scale)
        // instead of overflowing. The Align + maxContentWidth centre
        // the column on wide screens (tablets) instead of stretching
        // it full-width.
        child: SingleChildScrollView(
          padding: DiceUpSpacing.screenPadding,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: DiceUpSpacing.maxContentWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _LobbyHero(
                    title: l10n.homeReadyTitle,
                    subtitle: l10n.homeReadySubtitle,
                  ),
                  const SizedBox(height: DiceUpSpacing.lg),
                  // The one primary action. A fixed 56 dp height keeps
                  // it above the 48 dp touch minimum and gives the
                  // lobby its commanding first button.
                  SizedBox(
                    height: 56,
                    child: PrimaryButton(
                      label: l10n.homePlayOffline,
                      onPressed: () =>
                          Navigator.of(context)
                              .pushNamed(AppRoutes.modeSelection),
                    ),
                  ),
                  const SizedBox(height: DiceUpSpacing.md),
                  // The online entry stays honest (M-13) and
                  // visually quiet: a muted text row, never a
                  // primary- or secondary-styled button and never a
                  // card styled like the playable modes, so it
                  // never reads as a playable mode. It still
                  // opens the login-prompt dialog on tap. It sits
                  // directly under Play so the honest online entry
                  // is on the first screen — never pushed below the
                  // fold by the showcase below it.
                  TextButton.icon(
                    icon: const Icon(Icons.public_outlined, size: 20),
                    label: Text(l10n.homePlayOnline),
                    style: TextButton.styleFrom(
                      foregroundColor: DiceUpColors.textSecondary,
                    ),
                    onPressed: () => _showOnlineLoginPrompt(context),
                  ),
                  const SizedBox(height: DiceUpSpacing.md),
                  // The player's real record (when the repositories
                  // exist): lifetime tiles + the navigation row into
                  // history and statistics, then the latest match.
                  _LobbyRecord(
                    statistics: _statistics,
                    latestMatch: _latestMatch,
                    onHistory: () =>
                        Navigator.of(context).pushNamed(AppRoutes.history),
                    onStatistics: () =>
                        Navigator.of(context).pushNamed(AppRoutes.statistics),
                  ),
                  const SizedBox(height: DiceUpSpacing.lg),
                  // Mode showcase: the two playable modes as cards,
                  // deep-linking to setup with the mode preselected —
                  // the full mode-selection screen is still one Play
                  // tap away and remains the canonical chooser.
                  Semantics(
                    button: true,
                    label: l10n.modeVsAiSemantics,
                    onTap: _goVsAi,
                    excludeSemantics: true,
                    child: DiceUpCard(
                      onTap: _goVsAi,
                      child: _LobbyModeRow(
                        icon: Icons.smart_toy_outlined,
                        iconBackground: DiceUpColors.teal,
                        iconColor: Colors.white,
                        title: l10n.modeVsAi,
                        subtitle: l10n.modeVsAiDescription,
                      ),
                    ),
                  ),
                  const SizedBox(height: DiceUpSpacing.md),
                  Semantics(
                    button: true,
                    label: l10n.modeLocalSemantics,
                    onTap: _goLocal,
                    excludeSemantics: true,
                    child: DiceUpCard(
                      onTap: _goLocal,
                      child: _LobbyModeRow(
                        icon: Icons.people_outline,
                        iconBackground: DiceUpColors.navy,
                        iconColor: Colors.white,
                        title: l10n.modeLocal,
                        subtitle: l10n.modeLocalDescription,
                      ),
                    ),
                  ),
                  const SizedBox(height: DiceUpSpacing.lg),
                  Text(
                    l10n.homeOfflineNote,
                    textAlign: TextAlign.center,
                    style: DiceUpTypography.caption,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _goVsAi() =>
      Navigator.of(context)
          .pushNamed(AppRoutes.offlineSetup, arguments: OfflineMode.vsAi);

  void _goLocal() =>
      Navigator.of(context)
          .pushNamed(AppRoutes.offlineSetup, arguments: OfflineMode.local);

  /// Login prompt for the online entry (M2.10, M-13; UI-01/FR-42):
  /// guests are asked to log in, and told plainly that online play
  /// arrives in Phase 5 — a dialog, not a transient snackbar, so the
  /// prompt cannot be missed or mistaken for navigation.
  void _showOnlineLoginPrompt(BuildContext context) {
    final l10n = stringsOf(context);
    DiceUpDialog.show<void>(
      context,
      title: l10n.homePlayOnline,
      content: Text(l10n.homeOnlineMessage),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.ok),
        ),
      ],
    );
  }
}

/// The Home lobby hero (premium pass): the navy table field as a
/// panel, opened by the DiceUp dice mark — the same [DiceWidget] the
/// splash shows, so the brand mark is one thing across the app — with
/// the four seat shapes in their on-dark player colours (shape +
/// colour, never colour alone — D-27), the headline and tagline in
/// white, and a single restrained gold rule. No new asset, no
/// gradient, no glow — typography, the mark and the seat shapes carry
/// the brand moment. The mark and shapes are decorative: the headline
/// already names the screen for a screen reader.
class _LobbyHero extends StatelessWidget {
  const _LobbyHero({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(DiceUpSpacing.lg),
      decoration: BoxDecoration(
        color: DiceUpColors.table,
        borderRadius: DiceUpSpacing.radiusLgBorder,
        boxShadow: DiceUpShadows.table,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                const DiceWidget(value: 6, size: 44),
                const Spacer(),
                for (var seat = 0; seat < 4; seat++) ...[
                  if (seat > 0) const SizedBox(width: DiceUpSpacing.xs),
                  PlayerShapeMarker(
                    shape: PlayerShape.forSeat(seat),
                    color: DiceUpColors.playerColorOnDark(seat),
                    size: 18,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: DiceUpSpacing.md),
          Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(context).textTheme.displayLarge
                  ?.copyWith(color: DiceUpColors.textOnDark),
            ),
          ),
          const SizedBox(height: DiceUpSpacing.xs),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: DiceUpColors.textOnDark),
          ),
          const SizedBox(height: DiceUpSpacing.md),
          Container(
            width: 48,
            height: 3,
            decoration: const BoxDecoration(
              color: DiceUpColors.gold,
              borderRadius: DiceUpSpacing.radiusSmBorder,
            ),
          ),
        ],
      ),
    );
  }
}

/// One lobby mode showcase row (premium pass): the filled 48 dp icon
/// disc in the mode's accent (D-09), the mode title and its one-line
/// "what happens" subtitle, and the navigation chevron. The same
/// treatment the mode-selection screen uses, so the two screens read
/// as one design language.
class _LobbyModeRow extends StatelessWidget {
  const _LobbyModeRow({
    required this.icon,
    required this.iconBackground,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color iconBackground;
  final Color iconColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: DiceUpSpacing.minTouchTarget,
          height: DiceUpSpacing.minTouchTarget,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: iconBackground,
            borderRadius: DiceUpSpacing.radiusMdBorder,
            boxShadow: DiceUpShadows.raised,
          ),
          child: Icon(icon, size: 28, color: iconColor),
        ),
        const SizedBox(width: DiceUpSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: DiceUpSpacing.xxs),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        const Icon(Icons.chevron_right, color: DiceUpColors.textSecondary),
      ],
    );
  }
}

/// The lobby record section (premium pass): the player's real
/// lifetime statistics as three compact tiles, the History /
/// Statistics navigation row, and the latest recorded match as a
/// tappable card. Everything is real persisted data ([LocalStatistics]
/// + [LocalMatchRepository]); when the repositories are unavailable
/// or nothing is recorded the section degrades honestly — the tiles
/// show zeros only when the statistics row itself reports zeros
/// (which is the truth: no matches recorded), and the latest-match
/// card disappears when no match exists. No XP, level or streak is
/// shown: nothing in the schema supports them (D-24).
class _LobbyRecord extends StatelessWidget {
  const _LobbyRecord({
    required this.statistics,
    required this.latestMatch,
    required this.onHistory,
    required this.onStatistics,
  });

  final LocalStatistics? statistics;
  final LocalMatch? latestMatch;
  final VoidCallback onHistory;
  final VoidCallback onStatistics;

  @override
  Widget build(BuildContext context) {
    final l10n = stringsOf(context);
    final statistics = this.statistics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            l10n.homeLobbyRecordTitle,
            style: DiceUpTypography.sectionHeading,
          ),
        ),
        const SizedBox(height: DiceUpSpacing.sm),
        // Tiles appear only once a match is recorded: a fresh lobby
        // with zero matches shows zeros nobody needs, and (NFR-09)
        // the History / Statistics row stays on the first screen at
        // the 800x600 test viewport. Zeros are the truth, but they
        // are also no information — the tiles earn their space only
        // when there is a record behind them.
        if (statistics != null && statistics.matchesPlayed > 0) ...[
          // No CrossAxisAlignment.stretch here: the lobby scrolls in
          // an unbounded-height viewport (NFR-09), and stretch on a
          // horizontal Row forces an infinite height on its children.
          // The three tiles carry identical content (numeral over one
          // caption line), so their natural heights match.
          Row(
            children: [
              Expanded(
                child: _LobbyStat(
                  label: l10n.homeLobbyMatches,
                  value: '${statistics.matchesPlayed}',
                ),
              ),
              const SizedBox(width: DiceUpSpacing.sm),
              Expanded(
                child: _LobbyStat(
                  label: l10n.homeLobbyWins,
                  value: '${statistics.matchesWon}',
                ),
              ),
              const SizedBox(width: DiceUpSpacing.sm),
              Expanded(
                child: _LobbyStat(
                  label: l10n.homeLobbyWinRate,
                  value: _winRate(statistics),
                ),
              ),
            ],
          ),
          const SizedBox(height: DiceUpSpacing.md),
        ],
        Row(
          children: [
            Expanded(
              child: SecondaryButton(
                label: l10n.homeMatchHistory,
                onPressed: onHistory,
              ),
            ),
            const SizedBox(width: DiceUpSpacing.md),
            Expanded(
              child: SecondaryButton(
                label: l10n.homeStatistics,
                onPressed: onStatistics,
              ),
            ),
          ],
        ),
        if (latestMatch != null) ...[
          const SizedBox(height: DiceUpSpacing.md),
          Semantics(
            button: true,
            label: l10n.homeMatchHistory,
            excludeSemantics: true,
            child: DiceUpCard(
              onTap: onHistory,
              child: _LatestMatchRow(match: latestMatch!),
            ),
          ),
        ],
      ],
    );
  }

  /// The human win rate over recorded matches, as a rounded
  /// percentage. Zero matches show a dash — a "0%" would imply a
  /// rate that does not exist yet. [LocalStatistics.matchesWon]
  /// counts human wins only (D-24), so the rate is the human
  /// win rate; the label says "Win rate" because the lobby is the
  /// human player's lobby — AI wins never count towards it.
  String _winRate(LocalStatistics statistics) {
    if (statistics.matchesPlayed == 0) return '—';
    final percent = (statistics.matchesWon * 100 / statistics.matchesPlayed)
        .round();
    return '$percent%';
  }
}

/// One compact record tile: the numeral in the display style over its
/// caption label, on a muted ivory tile. A lobby-scale
/// [StatTile] — smaller numerals, no icon, three across.
class _LobbyStat extends StatelessWidget {
  const _LobbyStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DiceUpSpacing.sm,
        vertical: DiceUpSpacing.md,
      ),
      decoration: BoxDecoration(
        color: DiceUpColors.surface,
        borderRadius: DiceUpSpacing.radiusMdBorder,
        border: Border.all(color: DiceUpColors.border),
        boxShadow: DiceUpShadows.raised,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: DiceUpTypography.displayNumeral.copyWith(fontSize: 24),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: DiceUpSpacing.xxs),
          Text(
            label,
            style: DiceUpTypography.caption,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// The latest-match row (premium pass): the mode badge, the recorded
/// outcome line (the same strings the history screen uses — an AI
/// win is shown as an AI win, never hidden) and the navigation
/// chevron into the full history.
class _LatestMatchRow extends StatelessWidget {
  const _LatestMatchRow({required this.match});

  final LocalMatch match;

  @override
  Widget build(BuildContext context) {
    final l10n = stringsOf(context);
    final modeLabel = switch (match.mode) {
      LocalMatchMode.vsAi => l10n.modeShortVsAi,
      LocalMatchMode.localMultiplayer => l10n.historyLocalBadge,
    };
    final winner = match.winner;
    final outcome = winner == null
        ? l10n.historyNoWinner
        // gen-l10n orders the positional parameters alphabetically
        // (mode, winner), not in message order.
        : l10n.historyMatchWon(modeLabel, winner.name);
    return Row(
      children: [
        Container(
          width: DiceUpSpacing.minTouchTarget,
          height: DiceUpSpacing.minTouchTarget,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: DiceUpColors.surfaceMuted,
            borderRadius: DiceUpSpacing.radiusMdBorder,
          ),
          child: Icon(
            match.mode == LocalMatchMode.vsAi
                ? Icons.smart_toy_outlined
                : Icons.people_outline,
            size: 26,
            color: DiceUpColors.textSecondary,
          ),
        ),
        const SizedBox(width: DiceUpSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.homeLobbyLatestTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: DiceUpSpacing.xxs),
              Text(
                outcome,
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right, color: DiceUpColors.textSecondary),
      ],
    );
  }
}
