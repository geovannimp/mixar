import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_colors.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_layout.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Shared setup choice: a picture card on wide windows and a compact row on
/// narrow or short ones.
///
/// The whole tile is one button with a selected state; the picture, text and
/// trailing mark are decoration so assistive tech hears one label. While
/// [busy] the trailing slot shows a loader and taps are ignored.
class OnboardingChoiceTile extends StatelessWidget {
  const new({
    required this.title,
    this.subtitle,
    this.preview,
    this.leadingIcon,
    this.selected = false,
    this.busy = false,
    this.busySemanticsLabel,
    this.onPress,
    this.width,
    this.semanticsLabel,
    super.key,
  });

  final String title;
  final String? subtitle;

  /// Picture painted in the tile's preview panel. Decoration; excluded from
  /// semantics by the tile.
  final Widget? preview;

  /// Small glyph before the title in the card layout. Rows omit it.
  final IconData? leadingIcon;

  final bool selected;
  final bool busy;

  /// Accessible label while [busy]; defaults to the localized loading label.
  final String? busySemanticsLabel;

  /// Null makes the tile inert (and semantically disabled).
  final VoidCallback? onPress;

  /// Card width; defaults to 372. Rows fill the width they are given.
  final double? width;

  /// Overrides the default accessible label built from [title] and [subtitle].
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final layout = OnboardingLayoutScope.of(context);
    final card = layout == OnboardingLayoutMode.wide;
    final radius = theme.style.borderRadius.dialog;
    final lineStrong = colors.brightness == Brightness.dark
        ? MixarZinc.s700
        : MixarBone.s300;
    final subtitleText = subtitle;
    final l10n = AppLocalizations.of(context)!;
    final label =
        semanticsLabel ??
        (subtitleText == null || subtitleText.isEmpty
            ? title
            : '$title. $subtitleText');
    final busyLabel = busySemanticsLabel ?? l10n.commonLoading;

    return SizedBox(
      width: card ? (width ?? 372) : (width ?? double.infinity),
      height: card ? null : 88,
      child: MTappable(
        onPress: busy ? null : onPress,
        selected: selected,
        liveRegion: busy,
        // While busy the loader's label describes the disabled button; the
        // idle label would still say "Click to ...".
        semanticsLabel: busy ? null : label,
        builder: (context, state) {
          final active = selected || state.focused;
          final border = Border.all(
            color: active ? colors.primary : lineStrong,
            width: active ? 2 : theme.style.borderWidth,
          );
          final fill = selected ? colors.primaryTint : colors.card;
          final content = card
              ? _cardContent(
                  context,
                  colors: colors,
                  title: title,
                  subtitle: subtitleText,
                  leadingIcon: leadingIcon,
                  preview: preview,
                  busyLabel: busyLabel,
                )
              : _rowContent(
                  context,
                  colors: colors,
                  title: title,
                  subtitle: subtitleText,
                  preview: preview,
                  busyLabel: busyLabel,
                );
          return DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(borderRadius: radius, border: border),
            child: ClipRRect(
              borderRadius: radius,
              child: ColoredBox(color: fill, child: content),
            ),
          );
        },
      ),
    );
  }

  Widget _cardContent(
    BuildContext context, {
    required MixarColors colors,
    required String title,
    required String? subtitle,
    required IconData? leadingIcon,
    required Widget? preview,
    required String busyLabel,
  }) {
    final theme = context.theme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 200,
          child: ColoredBox(
            color: colors.secondary,
            child: ExcludeSemantics(
              child: ClipRect(child: preview ?? const SizedBox.expand()),
            ),
          ),
        ),
        SizedBox(
          height: 88,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 12,
              children: [
                if (leadingIcon != null)
                  Icon(
                    leadingIcon,
                    size: 18,
                    color: selected ? colors.primary : colors.mutedForeground,
                  ),
                Expanded(
                  child: ExcludeSemantics(
                    child: _Texts(
                      title: title,
                      subtitle: subtitle,
                      selected: selected,
                      style: theme,
                    ),
                  ),
                ),
                _trailing(colors, busyLabel),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _rowContent(
    BuildContext context, {
    required MixarColors colors,
    required String title,
    required String? subtitle,
    required Widget? preview,
    required String busyLabel,
  }) {
    final theme = context.theme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 134,
          child: ColoredBox(
            color: colors.secondary,
            child: ExcludeSemantics(
              child: ClipRect(child: preview ?? const SizedBox.expand()),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: ExcludeSemantics(
                    child: _Texts(
                      title: title,
                      subtitle: subtitle,
                      selected: selected,
                      style: theme,
                    ),
                  ),
                ),
                _trailing(colors, busyLabel),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _trailing(MixarColors colors, String busyLabel) {
    if (busy) {
      return MLoader(color: colors.primary, semanticsLabel: busyLabel);
    }
    if (selected) {
      return Icon(LucideIcons.check, size: 20, color: colors.primary);
    }
    return const SizedBox.shrink();
  }
}

class _Texts extends StatelessWidget {
  const new({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.style,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final MixarThemeData style;

  @override
  Widget build(BuildContext context) {
    final colors = style.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.typography.body.md.copyWith(
            color: selected ? colors.primary : colors.foreground,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
        if (subtitle case final text?)
          Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style.typography.body.sm.copyWith(
              color: colors.mutedForeground,
              height: 1.3,
            ),
          ),
      ],
    );
  }
}
