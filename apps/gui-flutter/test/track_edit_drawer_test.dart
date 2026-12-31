import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/history_refresh.dart';
import 'package:gui_flutter/providers/library/play_count_provider.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/app_notice.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/track_edit_drawer.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/header_safe_dialog_route.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

const _track = LibraryTrackSummary(
  id: 't1',
  displayName: 'Track',
  title: 'Track',
  artist: 'Artist',
  album: 'Album',
  genre: 'House',
  bpm: 128,
  key: 'Am',
  isrc: 'USRC1',
  rating: 4,
  energy: 7,
  year: 1999,
  trackNumber: 3,
  discNumber: 1,
  comment: 'Peak time',
  colorLabel: LibraryColorLabel.pink,
  path: '/tmp/t1.wav',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<FakeLibraryTransport> pumpDrawer(
    WidgetTester tester, [
    FakeLibraryTransport? transport,
  ]) async {
    final fake =
        transport ??
        FakeLibraryTransport(getTrackHandler: (id) async => _track);
    addTearDown(fake.dispose);
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryTransportProvider.overrideWith((ref) async => fake),
          appSettingsProvider.overrideWith(
            (ref) async => copyAppSettings(defaultAppSettings()),
          ),
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          home: Consumer(
            builder: (context, ref, _) => Center(
              child: GestureDetector(
                onTap: () => showTrackEditDrawer(
                  context,
                  ProviderScope.containerOf(context, listen: false),
                  trackId: _track.id,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return fake;
  }

  Finder saveButton() => find.ancestor(
    of: find.text('Save track'),
    matching: find.byType(AppButton),
  );

  Finder cancelButton() =>
      find.ancestor(of: find.text('Cancel'), matching: find.byType(AppButton));

  bool saveEnabled(WidgetTester tester) =>
      tester.widget<AppButton>(saveButton()).onPress != null;

  Finder fieldFor(String label) => find.descendant(
    of: find.widgetWithText(MixarInput, label),
    matching: find.byType(EditableText),
  );

  Finder fieldLabel(String label) => find.descendant(
    of: find.widgetWithText(MixarInput, label),
    matching: find.byType(Text),
  );

  /// The drawer's provider container, reached through a rendered widget.
  ProviderContainer playCountDrawerContainer(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.text('Play count')),
        listen: false,
      );

  Future<void> chooseAndSave(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pump();
    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();
  }

  testWidgets('drawer prefills and saves every editable field', (tester) async {
    final fake = await pumpDrawer(tester);
    expect(find.text('Energy · 7/10'), findsOneWidget);
    expect(fieldFor('Energy'), findsNothing);

    for (final label in [
      'Title',
      'Artist',
      'Album',
      'Genre',
      'BPM',
      'Key',
      'ISRC',
      'Year',
      'Track #',
      'Disc #',
      'Comment',
    ]) {
      expect(fieldFor(label), findsOneWidget, reason: '$label field rendered');
    }
    expect(tester.widget<EditableText>(fieldFor('BPM')).controller.text, '128');
    expect(find.text('★'), findsNWidgets(4), reason: 'four filled stars');
    expect(find.text('☆'), findsNWidgets(1), reason: 'one empty star');
    expect(
      tester.widget<EditableText>(fieldFor('Year')).controller.text,
      '1999',
    );
    expect(
      tester.widget<EditableText>(fieldFor('Track #')).controller.text,
      '3',
    );
    expect(
      tester.widget<EditableText>(fieldFor('Disc #')).controller.text,
      '1',
    );
    expect(
      tester.widget<EditableText>(fieldFor('Comment')).controller.text,
      'Peak time',
    );

    await tester.ensureVisible(find.byKey(const ValueKey('rating-star-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rating-star-5')));
    await tester.pump();
    await tester.enterText(fieldFor('Title'), 'Edited Title');
    await tester.enterText(fieldFor('Artist'), 'Edited Artist');
    await tester.enterText(fieldFor('Album'), 'Edited Album');
    await tester.enterText(fieldFor('Genre'), 'Techno');
    await tester.enterText(fieldFor('BPM'), '128.5');
    await tester.enterText(fieldFor('Key'), '8A');
    await tester.enterText(fieldFor('ISRC'), 'NEW1');
    await tester.enterText(fieldFor('Year'), '2024');
    await tester.enterText(fieldFor('Track #'), '7');
    await tester.enterText(fieldFor('Disc #'), '2');
    await tester.enterText(fieldFor('Comment'), 'Warm up');
    await tester.pump();

    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();

    final call = fake.updateTrackMetadataCalls.single;
    expect(call.trackId, 't1');
    expect(call.title, 'Edited Title');
    expect(call.artist, 'Edited Artist');
    expect(call.album, 'Edited Album');
    expect(call.genre, 'Techno');
    expect(call.bpm, 128.5);
    // Raw strings: trimming / Camelot normalization happens Rust-side.
    expect(call.key, '8A');
    expect(call.isrc, 'NEW1');
    expect(call.rating, 5);
    expect(call.year, 2024);
    expect(call.trackNumber, 7);
    expect(call.discNumber, 2);
    expect(call.comment, 'Warm up');
    expect(call.colorLabel, LibraryColorLabel.pink, reason: 'colour untouched');
    expect(
      find.text('Save track'),
      findsNothing,
      reason: 'drawer popped on save',
    );
  });

  testWidgets('colour picker saves the selected label', (tester) async {
    final fake = await pumpDrawer(tester);

    await chooseAndSave(tester, find.bySemanticsLabel('Blue'));
    expect(
      fake.updateTrackMetadataCalls.single.colorLabel,
      LibraryColorLabel.blue,
    );
  });

  testWidgets('colour picker clears the label through None', (tester) async {
    final fake = await pumpDrawer(tester);

    await chooseAndSave(tester, find.bySemanticsLabel('None'));
    expect(fake.updateTrackMetadataCalls.single.colorLabel, isNull);
  });

  testWidgets('tapping the active star clears the rating', (tester) async {
    final fake = await pumpDrawer(tester);

    await tester.ensureVisible(find.byKey(const ValueKey('rating-star-4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rating-star-4')));
    await tester.pump();
    expect(find.text('★'), findsNothing, reason: 'toggled to unrated');
    expect(
      find.text('Clear'),
      findsNothing,
      reason: 'Clear hides when there is no rating to clear',
    );

    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();
    expect(fake.updateTrackMetadataCalls.single.rating, isNull);
  });

  testWidgets('star rating sets the value', (tester) async {
    final fake = await pumpDrawer(tester);

    await tester.ensureVisible(find.byKey(const ValueKey('rating-star-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rating-star-3')));
    await tester.pump();
    expect(find.text('★'), findsNWidgets(3));
    expect(find.text('☆'), findsNWidgets(2));

    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();
    expect(fake.updateTrackMetadataCalls.single.rating, 3);
  });

  testWidgets('Save is disabled until a field changes', (tester) async {
    await pumpDrawer(tester);

    expect(saveEnabled(tester), isFalse, reason: 'no edits yet');

    await tester.enterText(fieldFor('Title'), 'Edited Title');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);

    // Reverting to the loaded value disables it again.
    await tester.enterText(fieldFor('Title'), 'Track');
    await tester.pump();
    expect(saveEnabled(tester), isFalse);
  });

  testWidgets('reverting a field disables Save again', (tester) async {
    await pumpDrawer(tester);

    await tester.enterText(fieldFor('Artist'), '  Artist  ');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);

    // Back to the loaded value: nothing left to persist.
    await tester.enterText(fieldFor('Artist'), 'Artist');
    await tester.pump();
    expect(saveEnabled(tester), isFalse);
  });

  testWidgets('groups are Rating and colour, Main, Mixing, Release, Comment', (
    tester,
  ) async {
    await pumpDrawer(tester);

    final headings = [
      'Rating and colour',
      'Main',
      'Mixing',
      'Release',
      'Comment',
    ];
    var previousTop = double.negativeInfinity;
    for (final heading in headings) {
      final finder = find.text(heading);
      expect(finder, findsOneWidget, reason: '$heading heading');
      final top = tester.getTopLeft(finder).dy;
      expect(top, greaterThan(previousTop), reason: '$heading comes next');
      previousTop = top;
    }

    // Title, Artist, Album, Genre live in Main, in that order.
    final mainFields = ['Title', 'Artist', 'Album', 'Genre'];
    var previousFieldTop = double.negativeInfinity;
    for (final label in mainFields) {
      final top = tester.getTopLeft(fieldLabel(label)).dy;
      expect(top, greaterThan(previousFieldTop), reason: '$label comes next');
      previousFieldTop = top;
    }

    // BPM and Key share one row, Energy/play count are one plain text row.
    final bpm = tester.getTopLeft(fieldLabel('BPM'));
    final key = tester.getTopLeft(fieldLabel('Key'));
    expect(key.dy, moreOrLessEquals(bpm.dy, epsilon: 1));
    expect(key.dx, greaterThan(bpm.dx));
    expect(
      tester.getTopLeft(find.text('Energy · 7/10')).dy,
      greaterThan(tester.getBottomLeft(fieldFor('BPM')).dy),
    );

    // Year, Track # and Disc # share one row, with ISRC below them.
    final year = tester.getTopLeft(fieldLabel('Year'));
    final track = tester.getTopLeft(fieldLabel('Track #'));
    final disc = tester.getTopLeft(fieldLabel('Disc #'));
    expect(track.dy, moreOrLessEquals(year.dy, epsilon: 1));
    expect(disc.dy, moreOrLessEquals(year.dy, epsilon: 1));
    expect(track.dx, greaterThan(year.dx));
    expect(disc.dx, greaterThan(track.dx));
    expect(tester.getTopLeft(fieldLabel('ISRC')).dy, greaterThan(year.dy));
  });

  testWidgets('energy and play count are text, not fields', (tester) async {
    await pumpDrawer(tester);

    expect(find.text('Energy · 7/10'), findsOneWidget);
    expect(find.text('Play count'), findsOneWidget);
    expect(find.widgetWithText(MixarInput, 'Energy'), findsNothing);
    expect(find.widgetWithText(MixarInput, 'Play count'), findsNothing);
  });

  testWidgets('stars are 24 with Clear at the right', (tester) async {
    await pumpDrawer(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('rating-star-1')));
    await tester.pumpAndSettle();

    final widths = [
      for (var star = 1; star <= 5; star++)
        tester.getSize(find.byKey(ValueKey('rating-star-$star'))).width,
    ];
    expect(widths.toSet().length, 1, reason: 'each star gets an equal target');
    expect(widths.first, 36, reason: '36px press target around the 24px star');

    final glyph = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('rating-star-5')),
        matching: find.byType(Text),
      ),
    );
    expect(glyph.style?.fontSize, 24);

    final screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final clear = tester.getRect(find.text('Clear'));
    expect(
      clear.right,
      moreOrLessEquals(screenWidth - 24, epsilon: 1),
      reason: 'Clear sits at the right of the drawer content',
    );
    expect(
      clear.top,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('rating-star-1'))).dy,
      ),
    );
  });

  testWidgets('Cancel and Save track sit at the right, 8 apart', (
    tester,
  ) async {
    await pumpDrawer(tester);
    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();

    final screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final save = tester.getRect(saveButton());
    final cancel = tester.getRect(cancelButton());
    expect(save.height, moreOrLessEquals(36, epsilon: 0.5));
    expect(cancel.height, moreOrLessEquals(36, epsilon: 0.5));
    expect(save.right, moreOrLessEquals(screenWidth - 24, epsilon: 0.5));
    expect(cancel.right + 8, moreOrLessEquals(save.left, epsilon: 0.5));
    expect(cancel.top, moreOrLessEquals(save.top, epsilon: 0.5));
  });

  testWidgets('an invalid BPM shows its error under BPM', (tester) async {
    final fake = await pumpDrawer(tester);

    await tester.enterText(fieldFor('BPM'), 'abc');
    // A frame must pass for Save to pick up the edit, as in real use.
    await tester.pump();
    expect(saveEnabled(tester), isTrue, reason: 'unparseable BPM is a change');
    final error = find.text('BPM must be a positive number');
    expect(
      error,
      findsOneWidget,
      reason: 'validated on interaction, before Save is pressed',
    );
    expect(
      find.descendant(
        of: find.widgetWithText(MixarInput, 'BPM'),
        matching: error,
      ),
      findsOneWidget,
      reason: 'the error belongs under the BPM field',
    );
    expect(
      tester.getTopLeft(error).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(fieldFor('BPM')).dy),
    );

    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();

    expect(fake.updateTrackMetadataCalls, isEmpty);
    expect(
      find.text('Save track'),
      findsOneWidget,
      reason: 'drawer stays open',
    );
    final container = ProviderScope.containerOf(
      tester.element(find.text('Save track')),
    );
    expect(
      container.read(appNoticeProvider),
      isNull,
      reason: 'field errors stay inline, with no toast',
    );
  });
  testWidgets('an untouched invalid prefill does not block other edits', (
    tester,
  ) async {
    // A track stored with a bogus BPM (e.g. a malformed file tag) must not
    // stop the user from editing the title.
    final fake = FakeLibraryTransport(
      getTrackHandler: (id) async => const LibraryTrackSummary(
        id: 't1',
        displayName: 'Track',
        title: 'Track',
        bpm: -4,
        path: '/tmp/t1.wav',
      ),
    );
    await pumpDrawer(tester, fake);

    expect(
      tester.widget<EditableText>(fieldFor('BPM')).controller.text,
      '-4',
      reason: 'pre-existing invalid value is shown as-is',
    );

    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);

    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();

    final call = fake.updateTrackMetadataCalls.single;
    expect(call.title, 'Edited');
    // The untouched invalid BPM is sent back as stored: neither cleared nor
    // allowed to fail the save (the store accepts an unchanged value).
    expect(call.bpm, -4);
    expect(
      find.text('Save track'),
      findsNothing,
      reason: 'drawer popped on save',
    );
  });

  testWidgets('untouched fields round-trip verbatim', (tester) async {
    // Stored 124.035 must show as 124.035 (not a rounded form) so an edit to
    // the title can never commit a BPM the user never saw.
    final fake = FakeLibraryTransport(
      getTrackHandler: (id) async => const LibraryTrackSummary(
        id: 't1',
        displayName: 'Track',
        title: 'Track',
        artist: 'Art',
        genre: 'House',
        bpm: 124.035,
        key: 'Am',
        isrc: 'OLD1',
        path: '/tmp/t1.wav',
      ),
    );
    await pumpDrawer(tester, fake);

    expect(
      tester.widget<EditableText>(fieldFor('BPM')).controller.text,
      '124.035',
    );

    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();
    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();

    final call = fake.updateTrackMetadataCalls.single;
    expect(call.title, 'Edited');
    expect(call.bpm, 124.035, reason: 'stored precision kept');
    expect(call.album, isNull, reason: 'a stored null stays null');
    expect(call.genre, 'House');
    expect(call.key, 'Am');
    expect(call.isrc, 'OLD1');
    expect(call.artist, 'Art', reason: 'untouched non-null round-trips');
  });

  testWidgets('an invalid key is reported inline', (tester) async {
    final fake = await pumpDrawer(tester);

    await tester.enterText(fieldFor('Key'), 'nonsense');
    await tester.pump();
    expect(
      find.text('Use a musical key (Am) or Camelot code (8A)'),
      findsOneWidget,
    );

    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();
    expect(fake.updateTrackMetadataCalls, isEmpty, reason: 'save blocked');

    // A Camelot code the Rust path can normalize passes validation.
    await tester.enterText(fieldFor('Key'), '8A');
    await tester.pump();
    expect(
      find.text('Use a musical key (Am) or Camelot code (8A)'),
      findsNothing,
    );
  });

  testWidgets('dismissing the drawer does not save', (tester) async {
    final fake = await pumpDrawer(tester);

    await tester.enterText(fieldFor('Title'), 'Discarded');
    await tester.pump();

    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(fake.updateTrackMetadataCalls, isEmpty);
    expect(find.text('Save track'), findsNothing, reason: 'drawer closed');
  });

  testWidgets('closing with changes asks "Discard changes?"', (tester) async {
    final fake = await pumpDrawer(tester);
    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();

    // Close button: Keep editing keeps the drawer and the typed text.
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    expect(find.text('Keep editing'), findsOneWidget);
    expect(find.text('Discard'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Save track'), findsOneWidget);
    expect(
      tester.widget<EditableText>(fieldFor('Title')).controller.text,
      'Edited',
    );

    // Cancel asks too; Discard closes without saving.
    await tester.tap(cancelButton());
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Save track'), findsNothing, reason: 'drawer closed');
    expect(fake.updateTrackMetadataCalls, isEmpty);
  });

  testWidgets('Esc with changes asks "Discard changes?"', (tester) async {
    final fake = await pumpDrawer(tester);
    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Save track'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Save track'), findsNothing, reason: 'drawer closed');
    expect(fake.updateTrackMetadataCalls, isEmpty);
  });

  testWidgets('Keep editing after a save finishes still guards later edits', (
    tester,
  ) async {
    var reads = 0;
    final gate = Completer<void>();
    final fake = FakeLibraryTransport(
      getTrackHandler: (id) async {
        reads++;
        if (reads == 2) {
          await gate.future;
        }
        return _track;
      },
    );
    await pumpDrawer(tester, fake);

    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();
    await tester.tap(find.text('Save track'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    // The save finishes while the question is still on top.
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Save track'), findsOneWidget, reason: 'drawer stays');
    expect(fake.updateTrackMetadataCalls, hasLength(1));

    await tester.enterText(fieldFor('Title'), 'Another edit');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(
      find.text('Discard changes?'),
      findsOneWidget,
      reason: 'the allowed pop from the finished save is not left armed',
    );
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
  });

  testWidgets('closing without changes does not ask', (tester) async {
    await pumpDrawer(tester);

    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Save track'), findsNothing, reason: 'drawer closed');

    // Cancel and Esc behave the same way with nothing typed.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(cancelButton());
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Save track'), findsNothing);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Save track'), findsNothing);
  });

  testWidgets('opens in the body, below the titlebar', (tester) async {
    await pumpDrawer(tester);

    // The drawer's stage is the body, same as the library drawer: flush to the
    // right edge but never over the window controls.
    final surface = tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.text('Save track'),
            matching: find.byType(DecoratedBox),
          ),
        )
        .firstWhere((box) {
          final decoration = box.decoration;
          return decoration is BoxDecoration && decoration.border != null;
        });
    final rect = tester.getRect(find.byWidget(surface));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;

    expect(rect.top, kAppHeaderHeight);
    expect(rect.right, screen.width);
    expect(rect.height, screen.height - kAppHeaderHeight);
    // Its own left rule stays: the panel is still set apart from the list.
    expect(
      ((surface.decoration as BoxDecoration).border! as Border).left.width,
      greaterThan(0),
    );
    // The visible dim stops at the header, so the titlebar stays bright.
    final barrier = tester
        .widgetList<ModalBarrier>(find.byType(ModalBarrier))
        .firstWhere((b) => b.color == kMixarDialogScrimColor);
    expect(tester.getRect(find.byWidget(barrier)).top, kAppHeaderHeight);

    // A titlebar press must not dismiss the drawer.
    await tester.tapAt(const Offset(40, 20));
    await tester.pumpAndSettle();
    expect(find.text('Save track'), findsOneWidget);
  });

  testWidgets('tapping the barrier closes without saving', (tester) async {
    final fake = await pumpDrawer(tester);

    await tester.enterText(fieldFor('Title'), 'Discarded');
    await tester.pump();

    // Derive the barrier point from the drawer's own geometry: half way to
    // whatever the panel's left edge actually is, so a width/layout change
    // moves the tap with it instead of leaving a magic coordinate behind.
    final saveTopLeft = tester.getTopLeft(find.text('Save track'));
    await tester.tapAt(Offset(saveTopLeft.dx / 2, saveTopLeft.dy));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(fake.updateTrackMetadataCalls, isEmpty);
    expect(find.text('Save track'), findsNothing, reason: 'drawer closed');
  });

  testWidgets(
    'a failed save keeps the drawer and the text, and shows the error '
    'above the buttons',
    (tester) async {
      final fake = await pumpDrawer(tester);
      fake.updateTrackMetadataHandler = (call) async =>
          throw StateError('backend down');

      await tester.enterText(fieldFor('Title'), 'Edited');
      await tester.pump();
      await tester.tap(find.text('Save track'));
      await tester.pumpAndSettle();

      expect(
        find.text('Save track'),
        findsOneWidget,
        reason: 'drawer stays open',
      );
      expect(
        tester.widget<EditableText>(fieldFor('Title')).controller.text,
        'Edited',
        reason: 'typed text stays',
      );
      final error = find.textContaining('backend down');
      expect(error, findsOneWidget);
      expect(
        tester.getBottomLeft(error).dy,
        lessThanOrEqualTo(tester.getTopLeft(saveButton()).dy),
        reason: 'error sits above the buttons',
      );
      final container = ProviderScope.containerOf(
        tester.element(find.text('Save track')),
      );
      expect(
        container.read(appNoticeProvider),
        isNull,
        reason: 'the failure is shown inline, not as a toast',
      );
      // `saving` is cleared in finally, so the user can retry.
      expect(saveEnabled(tester), isTrue, reason: 'saving reset after failure');
      expect(fake.updateTrackMetadataCalls, hasLength(1));
    },
  );

  testWidgets('the error goes away when saving again', (tester) async {
    final fake = await pumpDrawer(tester);
    final gate = Completer<void>();
    var calls = 0;
    fake.updateTrackMetadataHandler = (call) async {
      calls++;
      if (calls == 1) {
        throw StateError('backend down');
      }
      await gate.future;
    };

    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();
    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();
    expect(find.textContaining('backend down'), findsOneWidget);

    await tester.tap(find.text('Save track'));
    await tester.pump();
    expect(
      find.textContaining('backend down'),
      findsNothing,
      reason: 'the previous error clears as soon as saving again',
    );
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Save track'), findsNothing, reason: 'drawer popped');
    expect(fake.updateTrackMetadataCalls, hasLength(2));
  });

  testWidgets('a late save failure after closing reports through appNotice', (
    tester,
  ) async {
    var reads = 0;
    final gate = Completer<void>();
    final fake =
        FakeLibraryTransport(
            getTrackHandler: (id) async {
              reads++;
              if (reads == 2) {
                await gate.future;
              }
              return _track;
            },
          )
          ..updateTrackMetadataHandler = (call) async =>
              throw StateError('late failure');
    await pumpDrawer(tester, fake);

    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();
    await tester.tap(find.text('Save track'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Save track'), findsNothing, reason: 'drawer closed');

    gate.complete();
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.text('open')),
    );
    expect(
      container.read(appNoticeProvider)?.message,
      contains('late failure'),
      reason: 'a save finishing after the drawer closed reports as before',
    );
  });

  testWidgets('a track that vanished reports and opens no drawer', (
    tester,
  ) async {
    final fake = FakeLibraryTransport(getTrackHandler: (id) async => null);
    await pumpDrawer(tester, fake);

    expect(
      find.text('Save track'),
      findsNothing,
      reason: 'no drawer without a row',
    );
    final container = ProviderScope.containerOf(
      tester.element(find.text('open')),
    );
    expect(
      container.read(appNoticeProvider)?.message,
      'Track no longer exists in the library',
    );
    expect(fake.getTrackCalls, ['t1'], reason: 'asked for the tapped row');
  });

  testWidgets('a row dropped before saving fails instead of pretending', (
    tester,
  ) async {
    // Open on a real row, then let a re-scan drop it before Save runs: the
    // store would no-op for an unknown id, so the save must fail loudly
    // rather than close the drawer and lose the edit.
    var reads = 0;
    final fake = FakeLibraryTransport(
      getTrackHandler: (id) async => ++reads == 1 ? _track : null,
    );
    await pumpDrawer(tester, fake);

    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();
    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();

    expect(fake.updateTrackMetadataCalls, isEmpty, reason: 'no phantom write');
    expect(
      find.text('Save track'),
      findsOneWidget,
      reason: 'drawer stays open',
    );
    expect(find.textContaining('Track no longer exists'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Save track')),
    );
    expect(
      container.read(appNoticeProvider),
      isNull,
      reason: 'the failure is shown inline, not as a toast',
    );
    expect(saveEnabled(tester), isTrue, reason: 'saving reset, retry possible');
  });

  testWidgets('dismissing during the save re-read still persists the edit', (
    tester,
  ) async {
    // Tap Save, then dismiss while the re-read is in flight. `dismissed` only
    // flips on disposal (useEffect cleanup), so the pop is run to completion
    // before the gate opens — otherwise the test would pass even with a
    // pre-write `if (dismissed.value) return;` guard, i.e. it would not cover
    // the regression it exists for.
    var reads = 0;
    final gate = Completer<void>();
    final fake = FakeLibraryTransport(
      getTrackHandler: (id) async {
        reads++;
        if (reads == 2) {
          await gate.future;
        }
        return _track;
      },
    );
    await pumpDrawer(tester, fake);

    await tester.enterText(fieldFor('Title'), 'Edited');
    await tester.pump();
    await tester.tap(find.text('Save track'));
    await tester.pump(); // Save is in flight, blocked on the gate
    expect(fake.updateTrackMetadataCalls, isEmpty);

    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    // Finish the pop transition so the panel is disposed and `dismissed` is
    // true when the re-read resumes.
    await tester.pumpAndSettle();
    expect(find.text('Save track'), findsNothing, reason: 'panel disposed');

    gate.complete();
    await tester.pumpAndSettle();

    expect(
      fake.updateTrackMetadataCalls.single.title,
      'Edited',
      reason: 'the requested save is not abandoned by dismissal',
    );
  });

  testWidgets('clearing a field sends blank so the column is cleared', (
    tester,
  ) async {
    final fake = await pumpDrawer(tester);

    expect(
      tester.widget<EditableText>(fieldFor('Album')).controller.text,
      'Album',
    );
    await tester.enterText(fieldFor('Album'), '');
    await tester.pump();
    expect(saveEnabled(tester), isTrue, reason: 'clearing is a change');

    await tester.tap(find.text('Save track'));
    await tester.pumpAndSettle();

    final call = fake.updateTrackMetadataCalls.single;
    expect(
      call.album,
      '',
      reason: 'blank reaches the store, which clears the column',
    );
    expect(call.title, 'Track', reason: 'other fields stay as loaded');
  });

  testWidgets('long metadata keeps the header one line and Save reachable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const longTrack = LibraryTrackSummary(
      id: 't1',
      displayName: 'Long',
      title:
          'A very long track title that would wrap across several lines '
          'if the header let it',
      artist:
          'An equally long artist name that would otherwise grow the '
          'non-scrolling header',
      path: '/tmp/t1.wav',
    );
    await pumpDrawer(
      tester,
      FakeLibraryTransport(getTrackHandler: (id) async => longTrack),
    );

    // A RenderFlex overflow surfaces as a test exception; the header must clip
    // both lines instead of growing until Save leaves the drawer.
    expect(tester.takeException(), isNull);
    final save = saveButton();
    expect(save, findsOneWidget);
    expect(tester.getBottomLeft(save).dy, lessThanOrEqualTo(600));
  });

  testWidgets('drawer shows the read-only play count for its track', (
    tester,
  ) async {
    final fake = await pumpDrawer(
      tester,
      FakeLibraryTransport(
        getTrackHandler: (id) async => _track,
        trackPlayCountHandler: (id) async => 12,
      ),
    );
    expect(find.text('Play count'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(
      find.widgetWithText(MixarInput, 'Play count'),
      findsNothing,
      reason: 'the count is derived, not an editable metadata field',
    );
    expect(fake.trackPlayCountCalls, [_track.id]);
  });

  testWidgets('a failed count does not read as zero', (tester) async {
    await pumpDrawer(
      tester,
      FakeLibraryTransport(
        getTrackHandler: (id) async => _track,
        trackPlayCountHandler: (id) async => throw StateError('no history'),
      ),
    );
    expect(find.text('0'), findsNothing);
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('a successful zero is shown as 0', (tester) async {
    await pumpDrawer(
      tester,
      FakeLibraryTransport(
        getTrackHandler: (id) async => _track,
        trackPlayCountHandler: (id) async => 0,
      ),
    );
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('the count reloads when the history refresh tick bumps', (
    tester,
  ) async {
    var count = 12;
    await pumpDrawer(
      tester,
      FakeLibraryTransport(
        getTrackHandler: (id) async => _track,
        trackPlayCountHandler: (id) async => count,
      ),
    );
    expect(find.text('12'), findsOneWidget);
    count = 13;
    final container = playCountDrawerContainer(tester);
    container.read(historyRefreshTickProvider.notifier).bump();
    await tester.pumpAndSettle();
    expect(find.text('13'), findsOneWidget);
  });

  testWidgets('a slow response for another track cannot overwrite this one', (
    tester,
  ) async {
    final other = Completer<int>();
    final fake = FakeLibraryTransport(
      getTrackHandler: (id) async => _track,
      trackPlayCountHandler: (id) =>
          id == _track.id ? Future<int>.value(12) : other.future,
    );
    await pumpDrawer(tester, fake);
    expect(find.text('12'), findsOneWidget);
    final container = playCountDrawerContainer(tester);
    // A previous drawer (or any caller) is still resolving another track.
    final subscription = container.listen(
      trackPlayCountProvider('other-track'),
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    other.complete(99);
    await tester.pump();
    expect(find.text('12'), findsOneWidget);
    expect(find.text('99'), findsNothing);
  });

  testWidgets('a stale earlier response cannot overwrite a newer one', (
    tester,
  ) async {
    var calls = 0;
    final stale = Completer<int>();
    await pumpDrawer(
      tester,
      FakeLibraryTransport(
        getTrackHandler: (id) async => _track,
        trackPlayCountHandler: (id) {
          calls++;
          return switch (calls) {
            1 => Future<int>.value(12),
            2 => stale.future,
            _ => Future<int>.value(14),
          };
        },
      ),
    );
    expect(find.text('12'), findsOneWidget);
    final container = playCountDrawerContainer(tester);
    // The first refresh is still in flight when a second one supersedes it.
    container.read(historyRefreshTickProvider.notifier).bump();
    await tester.pump();
    container.read(historyRefreshTickProvider.notifier).bump();
    await tester.pumpAndSettle();
    expect(find.text('14'), findsOneWidget);
    stale.complete(13);
    await tester.pumpAndSettle();
    expect(
      find.text('14'),
      findsOneWidget,
      reason: 'the old result is dropped',
    );
    expect(find.text('13'), findsNothing);
  });
}
