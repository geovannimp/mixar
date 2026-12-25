import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/app_typography.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/pad_format.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/artwork_cache.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/mixer/deck_cover.dart';
import 'package:gui_flutter/widgets/mixer/deck_drop_hover.dart';
import 'package:gui_flutter/widgets/mixer/deck_key_lock_button.dart';
import 'package:gui_flutter/widgets/mixer/deck_key_lock_label.dart';
import 'package:gui_flutter/widgets/mixer/deck_toggles.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/track_end_blink.dart';
import 'package:gui_flutter/widgets/mixer/waveform/overview_strip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Deck title row, overview strip, and the narrow options button's menu anchor.
class DeckTrackInfo extends ConsumerStatefulWidget {
  const new({
    required this.deckId,
    required this.hasTrack,
    required this.title,
    this.layout,
    super.key,
  });

  final int deckId;
  final bool hasTrack;
  final String? title;
  final DeckLayout? layout;

  @override
  ConsumerState<DeckTrackInfo> createState() => _DeckTrackInfoState();
}

class _DeckTrackInfoState extends ConsumerState<DeckTrackInfo> {
  ProviderSubscription<String?>? _trackIdSub;
  final LayerLink _headerLink = LayerLink();
  final GlobalKey _narrowHeaderKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Prefetch on track load / swap only — not on every rebuild (playhead,
    // settings, etc.). fireImmediately covers the already-loaded deck case.
    _trackIdSub = ref.listenManual<String?>(
      deckTrackIdProvider(widget.deckId),
      (prev, next) {
        if (next != null) {
          unawaited(
            ref.read(artworkCacheProvider.notifier).ensureLoaded([next]),
          );
        }
      },
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _trackIdSub?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final trackId = ref.watch(deckTrackIdProvider(widget.deckId));
    final artwork = trackId == null
        ? null
        : ref.watch(artworkCacheProvider.select((m) => m[trackId]));
    final lib = ref.watch(deckLibraryTrackProvider(widget.deckId));
    final artist = lib?.artist;
    final (keyMode, keyColorMode) = ref.watch(
      appSettingsProvider.select((settings) {
        return (
          keyModeFromSettings(
            settings.maybeWhen(
              data: (s) => s.keyDisplayMode,
              orElse: () => KeyDisplayModeSetting.musical,
            ),
          ),
          keyColorModeFromSettings(
            settings.maybeWhen(
              data: (s) => s.keyColorMode,
              orElse: () => KeyColorModeSetting.off,
            ),
          ),
        );
      }),
    );
    final skeleton = ref.watch(deckSkeletonProvider(widget.deckId));
    final dropHover = DeckDropHover.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout =
            widget.layout ??
            DeckLayoutScope.maybeOf(context) ??
            DeckLayout.of(constraints);
        final borderWidth = theme.style.borderWidth;
        final titleStyle = theme.typography.display.sm.copyWith(
          fontFamily: MixarFonts.spaceGrotesk,
          fontSize: 16,
          fontWeight: .w700,
          height: 1,
          letterSpacing: -0.02,
        );
        final artistStyle = theme.typography.body.sm.copyWith(
          fontSize: 14,
          color: theme.colors.mutedForeground,
          height: 1.1,
        );
        final titleWidget = _DeckTitleText(
          title: widget.title,
          skeleton: skeleton,
          style: titleStyle,
        );
        final artistWidget = _DeckArtistText(
          hasTrack: widget.hasTrack,
          artist: artist,
          style: artistStyle,
        );

        // Blinks as a whole once the track is about to end; a gentler floor
        // than the waveform's keeps the title, times and overview readable
        // through the blink.
        return TrackEndBlink(
          deckId: widget.deckId,
          minOpacity: 0.7,
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              ColoredBox(
                color: theme.colors.card,
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: layout.wide
                      ? [
                          _buildHeader(
                            context,
                            layout: layout,
                            artwork: artwork,
                            rawKey: lib?.key,
                            keyMode: keyMode,
                            keyColorMode: keyColorMode,
                            titleWidget: titleWidget,
                            artistWidget: artistWidget,
                          ),
                          _buildOverview(context, layout: layout, theme: theme),
                        ]
                      : [
                          _buildNarrowTop(
                            context,
                            layout: layout,
                            theme: theme,
                            artwork: artwork,
                            rawKey: lib?.key,
                            artist: artist,
                            keyMode: keyMode,
                            keyColorMode: keyColorMode,
                            titleWidget: titleWidget,
                            artistStyle: artistStyle,
                            overview: _buildOverview(
                              context,
                              layout: layout,
                              theme: theme,
                            ),
                          ),
                        ],
                ),
              ),
              if (dropHover)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: borderWidth),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: theme.colors.primary,
                            width: borderWidth,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required DeckLayout layout,
    required Uint8List? artwork,
    required String? rawKey,
    required KeyDisplayMode keyMode,
    required KeyColorMode keyColorMode,
    required Widget titleWidget,
    required Widget artistWidget,
  }) {
    final height = layout.titleRowHeight;
    final cover = SizedBox.square(
      dimension: height,
      child: DeckCover(
        deckId: widget.deckId,
        hasTrack: widget.hasTrack,
        artwork: artwork,
      ),
    );
    return CompositedTransformTarget(
      link: _headerLink,
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bodyWidth = constraints.maxWidth;
            final controlsNatural =
                layout.optionsPillWidth +
                MixerPaneMetrics.deckOptionsGap +
                MixerPaneMetrics.deckKeyLockWidth;
            final maxControls =
                (bodyWidth -
                        height -
                        MixerPaneMetrics.deckTitleHorizontalInset * 2 -
                        MixerPaneMetrics.deckOptionsEdgeInset -
                        MixerPaneMetrics.deckTitleMinWidth)
                    .clamp(0.0, double.infinity);
            final controlsWidth = math.min(controlsNatural, maxControls);
            return Row(
              crossAxisAlignment: .stretch,
              children: [
                cover,
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MixerPaneMetrics.deckTitleHorizontalInset,
                    ),
                    child: Column(
                      key: const ValueKey('deck-title-artist'),
                      mainAxisAlignment: .center,
                      crossAxisAlignment: .stretch,
                      children: [
                        titleWidget,
                        const SizedBox(
                          height: MixerPaneMetrics.deckTitleLineGap,
                        ),
                        artistWidget,
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(
                    right: MixerPaneMetrics.deckOptionsEdgeInset,
                  ),
                  child: SizedBox(
                    width: controlsWidth,
                    height: height,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: SizedBox(
                        height: height,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: .stretch,
                          children: [
                            DeckToggles(
                              deckId: widget.deckId,
                              layout: layout,
                              pressHeight: height,
                            ),
                            const SizedBox(
                              width: MixerPaneMetrics.deckOptionsGap,
                            ),
                            Center(
                              child: _DeckKeyLockControl(
                                deckId: widget.deckId,
                                hasTrack: widget.hasTrack,
                                rawKey: rawKey,
                                keyMode: keyMode,
                                keyColorMode: keyColorMode,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildNarrowTop(
    BuildContext context, {
    required DeckLayout layout,
    required MixarThemeData theme,
    required Uint8List? artwork,
    required String? rawKey,
    required String? artist,
    required KeyDisplayMode keyMode,
    required KeyColorMode keyColorMode,
    required Widget titleWidget,
    required TextStyle artistStyle,
    required Widget overview,
  }) {
    final height = layout.titleRowHeight;
    final overviewHeight = layout.overviewHeight;
    final cover = SizedBox.square(
      dimension: height,
      child: DeckCover(
        deckId: widget.deckId,
        hasTrack: widget.hasTrack,
        artwork: artwork,
      ),
    );
    return CompositedTransformTarget(
      link: _headerLink,
      child: SizedBox(
        key: _narrowHeaderKey,
        height: height + overviewHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final maxOptionsWidth =
                (width -
                        height -
                        MixerPaneMetrics.deckTitleHorizontalInset -
                        MixerPaneMetrics.deckTitleHorizontalInset -
                        MixerPaneMetrics.deckTitleControlGap -
                        MixerPaneMetrics.deckTitleMinWidth)
                    .clamp(0.0, double.infinity);
            return CustomMultiChildLayout(
              delegate: _NarrowDeckTopLayoutDelegate(
                headerHeight: height,
                overviewHeight: overviewHeight,
                edgeInset: MixerPaneMetrics.deckOptionsEdgeInset,
              ),
              children: [
                LayoutId(
                  id: _NarrowDeckTopSlot.header,
                  child: Row(
                    crossAxisAlignment: .stretch,
                    children: [
                      cover,
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: MixerPaneMetrics.deckTitleHorizontalInset,
                            right: MixerPaneMetrics.deckTitleControlGap,
                          ),
                          child: Column(
                            key: const ValueKey('deck-title-artist'),
                            mainAxisAlignment: .center,
                            crossAxisAlignment: .stretch,
                            children: [
                              titleWidget,
                              const SizedBox(
                                height: MixerPaneMetrics.deckTitleLineGap,
                              ),
                              _DeckNarrowSubtitle(
                                deckId: widget.deckId,
                                hasTrack: widget.hasTrack,
                                rawKey: rawKey,
                                keyMode: keyMode,
                                keyColorMode: keyColorMode,
                                artist: artist,
                                style: artistStyle,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                LayoutId(id: _NarrowDeckTopSlot.overview, child: overview),
                LayoutId(
                  id: _NarrowDeckTopSlot.options,
                  child: DeckToggles(
                    deckId: widget.deckId,
                    layout: layout,
                    pressHeight: MixerPaneMetrics.deckOptionsNarrowPressHeight,
                    visualCenterHeight: height,
                    narrowMaxWidth: maxOptionsWidth,
                    menuLink: _headerLink,
                    menuAnchorKey: _narrowHeaderKey,
                    menuOffset: Offset(
                      MixerPaneMetrics.deckOptionsMenuEdgeInset,
                      height + MixerPaneMetrics.deckOptionsMenuAnchorGap,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildOverview(
    BuildContext context, {
    required DeckLayout layout,
    required MixarThemeData theme,
  }) {
    final height = layout.overviewHeight;
    return SizedBox(
      height: height,
      child: ColoredBox(
        color: theme.colors.background,
        child: Row(
          crossAxisAlignment: .stretch,
          children: [
            SizedBox(
              key: const ValueKey('deck-overview-remaining'),
              width: layout.overviewRemainingWidth,
              child: Center(
                child: _OverviewRemaining(
                  deckId: widget.deckId,
                  hasTrack: widget.hasTrack,
                  compact: !layout.wide,
                ),
              ),
            ),
            Expanded(
              child: RepaintBoundary(
                child: OverviewStrip(deckId: widget.deckId, height: height),
              ),
            ),
            if (layout.wide) ...[
              SizedBox(
                key: const ValueKey('deck-overview-total'),
                width: MixerPaneMetrics.deckOverviewTotalWidth,
                child: Center(child: _OverviewTotal(deckId: widget.deckId)),
              ),
              const SizedBox(width: MixerPaneMetrics.deckOverviewTrailingInset),
            ],
          ],
        ),
      ),
    );
  }
}

enum _NarrowDeckTopSlot { header, overview, options }

class _NarrowDeckTopLayoutDelegate extends MultiChildLayoutDelegate {
  new({
    required this.headerHeight,
    required this.overviewHeight,
    required this.edgeInset,
  });

  final double headerHeight;
  final double overviewHeight;
  final double edgeInset;

  @override
  void performLayout(Size size) {
    final optionsSize = layoutChild(
      _NarrowDeckTopSlot.options,
      BoxConstraints(
        maxWidth: size.width,
        maxHeight: MixerPaneMetrics.deckOptionsNarrowPressHeight,
      ),
    );
    final optionsWidth = optionsSize.width.clamp(0.0, size.width);
    final headerWidth = (size.width - edgeInset - optionsWidth).clamp(
      0.0,
      double.infinity,
    );
    layoutChild(
      _NarrowDeckTopSlot.header,
      BoxConstraints.tightFor(width: headerWidth, height: headerHeight),
    );
    positionChild(_NarrowDeckTopSlot.header, Offset.zero);
    layoutChild(
      _NarrowDeckTopSlot.overview,
      BoxConstraints.tightFor(width: size.width, height: overviewHeight),
    );
    positionChild(_NarrowDeckTopSlot.overview, Offset(0, headerHeight));
    positionChild(
      _NarrowDeckTopSlot.options,
      Offset(
        (size.width - edgeInset - optionsWidth).clamp(0.0, double.infinity),
        0,
      ),
    );
  }

  @override
  Size getSize(BoxConstraints constraints) =>
      Size(constraints.maxWidth, headerHeight + overviewHeight);

  @override
  bool shouldRelayout(covariant _NarrowDeckTopLayoutDelegate oldDelegate) =>
      headerHeight != oldDelegate.headerHeight ||
      overviewHeight != oldDelegate.overviewHeight ||
      edgeInset != oldDelegate.edgeInset;
}

class _DeckTitleText extends StatelessWidget {
  const new({required this.title, required this.skeleton, required this.style});

  final String? title;
  final bool skeleton;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: skeleton,
      child: Text(
        title ?? 'No track loaded',
        maxLines: 1,
        overflow: .ellipsis,
        style: style,
      ),
    );
  }
}

class _DeckArtistText extends StatelessWidget {
  const new({
    required this.hasTrack,
    required this.artist,
    required this.style,
  });

  final bool hasTrack;
  final String? artist;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final artistName = artist;
    return Text(
      hasTrack
          ? (artistName == null || artistName.isEmpty ? '—' : artistName)
          : 'Drop a track or click the cover',
      maxLines: 1,
      overflow: .ellipsis,
      style: style,
    );
  }
}

class _DeckNarrowSubtitle extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.hasTrack,
    required this.rawKey,
    required this.keyMode,
    required this.keyColorMode,
    required this.artist,
    required this.style,
  });

  final int deckId;
  final bool hasTrack;
  final String? rawKey;
  final KeyDisplayMode keyMode;
  final KeyColorMode keyColorMode;
  final String? artist;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyLock = ref.watch(deckKeyLockProvider(deckId));
    final keyShift = ref.watch(deckKeyShiftProvider(deckId)).round();
    final engineRunning = ref.watch(engineRunningProvider);
    final harmonicReference = ref.watch(harmonicReferenceKeyProvider);
    final soundingKey = transposeKey(rawKey, keyShift) ?? rawKey;
    final keyLabel = hasTrack
        ? deckSoundingKeyLabel(rawKey, keyShift, keyMode)
        : '—';
    final keyColor = hasTrack
        ? colorForKey(
            soundingKey,
            keyColorMode,
            harmonicReferenceKey: harmonicReference,
          )
        : null;
    final artistName = artist;
    final artistText = hasTrack
        ? (artistName == null || artistName.isEmpty ? '—' : artistName)
        : 'Drop a track or click the cover';
    return Row(
      children: [
        DeckKeyLockLabel(
          keyLabel: keyLabel,
          keyLock: keyLock,
          keyColor: keyColor,
          enabled: hasTrack && engineRunning,
        ),
        const SizedBox(width: MixerPaneMetrics.deckNarrowSubtitleGap),
        Flexible(
          child: Text(
            artistText,
            maxLines: 1,
            overflow: .ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }
}

class _OverviewRemaining extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.hasTrack,
    required this.compact,
  });

  final int deckId;
  final bool hasTrack;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final durationMs = ref.watch(deckDurationMsProvider(deckId));
    // Position ticks arrive at ~30 Hz, but the readout only changes every
    // 100 ms (or every second when compact). Select the formatted text so the
    // readout does not rebuild on unchanged samples.
    final remaining = ref.watch(
      deckPositionMsProvider(deckId).select(
        (positionMs) => compact
            ? formatDeckRemainingCompact(
                hasTrack ? positionMs : null,
                durationMs,
              )
            : formatDeckRemainingDisplay(
                hasTrack ? positionMs : null,
                durationMs,
              ),
      ),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        remaining,
        maxLines: 1,
        style: theme.typography.body.sm.copyWith(
          fontFamily: MixarFonts.notoSansMono,
          fontSize: 14,
          fontWeight: .w600,
          height: 1,
          color: theme.colors.foreground,
          fontFeatures: const [
            FontFeature.tabularFigures(),
            FontFeature.slashedZero(),
          ],
        ),
      ),
    );
  }
}

class _OverviewTotal extends ConsumerWidget {
  const new({required this.deckId});

  final int deckId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final durationMs = ref.watch(deckDurationMsProvider(deckId));
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        formatDeckTotalDisplay(durationMs),
        maxLines: 1,
        style: theme.typography.body.sm.copyWith(
          fontFamily: MixarFonts.notoSansMono,
          fontSize: 14,
          fontWeight: .w400,
          height: 1,
          color: theme.colors.mutedForeground,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _DeckKeyLockControl extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.hasTrack,
    required this.rawKey,
    required this.keyMode,
    required this.keyColorMode,
  });

  final int deckId;
  final bool hasTrack;
  final String? rawKey;
  final KeyDisplayMode keyMode;
  final KeyColorMode keyColorMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyLock = ref.watch(deckKeyLockProvider(deckId));
    final keyShift = ref.watch(deckKeyShiftProvider(deckId)).round();
    final engineRunning = ref.watch(engineRunningProvider);
    final harmonicReference = ref.watch(harmonicReferenceKeyProvider);
    // Show the sounding key: the analyzed key transposed by the session key
    // shift. Display-only — never persisted.
    final soundingKey = transposeKey(rawKey, keyShift) ?? rawKey;
    final key = deckSoundingKeyLabel(rawKey, keyShift, keyMode);
    final keyColor = hasTrack
        ? colorForKey(
            soundingKey,
            keyColorMode,
            harmonicReferenceKey: harmonicReference,
          )
        : null;
    return DeckKeyLockButton(
      keyLabel: hasTrack ? key : '—',
      keyColor: keyColor,
      keyLock: keyLock,
      enabled: hasTrack && engineRunning,
      onChanged: (enabled) {
        unawaited(deckSetKeyLock(context, ref, deckId, enabled));
      },
    );
  }
}
