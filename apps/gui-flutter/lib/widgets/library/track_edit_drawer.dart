import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hook_form/flutter_hook_form.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/color_labels.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/providers/library/play_count_provider.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/shell/app_notice.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/track_artwork_thumb.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/header_safe_dialog_route.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_icon_row.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Drawer width; clamped to the viewport on narrow windows.
const trackEditDrawerWidth = 400.0;

/// Square cover tile in the drawer header.
const _editCoverSize = 56.0;

/// Upper bound for the inline save error above the footer buttons.
const _editErrorMaxHeight = 120.0;

/// Decimal input for BPM: fractional tempos are supported end to end.
const _bpmKeyboardType = TextInputType.numberWithOptions(decimal: true);

/// Fields of the track edit drawer, in form order.
///
/// Validators live in the schema so each field owns its rule. Only fields
/// the user has interacted with are validated on save, so a pre-existing
/// invalid value in an untouched field does not block unrelated edits.
enum TrackFormField implements FieldSchema<String> {
  title,
  artist,
  album,
  genre,
  bpm(validators: [BpmValidator()]),
  key(validators: [KeyNotationValidator()]),
  isrc,
  year(validators: [_IntegerRangeValidator(1, 9999, 'Year must be 1–9999')]),
  trackNumber(
    validators: [
      _IntegerRangeValidator(1, 65535, 'Track number must be a whole number'),
    ],
  ),
  discNumber(
    validators: [
      _IntegerRangeValidator(1, 65535, 'Disc number must be a whole number'),
    ],
  ),
  comment;

  new({this.validators});

  @override
  final List<Validator<String>>? validators;
}

/// An optional whole number inside `min..=max`; empty clears the field.
class _IntegerRangeValidator extends FieldValidator<String> {
  const new(this.min, this.max, this.failure)
    : super(errorCode: 'invalid_integer');

  final int min;
  final int max;
  final String failure;

  @override
  FieldValidatorFn<String> get validator => (value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null;
    }
    final parsed = int.tryParse(trimmed);
    return parsed != null && parsed >= min && parsed <= max ? null : failure;
  };
}

/// Trimmed BPM text → positive finite double, or null when empty/invalid.
///
/// Single source of truth for BPM parsing so the validator and the save path
/// can never diverge.
double? parseBpm(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) {
    return null;
  }
  final parsed = double.tryParse(trimmed);
  return parsed != null && parsed.isFinite && parsed > 0 ? parsed : null;
}

/// `BPM` must be a positive finite number, or empty to clear it.
class BpmValidator extends FieldValidator<String> {
  const new() : super(errorCode: 'invalid_bpm');

  @override
  FieldValidatorFn<String> get validator => (value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null;
    }
    return parseBpm(trimmed) != null ? null : 'BPM must be a positive number';
  };
}

/// `Key` must be a notation this app can actually resolve — `camelotSlotForKey`
/// is the shared predicate the UI uses for colouring and harmonic matching, so
/// it rejects spellings that would store but then render as an unknown token
/// (`am`, `Cb`, `B#`, `E#`, `Fb`).
class KeyNotationValidator extends FieldValidator<String> {
  const new() : super(errorCode: 'invalid_key');

  @override
  FieldValidatorFn<String> get validator => (value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null;
    }
    return camelotSlotForKey(trimmed) != null
        ? null
        : 'Use a musical key (Am) or Camelot code (8A)';
  };
}

/// The host currently showing the track editor, if any. [showTrackEditDrawer]
/// uses it to switch the open drawer to another track instead of stacking a
/// second route. The host clears this in its `dispose`.
_TrackEditHostState? _openTrackEditHost;

