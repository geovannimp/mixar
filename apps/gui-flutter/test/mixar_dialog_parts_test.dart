import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/widgets/settings/settings_checkbox.dart';
import 'package:gui_flutter/widgets/shell/mixar_choice_list.dart';
import 'package:gui_flutter/widgets/shell/mixar_choice_tiles.dart';
import 'package:gui_flutter/widgets/shell/mixar_icon_row.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpPart(
    WidgetTester tester,
    Widget child, {
    Size surfaceSize = const Size(800, 600),
  }) async {
    await tester.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Scaffold(
          body: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    );
  }

  Widget choiceListHarness({
    required String initial,
    required ValueChanged<String> onChanged,
    double width = 432,
  }) {
    return SizedBox(
      width: width,
      child: Builder(
        builder: (_) =>
            _ChoiceListHarness(initial: initial, onChanged: onChanged),
      ),
    );
  }

  testWidgets('choice list: radio inset equals text inset', (tester) async {
    await pumpPart(
      tester,
      choiceListHarness(initial: 'csv', onChanged: (_) {}),
    );

    final rows = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.inMutuallyExclusiveGroup == true,
    );
    expect(rows, findsNWidgets(3));

    final labels = ['CSV', 'M3U8', 'Plain text'];
    for (var i = 0; i < labels.length; i++) {
      final row = tester.getRect(rows.at(i));
      final label = tester.getRect(find.text(labels[i]));
      final radio = tester.getRect(
        find
            .descendant(
              of: rows.at(i),
              matching: find.byWidgetPredicate((widget) {
                return widget is DecoratedBox &&
                    widget.decoration is BoxDecoration &&
                    (widget.decoration as BoxDecoration).shape ==
                        BoxShape.circle;
              }),
            )
            .first,
      );
      expect(label.left - row.left, 16, reason: '${labels[i]} text inset');
      expect(row.right - radio.right, 16, reason: '${labels[i]} radio inset');
      expect(
        radio.center.dy,
        closeTo(row.center.dy, 0.01),
        reason: '${labels[i]} radio vertically centred',
      );
    }
  });

  testWidgets('choice list: pressing a row and arrow keys change the value', (
    tester,
  ) async {
    var value = 'csv';
    await pumpPart(
      tester,
      StatefulBuilder(
        builder: (context, setState) => choiceListHarness(
          initial: value,
          onChanged: (next) => setState(() => value = next),
        ),
      ),
    );

    await tester.tap(find.text('M3U8'));
    await tester.pump();
    expect(value, 'm3u8');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(value, 'text');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(value, 'm3u8');
  });

  testWidgets('choice list: each row is announced as a radio with its state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpPart(
      tester,
      choiceListHarness(initial: 'csv', onChanged: (_) {}),
    );

    expect(
      tester.getSemantics(find.text('CSV')),
      isSemantics(
        label: 'CSV\nTrack, artist, time and deck in a spreadsheet.',
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('M3U8')),
      isSemantics(
        label: 'M3U8\nA playlist file for players and DJ apps.',
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: false,
      ),
    );
    expect(
      tester.getSemantics(find.text('Plain text')),
      isSemantics(
        label: 'Plain text\nA readable list for sharing or printing.',
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: false,
      ),
    );
    semantics.dispose();
  });

  testWidgets('choice tiles: equal widths, check mark only on the chosen one', (
    tester,
  ) async {
    var value = 'folder';
    await pumpPart(
      tester,
      SizedBox(
        width: 432,
        child: StatefulBuilder(
          builder: (context, setState) => MixarChoiceTiles<String>(
            value: value,
            choices: const [
              MixarChoice(
                value: 'folder',
                label: 'Folder',
                icon: LucideIcons.folder,
              ),
              MixarChoice(
                value: 'playlist',
                label: 'Playlist',
                icon: LucideIcons.listMusic,
              ),
              MixarChoice(
                value: 'smart',
                label: 'Smart playlist',
                icon: LucideIcons.sparkles,
              ),
            ],
            onChanged: (next) => setState(() => value = next),
          ),
        ),
      ),
    );

    final tileRects = [
      for (final label in ['Folder', 'Playlist', 'Smart playlist'])
        tester.getRect(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(GestureDetector),
          ),
        ),
    ];
    expect(tileRects[0].width, closeTo(tileRects[1].width, 0.01));
    expect(tileRects[1].width, closeTo(tileRects[2].width, 0.01));
    expect(tileRects[0].height, greaterThanOrEqualTo(84));
    expect(tileRects[1].height, tileRects[0].height);
    expect(tileRects[2].height, tileRects[0].height);

    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    final checkRect = tester.getRect(find.byIcon(LucideIcons.check));
    expect(tileRects[0].contains(checkRect.center), isTrue);

    await tester.tap(find.text('Playlist'));
    await tester.pump();
    expect(value, 'playlist');
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    final movedCheck = tester.getRect(find.byIcon(LucideIcons.check));
    expect(tileRects[1].contains(movedCheck.center), isTrue);
  });

  testWidgets('icon row: icon centred on the first line without a heading', (
    tester,
  ) async {
    const text =
        'Removed every track that only this collection uses and its history';
    await pumpPart(
      tester,
      const SizedBox(
        width: 300,
        child: MixarIconRow(icon: LucideIcons.folderX, text: text),
      ),
    );

    final textFinder = find.text(text);
    final textWidget = tester.widget<Text>(textFinder);
    final style = textWidget.style!;
    final lineHeight = style.fontSize! * style.height!;
    final textRect = tester.getRect(textFinder);
    expect(textRect.height, greaterThan(lineHeight * 1.5));
    final firstLineCenter = textRect.top + lineHeight / 2;
    final iconCenter = tester.getCenter(find.byIcon(LucideIcons.folderX));
    expect((iconCenter.dy - firstLineCenter).abs(), lessThanOrEqualTo(1.5));
  });

  testWidgets(
    'icon row: with a heading the icon is centred on heading and text together',
    (tester) async {
      const heading = 'USB drive';
      const text =
          'No Mixar export record was found, so its database was rebuilt '
          'from this export';
      await pumpPart(
        tester,
        const SizedBox(
          width: 360,
          child: MixarIconRow(
            icon: LucideIcons.triangleAlert,
            heading: heading,
            text: text,
            tone: MixarIconRowTone.warning,
          ),
        ),
      );

      final headingRect = tester.getRect(find.text(heading));
      final textRect = tester.getRect(find.text(text));
      final blockCenter = (headingRect.top + textRect.bottom) / 2;
      final iconCenter = tester.getCenter(
        find.byIcon(LucideIcons.triangleAlert),
      );
      expect((iconCenter.dy - blockCenter).abs(), lessThanOrEqualTo(1.5));
    },
  );

  testWidgets(
    'icon row: a 200 character file name wraps without overflow at 300 wide',
    (tester) async {
      final name = '${'VeryLongFileNameWithoutAnySpaces' * 7}.wav';
      expect(name.length, greaterThanOrEqualTo(200));
      await pumpPart(
        tester,
        SizedBox(
          width: 300,
          child: MixarIconRow(icon: LucideIcons.fileWarning, text: name),
        ),
      );

      expect(tester.takeException(), isNull);
      final rowRect = tester.getRect(find.byType(MixarIconRow));
      final textRect = tester.getRect(find.text(name));
      expect(rowRect.width, 300);
      expect(textRect.right, lessThanOrEqualTo(rowRect.right + 0.01));
      expect(textRect.height, greaterThan(30));
    },
  );

  testWidgets('checkbox description is muted and toggles when pressed', (
    tester,
  ) async {
    final emitted = <bool>[];
    const description = 'Replaces existing BPM/key and beat grid';
    await pumpPart(
      tester,
      SettingsCheckbox(
        label: 'Force re-analysis',
        description: description,
        value: false,
        onChanged: emitted.add,
      ),
    );

    final descriptionWidget = tester.widget<Text>(find.text(description));
    expect(
      descriptionWidget.style?.color,
      MixarThemeData.dark().colors.mutedForeground,
    );

    await tester.tap(find.text(description));
    await tester.pump();
    expect(emitted, [true]);
  });
}

class _ChoiceListHarness extends StatefulWidget {
  const new({required this.initial, required this.onChanged});

  final String initial;
  final ValueChanged<String> onChanged;

  @override
  State<_ChoiceListHarness> createState() => _ChoiceListHarnessState();
}

class _ChoiceListHarnessState extends State<_ChoiceListHarness> {
  late String _value = widget.initial;

  @override
  Widget build(BuildContext context) {
    return MixarChoiceList<String>(
      value: _value,
      choices: const [
        MixarChoice(
          value: 'csv',
          label: 'CSV',
          description: 'Track, artist, time and deck in a spreadsheet.',
        ),
        MixarChoice(
          value: 'm3u8',
          label: 'M3U8',
          description: 'A playlist file for players and DJ apps.',
        ),
        MixarChoice(
          value: 'text',
          label: 'Plain text',
          description: 'A readable list for sharing or printing.',
        ),
      ],
      onChanged: (next) {
        setState(() => _value = next);
        widget.onChanged(next);
      },
    );
  }
}
