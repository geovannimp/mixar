import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/widgets/shell/m_tab_bar.dart';
import 'package:gui_flutter/widgets/shell/m_tab_header.dart';
import 'package:gui_flutter/widgets/shell/m_tabs.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/border_helpers.dart';
import 'support/mixar_material_app.dart';

class _BuildProbe extends StatelessWidget {
  const new({required this.label, required this.onBuild});

  final String label;
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return Text(label);
  }
}

void main() {
  Future<void> pumpTabs(
    WidgetTester tester, {
    required List<MTabEntry> children,
    Axis direction = Axis.horizontal,
    int? index,
    ValueChanged<int>? onChange,
    BorderSide? barBottomBorder,
    bool lazy = false,
  }) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: Scaffold(
          body: SizedBox(
            width: 240,
            height: 200,
            child: MTabs(
              direction: direction,
              expands: true,
              index: index,
              onChange: onChange,
              barBottomBorder: barBottomBorder,
              lazy: lazy,
              children: children,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lazy tabs build a pane on first visit and keep it mounted', (
    tester,
  ) async {
    var bBuilds = 0;
    await pumpTabs(
      tester,
      lazy: true,
      children: [
        const MTabEntry(label: Text('A'), child: Text('pane-a')),
        MTabEntry(
          label: const Text('B'),
          child: _BuildProbe(label: 'pane-b', onBuild: () => bBuilds++),
        ),
      ],
    );

    expect(find.text('pane-a'), findsOneWidget);
    expect(bBuilds, 0, reason: 'a hidden lazy pane must not build');

    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    expect(bBuilds, 1);
    expect(find.text('pane-b'), findsOneWidget);

    await tester.tap(find.text('A'));
    await tester.pumpAndSettle();
    expect(find.text('pane-b'), findsNothing);
    expect(bBuilds, 1, reason: 'a visited pane stays mounted offstage');
  });

  testWidgets('uncontrolled tabs switch IndexedStack content', (tester) async {
    await pumpTabs(
      tester,
      children: const [
        MTabEntry(label: Text('A'), child: Text('pane-a')),
        MTabEntry(label: Text('B'), child: Text('pane-b')),
      ],
    );

    expect(find.text('pane-a'), findsOneWidget);
    expect(find.text('pane-b'), findsNothing);

    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();

    expect(find.text('pane-b'), findsOneWidget);
    expect(find.text('pane-a'), findsNothing);
  });

  testWidgets('controlled index follows parent + onChange', (tester) async {
    var index = 0;
    late void Function(void Function()) setParent;

    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              setParent = setState;
              return SizedBox(
                width: 240,
                height: 200,
                child: MTabs(
                  expands: true,
                  index: index,
                  onChange: (i) => setParent(() => index = i),
                  children: const [
                    MTabEntry(label: Text('A'), child: Text('pane-a')),
                    MTabEntry(label: Text('B'), child: Text('pane-b')),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('pane-a'), findsOneWidget);

    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    expect(index, 1);
    expect(find.text('pane-b'), findsOneWidget);

    setParent(() => index = 0);
    await tester.pumpAndSettle();
    expect(find.text('pane-a'), findsOneWidget);
  });

  testWidgets('vertical tab labels stack top-to-bottom', (tester) async {
    await pumpTabs(
      tester,
      direction: Axis.vertical,
      children: const [
        MTabEntry(label: Text('Top'), child: Text('pane-top')),
        MTabEntry(label: Text('Bottom'), child: Text('pane-bottom')),
      ],
    );

    expect(
      tester.getCenter(find.text('Top')).dy <
          tester.getCenter(find.text('Bottom')).dy,
      isTrue,
    );
  });

  testWidgets('expands slides selected chip between tabs', (tester) async {
    await pumpTabs(
      tester,
      children: const [
        MTabEntry(label: Text('A'), child: Text('pane-a')),
        MTabEntry(label: Text('B'), child: Text('pane-b')),
      ],
    );

    final indicator = find.byKey(const ValueKey('m-tabs-indicator'));
    expect(indicator, findsOneWidget);
    final startX = tester.getCenter(indicator).dx;

    await tester.tap(find.text('B'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final midX = tester.getCenter(indicator).dx;
    expect(midX, greaterThan(startX));

    await tester.pumpAndSettle();
    expect(tester.getCenter(indicator).dx, greaterThan(midX));
  });

  /// The tab bar's border.
  Border barBorder(WidgetTester tester) =>
      borderOf(tester, find.byKey(kMTabBarKey));

  testWidgets('tab bar bottom border follows barBottomBorder', (tester) async {
    final theme = MixarThemeData.dark();
    const custom = BorderSide(color: Color(0xFF00FF00), width: 2);
    await pumpTabs(
      tester,
      barBottomBorder: custom,
      children: const [MTabEntry(label: Text('A'), child: Text('pane-a'))],
    );

    final bottom = barBorder(tester).bottom;
    expect(bottom.color, custom.color);
    // The width is forced to the theme hairline (the alignment contract), even
    // though the caller asked for 2.
    expect(bottom.width, theme.style.borderWidth);
  });

  testWidgets('tab bar has no bottom border when none is given', (
    tester,
  ) async {
    await pumpTabs(
      tester,
      children: const [MTabEntry(label: Text('A'), child: Text('pane-a'))],
    );

    // Bare edge — a fill-matched stroke would cover the selected chip and
    // read as a gap between the selection wash and the bar.
    expect(barBorder(tester).bottom, BorderSide.none);

    // The bar's floor height is the constant consumers align to.
    expect(tester.getSize(find.byKey(kMTabBarKey)).height, kMTabBarMinHeight);
  });

  testWidgets('expanded selected chip defaults to a rounded square', (
    tester,
  ) async {
    await pumpTabs(
      tester,
      children: const [
        MTabEntry(label: Text('A'), child: Text('pane-a')),
        MTabEntry(label: Text('B'), child: Text('pane-b')),
      ],
    );

    final theme = MixarThemeData.dark();
    final indicator = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('m-tabs-indicator')),
    );
    final decoration = indicator.decoration as BoxDecoration;
    expect(decoration.shape, BoxShape.rectangle);
    expect(decoration.borderRadius, theme.style.borderRadius.md);
    expect(decoration.color, theme.colors.selection);
  });

  testWidgets('vertical tab bar paints a hairline on the trailing edge', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpTabs(
      tester,
      direction: Axis.vertical,
      children: const [
        MTabEntry(label: Text('A'), child: Text('pane-a')),
        MTabEntry(label: Text('B'), child: Text('pane-b')),
      ],
    );

    expect(barBorder(tester).right.color, theme.colors.border);
    expect(barBorder(tester).right.width, theme.style.borderWidth);
  });
}