/// Modal right-edge drawer editing every user-editable metadata field of a
/// track. Edits are library-DB only: file tags are not rewritten.
///
/// **A folder refresh or collection re-scan overwrites these edits**: the
/// import path rewrites every metadata column from the file's tags, so the
/// stored edit reverts unless the tags themselves change (tag write-back is
/// tracked separately, issue #451).
///
/// The store is a full replacement of every editable metadata column, so a
/// blank field clears the stored value and untouched fields are sent back
/// verbatim (see `_TrackEditPanel.save`) — an edit never rewrites a field the
/// user did not touch.
Future<void> showTrackEditDrawer(
  BuildContext context,
  ProviderContainer container, {
  required String trackId,
}) async {
  try {
    // Start resolving the transport synchronously: menu callers invoke this
    // just before dismissing their popup, which disposes the popup's
    // `WidgetRef`. The container and the navigator context passed here belong
    // to the app and stay alive after the menu closes.
    final transportFuture = container.read(libraryTransportProvider.future);
    if (!context.mounted) {
      transportFuture.ignore();
      return;
    }
    final transport = await transportFuture;
    if (!context.mounted) {
      return;
    }
    final track = await transport.getTrack(trackId: trackId);
    if (!context.mounted) {
      return;
    }
    if (track == null) {
      container
          .read(appNoticeProvider.notifier)
          .setError('Track no longer exists in the library');
      return;
    }
    final host = _openTrackEditHost;
    if (host != null && host.mounted) {
      if (host.acceptsTrackRequests) {
        await host.requestTrack(track);
        return;
      }
      // The host can still be mounted while its route animates out. Drop the
      // stale reference so the new request pushes a fresh drawer.
      if (identical(_openTrackEditHost, host)) {
        _openTrackEditHost = null;
      }
    }
    await Navigator.of(context, rootNavigator: true).push<void>(
      HeaderSafeDialogRoute<void>(
        barrierLabel: 'Edit track',
        transitionBuilder: (_, _, _, child) => child,
        pageBuilder: (ctx, _, _) =>
            _TrackEditPage(transport: transport, track: track),
      ),
    );
  } on Object catch (e) {
    // Same channel as the rest of the shell: AppNoticeBridge toasts it.
    if (context.mounted) {
      container.read(appNoticeProvider.notifier).setError('$e');
    }
  }
}

class _TrackEditPage extends StatelessWidget {
  const new({required this.transport, required this.track});

  final LibraryTransport transport;
  final LibraryTrackSummary track;

  @override
  Widget build(BuildContext context) {
    final animation =
        ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return LayoutBuilder(
      builder: (context, constraints) {
        final window = constraints.biggest;
        final compact = window.width < mixarDialogBreakpoint;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (compact)
              HeaderSafeBarrier(
                key: const ValueKey('track-edit-barrier'),
                onDismiss: () => Navigator.of(context).maybePop(),
                label: 'Close edit',
              ),
            Positioned(
              key: const ValueKey('track-edit-position'),
              top: compact ? 48 : kAppHeaderHeight,
              left: compact ? 0 : null,
              right: 0,
              width: compact
                  ? null
                  : math.min(trackEditDrawerWidth, window.width),
              bottom: 0,
              child: _TrackEditTransition(
                animation: animation,
                compact: compact,
                reduceMotion: reduceMotion,
                child: _TrackEditHost(
                  key: const ValueKey('track-edit-host'),
                  transport: transport,
                  initialTrack: track,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TrackEditTransition extends StatelessWidget {
  const new({
    required this.animation,
    required this.compact,
    required this.reduceMotion,
    required this.child,
  });

  final Animation<double> animation;
  final bool compact;
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    if (reduceMotion) {
      return FadeTransition(opacity: curved, child: child);
    }
    final begin = compact ? const Offset(0, 1) : const Offset(1, 0);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(begin: begin, end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}

class _TrackEditHost extends StatefulWidget {
  const new({required this.transport, required this.initialTrack, super.key});

  final LibraryTransport transport;
  final LibraryTrackSummary initialTrack;

  @override
  State<_TrackEditHost> createState() => _TrackEditHostState();
}

class _TrackEditHostState extends State<_TrackEditHost> {
  late LibraryTrackSummary _track;
  LibraryTrackSummary? _waitingTrack;
  var _dirty = false;
  var _saving = false;
  var _askingDiscard = false;

  @override
  void initState() {
    super.initState();
    _track = widget.initialTrack;
    _openTrackEditHost = this;
  }

  @override
  void dispose() {
    if (identical(_openTrackEditHost, this)) {
      _openTrackEditHost = null;
    }
    super.dispose();
  }

  /// Whether this host still owns an open drawer route.
  ///
  /// A route being popped keeps its state mounted through the reverse
  /// transition, so `mounted` alone is not enough to reuse it. A route that
  /// is merely covered by a modal dialog (its own discard confirmation) is
  /// still active and must keep owning the drawer instead of stacking a new
  /// one.
  bool get acceptsTrackRequests {
    if (!mounted) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route == null) {
      return true;
    }
    final status = route.animation?.status;
    return route.isActive &&
        status != AnimationStatus.reverse &&
        status != AnimationStatus.dismissed;
  }

  void _reportState({required bool dirty, required bool saving}) {
    _dirty = dirty;
    _saving = saving;
  }

  Future<void> requestTrack(LibraryTrackSummary next) async {
    if (!mounted) {
      return;
    }
    if (next.id == _track.id) {
      // Editing the open track again keeps whatever is typed in the form.
      _waitingTrack = null;
      return;
    }
    if (_saving) {
      // A newer request replaces one already waiting for the save.
      _waitingTrack = next;
      return;
    }
    if (_dirty) {
      if (_askingDiscard) {
        return;
      }
      _askingDiscard = true;
      final discard = await showMixarConfirm<bool>(
        context: context,
        title: 'Discard changes?',
        actions: const [
          MixarDialogAction(
            label: 'Keep editing',
            value: false,
            variant: MixarButtonVariant.outline,
          ),
          MixarDialogAction(
            label: 'Discard',
            value: true,
            variant: MixarButtonVariant.destructive,
          ),
        ],
      );
      _askingDiscard = false;
      if (!mounted || discard != true) {
        return;
      }
    }
    setState(() {
      _track = next;
      _dirty = false;
      _saving = false;
    });
  }

  bool _handleSaveSucceeded() {
    final waiting = _waitingTrack;
    if (waiting != null) {
      _waitingTrack = null;
      setState(() {
        _track = waiting;
        _dirty = false;
        _saving = false;
      });
      return false;
    }
    return true;
  }

  void _handleSaveFailed() {
    _waitingTrack = null;
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < mixarDialogBreakpoint;
    return MixarToastClearance(
      insets: compact
          ? const EdgeInsets.only(bottom: 80)
          : const EdgeInsets.only(right: trackEditDrawerWidth),
      child: _TrackEditPanel(
        key: ValueKey(_track.id),
        transport: widget.transport,
        trackId: _track.id,
        track: _track,
        onStateChanged: _reportState,
        onSaveSucceeded: _handleSaveSucceeded,
        onSaveFailed: _handleSaveFailed,
      ),
    );
  }
}

/// Read-only total for the open track: imported baseline plus history plays.
///
/// The value is derived, not edited, so there is no field to type in. Only a
/// successful read prints a number; loading and failure keep a placeholder so a
/// missing count never reads as zero.
class _PlayCountRow extends ConsumerWidget {
  const new({required this.trackId});

  final String trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final count = ref.watch(trackPlayCountProvider(trackId));
    final text = count.when(
      skipLoadingOnReload: true,
      data: (value) => '$value',
      loading: () => '…',
      error: (_, _) => '—',
    );
    final style = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Play count', style: style),
        const SizedBox(width: 4),
        Text(text, style: style),
      ],
    );
  }
}

/// Five-star rating input.
///
/// Clicking a star sets that many stars; clicking the active star again clears
/// the rating, matching the tap-to-toggle behaviour of most library views. A
/// `Clear` link is offered as well so clearing is discoverable without knowing
/// the toggle.
class _StarRating extends StatelessWidget {
  const new({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final current = value ?? 0;
    final compact = MediaQuery.sizeOf(context).width < mixarDialogBreakpoint;
    final starTarget = compact ? 48.0 : 36.0;
    final muted = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Rating', style: muted),
            if (current > 0)
              Semantics(
                button: true,
                label: 'Clear rating',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(null),
                  child: Text(
                    'Clear',
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ),
              ),
          ],
        ),
        Row(
          children: [
            for (var star = 1; star <= 5; star++)
              Semantics(
                button: true,
                selected: current >= star,
                label: star == 1 ? '1 star' : '$star stars',
                excludeSemantics: true,
                onTap: () => onChanged(current == star ? null : star),
                child: GestureDetector(
                  key: ValueKey('rating-star-$star'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(current == star ? null : star),
                  child: SizedBox(
                    width: starTarget,
                    height: starTarget,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        current >= star ? '★' : '☆',
                        style: theme.typography.body.xl.copyWith(
                          fontSize: 24,
                          height: 1,
                          color: current >= star
                              ? theme.colors.primary
                              : theme.colors.mutedForeground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// None + the eight device colours, as swatches of their stored label.
class _ColorLabelPicker extends StatelessWidget {
  const new({required this.value, required this.onChanged});

  final LibraryColorLabel? value;
  final ValueChanged<LibraryColorLabel?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Colour label',
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 48 * 5,
            child: Wrap(
              spacing: 0,
              runSpacing: 0,
              children: [
                _Swatch(
                  label: 'None',
                  color: null,
                  selected: value == null,
                  onTap: () => onChanged(null),
                ),
                for (final label in colorLabelNames)
                  _Swatch(
                    label: colorLabelDisplayName(label),
                    color: colorLabelColor(label),
                    selected: value == label,
                    onTap: () => onChanged(label),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const new({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color ?? theme.colors.card,
                border: Border.all(
                  color: selected ? theme.colors.primary : theme.colors.border,
                  width: selected ? 2 : theme.style.borderWidth,
                ),
              ),
              child: color == null
                  ? Icon(
                      LucideIcons.x,
                      size: 14,
                      color: theme.colors.mutedForeground,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// One labelled group of form fields.
class _FormSection extends StatelessWidget {
  const new({
    required this.title,
    required this.topPadding,
    required this.gap,
    required this.child,
  });

  final String title;
  final double topPadding;
  final double gap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsets.only(top: topPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [
          Text(
            title,
            style: theme.typography.body.md.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colors.foreground,
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _TrackEditPanel extends HookConsumerWidget {
  const new({
    required this.transport,
    required this.trackId,
    required this.track,
    required this.onStateChanged,
    required this.onSaveSucceeded,
    required this.onSaveFailed,
    super.key,
  });

  final LibraryTransport transport;
  final String trackId;
  final LibraryTrackSummary track;
  final void Function({required bool dirty, required bool saving})
  onStateChanged;
  final bool Function() onSaveSucceeded;
  final VoidCallback onSaveFailed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final title = track.title ?? track.displayName;
    final artist = track.artist;

    final form = useForm<TrackFormField>(
      initialValues: {
        TrackFormField.title: track.title ?? '',
        TrackFormField.artist: track.artist ?? '',
        TrackFormField.album: track.album ?? '',
        TrackFormField.genre: track.genre ?? '',
        TrackFormField.bpm: _formatBpm(track.bpm),
        TrackFormField.key: track.key ?? '',
        TrackFormField.isrc: track.isrc ?? '',
        TrackFormField.year: _intText(track.year),
        TrackFormField.trackNumber: _intText(track.trackNumber),
        TrackFormField.discNumber: _intText(track.discNumber),
        TrackFormField.comment: track.comment ?? '',
      },
    );
    // The star rating and colour picker are not text fields, so they live
    // outside the form and participate in "is there anything to save" by
    // comparison.
    final rating = useState<int?>(track.rating);
    final color = useState<LibraryColorLabel?>(track.colorLabel);

    final hasChanges =
        form.listen(TrackFormField.values.toSet(), (get) => form.hasChanged) ||
        rating.value != track.rating ||
        color.value != track.colorLabel;
    final saving = useState(false);
    final saveError = useState<String?>(null);
    final allowPop = useState(false);
    final askingDiscard = useRef(false);
    final dismissed = useRef(false);
    useEffect(
      () =>
          () => dismissed.value = true,
      [],
    );
    useEffect(() {
      onStateChanged(dirty: hasChanges, saving: saving.value);
      return () {};
    }, [hasChanges, saving.value]);

    Future<void> askDiscard() async {
      if (saving.value) {
        // A save in flight owns dismissal: on success it closes the drawer,
        // and on failure it keeps the drawer open with the error. Asking to
        // discard here would race the write and leave a stale dirty baseline.
        return;
      }
      if (askingDiscard.value || !context.mounted) {
        return;
      }
      askingDiscard.value = true;
      final discard = await showMixarConfirm<bool>(
        context: context,
        title: 'Discard changes?',
        actions: const [
          MixarDialogAction(
            label: 'Keep editing',
            value: false,
            variant: MixarButtonVariant.outline,
          ),
          MixarDialogAction(
            label: 'Discard',
            value: true,
            variant: MixarButtonVariant.destructive,
          ),
        ],
      );
      askingDiscard.value = false;
      if (!context.mounted) {
        return;
      }
      if (discard != true) {
        // A save may have completed while the question was up; its allowed
        // pop must not stay armed for a later edit.
        allowPop.value = false;
        return;
      }
      allowPop.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) {
          return;
        }
        Navigator.of(context).maybePop();
      });
    }

    Future<void> save() async {
      if (saving.value) {
        return;
      }
      // Captured before the await: after it, `context`/`ref` may be unusable.
      // The container outlives this widget, so the outcome of the write is
      // always published — invalidating and reporting must not depend on the
      // drawer still being open.
      final container = ProviderScope.containerOf(context, listen: false);
      final navigator = Navigator.of(context);
      final route = ModalRoute.of(context);
      saving.value = true;
      saveError.value = null;
      try {
        // Snapshot the form before the first await. This settles two things at
        // once: after an await the hook form may be disposed (so it must not be
        // read), and because the snapshot is what gets written, a keystroke
        // landing during the re-read can never reach the full-replacement write
        // unvalidated — the values validated here are the values sent.
        final dirty = {
          for (final field in TrackFormField.values)
            field: form.isDirty({field}),
        };
        final values = {
          for (final field in TrackFormField.values)
            field: form.getValue<String>(field),
        };
        final ratingDirty = rating.value != track.rating;
        final colorDirty = color.value != track.colorLabel;
        bool isDirty(TrackFormField field) => dirty[field] ?? false;
        for (final field in TrackFormField.values) {
          if (isDirty(field) && !form.validateField(field)) {
            // The invalid field shows its error underneath it; nothing else
            // reports a dialog error through appNotice while the drawer is up.
            return;
          }
        }
        // Re-read for the untouched-field base: a concurrent analysis
        // persisting a beat grid, or a folder refresh, is at least not rolled
        // back by this save — this narrows the read-then-write window, it does
        // not close it (that needs a version check in the store).
        final current = await transport.getTrack(trackId: trackId);
        if (current == null) {
          // The row is gone: Store::update_track_metadata is a no-op for an
          // unknown id, so writing would report success, close the drawer and
          // drop every edit. Fail loudly instead.
          throw StateError('Track no longer exists in the library');
        }
        final base = current;
        // A field the user never touched writes back what is stored, so an
        // edit cannot rewrite or clear it (and an untouched BPM keeps its
        // stored precision instead of being re-parsed from the prefill text).
        String? edited(TrackFormField field, String? loaded) =>
            isDirty(field) ? values[field] : loaded;
        int? editedInt(TrackFormField field, int? loaded) =>
            isDirty(field) ? _parseOptionalInt(values[field]) : loaded;
        // Raw strings: trimming and key normalization happen Rust-side.
        await transport.updateTrackMetadata(
          trackId: trackId,
          title: edited(TrackFormField.title, base.title),
          artist: edited(TrackFormField.artist, base.artist),
          album: edited(TrackFormField.album, base.album),
          genre: edited(TrackFormField.genre, base.genre),
          bpm: isDirty(TrackFormField.bpm)
              ? parseBpm(values[TrackFormField.bpm])
              : base.bpm,
          key: edited(TrackFormField.key, base.key),
          isrc: edited(TrackFormField.isrc, base.isrc),
          rating: ratingDirty ? rating.value : base.rating,
          comment: edited(TrackFormField.comment, base.comment),
          year: editedInt(TrackFormField.year, base.year),
          trackNumber: editedInt(TrackFormField.trackNumber, base.trackNumber),
          discNumber: editedInt(TrackFormField.discNumber, base.discNumber),
          colorLabel: colorDirty ? color.value : base.colorLabel,
        );
        container
          ..invalidate(collectionTracksProvider)
          ..invalidate(driveResolvedByPathProvider)
          // The deck card reads the row through this family when the visible
          // table does not carry it (History/Drive tabs), so it would keep the
          // old title/key otherwise. Invalidating only this id's instance
          // avoids re-reading every cached row (each one an artwork-carrying
          // getTrack) on every save.
          ..invalidate(libraryTrackByIdProvider(trackId));
        if (dismissed.value) {
          return;
        }
        // The host decides whether a waiting switch replaces this track or
        // this save closes the drawer.
        final shouldClose = onSaveSucceeded();
        if (!shouldClose) {
          return;
        }
        // Let PopScope observe the allowed pop before popping. If a discard
        // question is on top, this route is not current: leave it alone and
        // do not arm its PopScope; the question's answer decides what happens.
        if (route != null && route.isCurrent) {
          allowPop.value = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (dismissed.value) {
              return;
            }
            // A dismissed route is still `mounted` while it animates out, so
            // `isCurrent` — not `context.mounted` — is the guard that stops a
            // second pop from taking the route underneath the drawer.
            if (route.isCurrent) {
              navigator.pop();
            }
          });
        }
      } on Object catch (e) {
        onSaveFailed();
        final closed =
            dismissed.value ||
            !context.mounted ||
            allowPop.value ||
            (route != null && !route.isCurrent && !askingDiscard.value);
        if (closed) {
          container.read(appNoticeProvider.notifier).setError('$e');
        } else {
          saveError.value = 'Could not save track: $e';
        }
      } finally {
        if (!dismissed.value) {
          saving.value = false;
        }
      }
    }

    final sectionTitleStyle = theme.typography.body.md.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colors.foreground,
    );
    final compact = MediaQuery.sizeOf(context).width < mixarDialogBreakpoint;
    final panelRadius = compact
        ? BorderRadius.vertical(
            top: Radius.circular(theme.style.borderRadius.dialog.topLeft.x),
          )
        : null;
    final panelBorder = compact
        ? Border.all(color: theme.colors.border, width: theme.style.borderWidth)
        : Border(
            left: BorderSide(
              color: theme.colors.border,
              width: theme.style.borderWidth,
            ),
          );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).maybePop();
        },
      },
      child: PopScope(
        canPop: !hasChanges || allowPop.value,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            unawaited(askDiscard());
          }
        },
        child: DecoratedBox(
          key: const Key('track-edit-surface'),
          // Fill stays behind the content; the edge rule is painted in the
          // foreground so the content cannot cover the hairline.
          decoration: BoxDecoration(
            color: theme.colors.card,
            borderRadius: panelRadius,
            boxShadow: kMixarFloatingShadow,
          ),
          child: ClipRRect(
            borderRadius: panelRadius ?? BorderRadius.zero,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: panelRadius,
                border: panelBorder,
              ),
              child: HookedForm(
                form: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 16 : 24,
                        12,
                        16,
                        12,
                      ),
                      child: Row(
                        children: [
                          SizedBox.square(
                            dimension: _editCoverSize,
                            child: TrackArtworkThumb(
                              trackId: trackId,
                              size: _editCoverSize,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.body.md.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (artist != null && artist.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.typography.body.sm.copyWith(
                                      color: theme.colors.mutedForeground,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          AppButton.icon(
                            variant: MixarButtonVariant.ghost,
                            size: compact ? MixarSize.xl : MixarSize.md,
                            semanticsLabel: 'Close',
                            onPress: () => Navigator.of(context).maybePop(),
                            child: const Icon(LucideIcons.x, size: 20),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          compact ? 16 : 24,
                          0,
                          compact ? 16 : 24,
                          32,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 12,
                                children: [
                                  Text(
                                    'Rating and colour',
                                    style: sectionTitleStyle,
                                  ),
                                  _StarRating(
                                    value: rating.value,
                                    onChanged: (value) => rating.value = value,
                                  ),
                                  _ColorLabelPicker(
                                    value: color.value,
                                    onChanged: (value) => color.value = value,
                                  ),
                                ],
                              ),
                            ),
                            _FormSection(
                              title: 'Main',
                              topPadding: 24,
                              gap: 16,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 16,
                                children: [
                                  _buildField(
                                    context,
                                    'Title',
                                    TrackFormField.title,
                                    autofocus: true,
                                  ),
                                  _buildField(
                                    context,
                                    'Artist',
                                    TrackFormField.artist,
                                  ),
                                  _buildField(
                                    context,
                                    'Album',
                                    TrackFormField.album,
                                  ),
                                  _buildField(
                                    context,
                                    'Genre',
                                    TrackFormField.genre,
                                  ),
                                ],
                              ),
                            ),
                            _FormSection(
                              title: 'Mixing',
                              topPadding: 24,
                              gap: 16,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 16,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: _buildField(
                                          context,
                                          'BPM',
                                          TrackFormField.bpm,
                                          // Decimal allowed: fractional BPMs
                                          // are supported end to end
                                          // (parseBpm, _formatBpm, the stored
                                          // column).
                                          keyboardType: _bpmKeyboardType,
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: _buildField(
                                          context,
                                          'Key',
                                          TrackFormField.key,
                                          hint: 'e.g. Am, or Camelot 8A',
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      if (track.energy case final energy?)
                                        Flexible(
                                          child: Text(
                                            'Energy · $energy/10',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.typography.body.sm
                                                .copyWith(
                                                  color: theme
                                                      .colors
                                                      .mutedForeground,
                                                ),
                                          ),
                                        )
                                      else
                                        const SizedBox.shrink(),
                                      _PlayCountRow(trackId: trackId),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            _FormSection(
                              title: 'Release',
                              topPadding: 24,
                              gap: 16,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 16,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: _buildField(
                                          context,
                                          'Year',
                                          TrackFormField.year,
                                          hint: 'Release year',
                                          keyboardType: TextInputType.number,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: _buildField(
                                          context,
                                          'Track #',
                                          TrackFormField.trackNumber,
                                          keyboardType: TextInputType.number,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: _buildField(
                                          context,
                                          'Disc #',
                                          TrackFormField.discNumber,
                                          keyboardType: TextInputType.number,
                                        ),
                                      ),
                                    ],
                                  ),
                                  _buildField(
                                    context,
                                    'ISRC',
                                    TrackFormField.isrc,
                                    hint:
                                        'International Standard Recording Code',
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 24),
                              child: _buildField(
                                context,
                                'Comment',
                                TrackFormField.comment,
                                maxLines: 3,
                                labelStyle: sectionTitleStyle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Outside the scroll area so the action stays reachable in
                    // short windows. Dismissal goes through PopScope above.
                    Padding(
                      padding: compact
                          ? const EdgeInsets.fromLTRB(16, 16, 16, 16)
                          : const EdgeInsets.fromLTRB(24, 16, 24, 24),
                      child: Builder(
                        builder: (_) {
                          final cancel = AppButton(
                            variant: MixarButtonVariant.outline,
                            mainAxisSize: compact
                                ? MainAxisSize.max
                                : MainAxisSize.min,
                            shrinkContent: compact,
                            onPress: () => Navigator.of(context).maybePop(),
                            child: const Text('Cancel'),
                          );
                          final saveButton = AppButton(
                            mainAxisSize: compact
                                ? MainAxisSize.max
                                : MainAxisSize.min,
                            shrinkContent: compact,
                            onPress: hasChanges && !saving.value ? save : null,
                            child: const Text('Save track'),
                          );
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 12,
                            children: [
                              if (saveError.value case final error?)
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight: math.min<double>(
                                      _editErrorMaxHeight,
                                      MediaQuery.sizeOf(context).height * 0.2,
                                    ),
                                  ),
                                  child: SingleChildScrollView(
                                    primary: false,
                                    child: MixarIconRow(
                                      icon: LucideIcons.circleAlert,
                                      tone: MixarIconRowTone.destructive,
                                      text: error,
                                    ),
                                  ),
                                ),
                              if (compact)
                                Row(
                                  spacing: 8,
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 48,
                                        child: cancel,
                                      ),
                                    ),
                                    Expanded(
                                      child: SizedBox(
                                        height: 48,
                                        child: saveButton,
                                      ),
                                    ),
                                  ],
                                )
                              else
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  spacing: 8,
                                  children: [cancel, saveButton],
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildField(
    BuildContext context,
    String label,
    TrackFormField field, {
    String? hint,
    TextInputType? keyboardType,
    int maxLines = 1,
    bool autofocus = false,
    TextStyle? labelStyle,
  }) {
    final theme = context.theme;
    final style =
        labelStyle ??
        theme.typography.body.sm.copyWith(
          color: theme.colors.mutedForeground,
          fontWeight: FontWeight.w400,
        );
    return HookedFormField<String, TrackFormField>(
      fieldHook: field,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      builder: (value, onChanged, error) => MixarInput(
        label: Text(label, style: style),
        hint: hint,
        keyboardType: keyboardType,
        maxLines: maxLines,
        autofocus: autofocus,
        initialValue: value,
        onChanged: onChanged,
        errorText: error,
      ),
    );
  }

  /// Optional integer prefills as plain decimal text (empty for `null`).
  static String _intText(int? value) => value?.toString() ?? '';

  /// Trimmed optional integer; empty or `0` clears the field.
  static int? _parseOptionalInt(String? raw) {
    final value = int.tryParse(raw?.trim() ?? '');
    return value == null || value <= 0 ? null : value;
  }

  /// `128.0` renders as `128`; everything else renders as its shortest exact
  /// text, so a stored `124.035` shows as `124.035` and round-trips through the
  /// field. Dart spells a whole number `128.0`, so the `.0` is stripped rather
  /// than calling `round()` — rounding a value beyond the 64-bit range (a
  /// stored `1e20` is valid: the store only rejects non-positive/non-finite)
  /// would clamp it into a wrong number. Extreme magnitudes fall back to
  /// fixed-point rather than scientific notation; `double.tryParse` reads both.
  static String _formatBpm(double? bpm) {
    if (bpm == null || !bpm.isFinite) {
      return '';
    }
    final shortest = bpm.toString();
    if (shortest.contains('e') || shortest.contains('E')) {
      // Prefer fixed-point, but only when it reads back to this exact value;
      // past 12 decimals it truncates to zero, and the (exponent) shortest
      // text is exact and still parses via double.tryParse.
      final fixed = bpm.toStringAsFixed(12);
      return double.tryParse(fixed) == bpm ? fixed : shortest;
    }
    return shortest.endsWith('.0')
        ? shortest.substring(0, shortest.length - 2)
        : shortest;
  }
}
