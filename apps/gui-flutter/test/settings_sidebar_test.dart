import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar_toggle_button.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpSidebar(
    WidgetTester tester, {
    required SettingsSection active,
    required ValueChanged<SettingsSection> onSelect,
    String query = '',
    bool collapsed = false,
    VoidCallback? onToggle,
    Locale locale = const Locale('en'),
  }) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          locale: locale,
          home: Scaffold(
            body: SettingsSidebar(
              active: active,
              query: query,
              onSelect: onSelect,
              collapsed: collapsed,
              onToggle: onToggle ?? () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    double width = 1280,
    double height = 900,
    bool reduceMotion = false,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, height));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: reduceMotion
              ? const MediaQuery(
                  data: MediaQueryData(disableAnimations: true),
                  child: Scaffold(body: SettingsPage()),
                )
              : const Scaffold(body: SettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists every section in its group and reports onSelect', (
    tester,
  ) async {
    SettingsSection? selected;
    await pumpSidebar(
      tester,
      active: SettingsSection.audio,
      onSelect: (section) => selected = section,
    );

    final l10n = lookupAppLocalizations(const Locale('en'));
    for (final group in SettingsSectionGroup.values) {
      expect(find.text(group.label(l10n)), findsOneWidget);
    }
    for (final section in kSettingsSections) {
      expect(find.text(section.label(l10n)), findsOneWidget);
    }

    // Group and section order matches the design.
    final sidebar = tester.widget<SettingsSidebar>(
      find.byType(SettingsSidebar),
    );
    expect(sidebar.query, '');
    expect(
      tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .toList(),
      [
        l10n.settingsMenuGroupGeneral,
        l10n.settingsSectionUi,
        l10n.settingsSectionLayout,
        l10n.settingsSectionPrivacy,
        l10n.settingsMenuGroupPlaying,
        l10n.settingsSectionDeck,
        l10n.settingsSectionMixer,
        l10n.settingsSectionWaveform,
        l10n.settingsMenuGroupSoundDevices,
        l10n.settingsSectionAudio,
        l10n.settingsSectionControllers,
        l10n.settingsMenuGroupMusic,
        l10n.settingsSectionLibrary,
        l10n.settingsSectionAnalysis,
        l10n.settingsSectionSession,
        l10n.settingsSectionStorage,
        l10n.settingsSectionIntegrations,
      ],
    );

    await tester.tap(find.text(SettingsSection.mixer.label(l10n)));
    await tester.pump();
    expect(selected, SettingsSection.mixer);
  });

  testWidgets('filters sections and hides groups without matches', (
    tester,
  ) async {
    await pumpSidebar(
      tester,
      active: SettingsSection.ui,
      query: 'theme',
      onSelect: (_) {},
    );
    final l10n = lookupAppLocalizations(const Locale('en'));

    expect(find.text(SettingsSection.ui.label(l10n)), findsOneWidget);
    expect(find.text(SettingsSection.audio.label(l10n)), findsNothing);
    expect(find.text(SettingsSection.privacy.label(l10n)), findsNothing);
    expect(find.text(l10n.settingsMenuGroupGeneral), findsOneWidget);
    expect(find.text(l10n.settingsMenuGroupPlaying), findsNothing);
    expect(find.text(l10n.settingsMenuGroupSoundDevices), findsNothing);
    expect(find.text(l10n.settingsMenuGroupMusic), findsNothing);
  });

  testWidgets('matches descriptions and folds accents', (tester) async {
    await pumpSidebar(
      tester,
      active: SettingsSection.ui,
      query: 'midi',
      onSelect: (_) {},
    );
    final en = lookupAppLocalizations(const Locale('en'));
    expect(find.text(SettingsSection.controllers.label(en)), findsOneWidget);
    expect(find.text(SettingsSection.audio.label(en)), findsNothing);
    expect(find.text(en.settingsMenuGroupSoundDevices), findsOneWidget);
    expect(find.text(en.settingsMenuGroupGeneral), findsNothing);

    final pt = lookupAppLocalizations(const Locale('pt', 'BR'));
    await pumpSidebar(
      tester,
      active: SettingsSection.ui,
      query: 'sessao',
      onSelect: (_) {},
      locale: const Locale('pt', 'BR'),
    );
    expect(find.text(SettingsSection.session.label(pt)), findsOneWidget);
    expect(find.text(SettingsSection.audio.label(pt)), findsNothing);
    expect(find.text(pt.settingsMenuGroupMusic), findsOneWidget);
  });

  testWidgets('shows a no-results message', (tester) async {
    await pumpSidebar(
      tester,
      active: SettingsSection.ui,
      query: 'zzz',
      onSelect: (_) {},
    );
    final l10n = lookupAppLocalizations(const Locale('en'));

    expect(find.text(l10n.settingsSearchNoResults), findsOneWidget);
    for (final group in SettingsSectionGroup.values) {
      expect(find.text(group.label(l10n)), findsNothing);
    }
    for (final section in kSettingsSections) {
      expect(find.text(section.label(l10n)), findsNothing);
    }
  });

  testWidgets('selected row uses accent tint and accent text/icon', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpSidebar(tester, active: SettingsSection.ui, onSelect: (_) {});

    final rows = find.byType(MTappable);
    final icons = <Icon>[
      for (var i = 0; i < kSettingsSections.length; i++)
        tester.widget<Icon>(
          find.descendant(of: rows.at(i), matching: find.byType(Icon)),
        ),
    ];
    expect(icons, hasLength(kSettingsSections.length));
    expect(
      icons.where((icon) => icon.color == theme.colors.primary),
      hasLength(1),
    );
    expect(
      icons.where((icon) => icon.color == theme.colors.mutedForeground),
      hasLength(kSettingsSections.length - 1),
    );
    final selectedText = tester.widget<Text>(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text('UI'),
      ),
    );
    expect(selectedText.style?.color, theme.colors.primary);

    final selectedRow = tester.widget<MTappable>(
      find.byWidgetPredicate(
        (widget) => widget is MTappable && widget.selected,
      ),
    );
    expect(selectedRow.semanticsLabel, 'UI');
  });

  testWidgets('rows are pills inset 8 with 36 desktop height and icons 16', (
    tester,
  ) async {
    await pumpSidebar(tester, active: SettingsSection.ui, onSelect: (_) {});

    final sidebar = tester.getRect(find.byType(SettingsSidebar));
    expect(sidebar.width, kSettingsSidebarWidth);
    final rows = find.byType(MTappable);
    expect(rows, findsNWidgets(kSettingsSections.length));
    for (var i = 0; i < kSettingsSections.length; i++) {
      final row = tester.getRect(rows.at(i));
      expect(row.left, sidebar.left + 8);
      expect(row.width, kSettingsSidebarWidth - 16);
      expect(row.height, 36);
    }

    // Side inset 8 + row padding 12 + icon 16 + gap 12.
    expect(tester.getTopLeft(find.text('UI')).dx - sidebar.left, 48);
    final icon = tester.widget<Icon>(
      find.descendant(of: rows.first, matching: find.byType(Icon)),
    );
    expect(icon.size, 16);
  });

  testWidgets('collapsed rail shows icon buttons, tooltips and semantics', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpSidebar(
      tester,
      active: SettingsSection.ui,
      collapsed: true,
      onSelect: (_) {},
    );
    final l10n = lookupAppLocalizations(const Locale('en'));

    final sidebar = tester.getRect(find.byType(SettingsSidebar));
    expect(sidebar.width, kSettingsSidebarCollapsedWidth);
    expect(find.byType(MTappable), findsNWidgets(kSettingsSections.length + 1));
    for (final section in kSettingsSections) {
      expect(find.text(section.label(l10n)), findsNothing);
      expect(find.bySemanticsLabel(section.label(l10n)), findsOneWidget);
    }
    expect(find.bySemanticsLabel(l10n.settingsExpandMenu), findsOneWidget);
    expect(find.byIcon(LucideIcons.panelLeftOpen), findsOneWidget);

    final tooltips = tester
        .widgetList<AppTooltip>(find.byType(AppTooltip))
        .map((tooltip) => tooltip.tip)
        .toSet();
    expect(
      tooltips,
      containsAll(<String>[
        l10n.settingsExpandMenu,
        for (final section in kSettingsSections) section.label(l10n),
      ]),
    );

    final icons = <Icon>[
      for (var i = 0; i < kSettingsSections.length; i++)
        tester.widget<Icon>(
          find.descendant(
            of: find.byType(MTappable).at(i),
            matching: find.byType(Icon),
          ),
        ),
    ];
    expect(
      icons.where((icon) => icon.color == theme.colors.primary),
      hasLength(1),
    );

    final rows = find.byType(MTappable);
    for (var i = 1; i < kSettingsSections.length + 1; i++) {
      final row = tester.getRect(rows.at(i));
      expect(row.width, 36);
      expect(row.height, 36);
    }
  });

  testWidgets('collapse and expand buttons toggle the menu width', (
    tester,
  ) async {
    await pumpPage(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    expect(tester.getSize(find.byType(SettingsSidebar)).width, 232);
    final sidebarLabel = find.descendant(
      of: find.byType(SettingsSidebar),
      matching: find.text(l10n.settingsSectionUi),
    );
    expect(sidebarLabel, findsOneWidget);
    final collapse = find.byType(SettingsSidebarToggleButton);
    expect(collapse, findsOneWidget);
    expect(
      tester.widget<SettingsSidebarToggleButton>(collapse).tooltip,
      l10n.settingsCollapseMenu,
    );
    expect(find.bySemanticsLabel(l10n.settingsCollapseMenu), findsOneWidget);
    expect(find.bySemanticsLabel(l10n.settingsExpandMenu), findsNothing);
    expect(
      tester.getSize(collapse),
      const Size(
        kSettingsSidebarTogglePressSize,
        kSettingsSidebarTogglePressSize,
      ),
    );

    await tester.tap(collapse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midWidth = tester.getSize(find.byType(SettingsSidebar)).width;
    expect(midWidth, inExclusiveRange(56, 232));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SettingsSidebar)).width, 56);
    expect(sidebarLabel, findsNothing);
    expect(find.bySemanticsLabel(l10n.settingsCollapseMenu), findsNothing);
    final expand = find.byType(SettingsSidebarToggleButton);
    expect(expand, findsOneWidget);
    expect(
      tester.widget<SettingsSidebarToggleButton>(expand).tooltip,
      l10n.settingsExpandMenu,
    );
    expect(
      tester.widget<SettingsSidebarToggleButton>(expand).focusNode?.hasFocus,
      isTrue,
    );
    // The tooltip is excluded from semantics so the button keeps its single
    // screen-reader label while keyboard focus still shows the visual tooltip.
    expect(find.bySemanticsLabel(l10n.settingsExpandMenu), findsOneWidget);

    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SettingsSidebar)).width, 232);
    expect(sidebarLabel, findsOneWidget);
    expect(find.bySemanticsLabel(l10n.settingsExpandMenu), findsNothing);
    final collapseAgain = find.byType(SettingsSidebarToggleButton);
    expect(collapseAgain, findsOneWidget);
    expect(
      tester.widget<SettingsSidebarToggleButton>(collapseAgain).tooltip,
      l10n.settingsCollapseMenu,
    );
    expect(
      tester
          .widget<SettingsSidebarToggleButton>(collapseAgain)
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(find.bySemanticsLabel(l10n.settingsCollapseMenu), findsOneWidget);
  });

  testWidgets('menu starts collapsed only under 900 wide or 480 high', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('en'));

    Future<void> expectState({
      required double width,
      required double height,
      required bool collapsed,
    }) async {
      await tester.binding.setSurfaceSize(Size(width, height));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith(
              (ref) async => defaultAppSettings(),
            ),
          ],
          child: mixarTestMaterialApp(
            theme: MixarThemeData.dark(),
            home: const Scaffold(body: SettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(SettingsSidebar)).width,
        collapsed ? 56 : 232,
        reason: '$width × $height',
      );
      expect(
        find.bySemanticsLabel(
          collapsed ? l10n.settingsExpandMenu : l10n.settingsCollapseMenu,
        ),
        findsOneWidget,
        reason: '$width × $height',
      );
      expect(
        find.bySemanticsLabel(
          collapsed ? l10n.settingsCollapseMenu : l10n.settingsExpandMenu,
        ),
        findsNothing,
        reason: '$width × $height',
      );
    }

    await expectState(width: 899, height: 900, collapsed: true);
    await expectState(width: 900, height: 900, collapsed: false);
    await expectState(width: 1280, height: 479, collapsed: true);
    await expectState(width: 1280, height: 480, collapsed: false);
  });

  testWidgets('chosen collapse state survives Settings leaving and returning', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final showPage = ValueNotifier(true);
    addTearDown(showPage.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: ValueListenableBuilder<bool>(
            valueListenable: showPage,
            builder: (context, show, _) => Scaffold(
              body: show ? const SettingsPage() : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.tap(find.byType(SettingsSidebarToggleButton));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SettingsSidebar)).width, 56);

    showPage.value = false;
    await tester.pumpAndSettle();
    showPage.value = true;
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SettingsSidebar)).width, 56);
    expect(find.bySemanticsLabel(l10n.settingsExpandMenu), findsOneWidget);
  });

  testWidgets('rows are keyboard activatable with a visible focus ring', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    SettingsSection? selected;
    await pumpSidebar(
      tester,
      active: SettingsSection.ui,
      onSelect: (section) => selected = section,
    );

    final rows = find.byType(MTappable);
    BoxDecoration rowDecoration(int index) {
      final boxes = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: rows.at(index),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>();
      return boxes.firstWhere(
        (decoration) => decoration.border != null,
        orElse: () => const BoxDecoration(),
      );
    }

    expect(rowDecoration(0).border, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focusedBorder = rowDecoration(0).border;
    expect(focusedBorder, isA<Border>());
    if (focusedBorder is! Border) {
      fail('focused row should draw a border');
    }
    expect(focusedBorder.top.color, theme.colors.primary);
    expect(focusedBorder.top.width, 2);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(selected, SettingsSection.ui);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(selected, SettingsSection.ui);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(selected, SettingsSection.layout);
  });

  testWidgets(
    'collapsed rail and toggles are keyboard accessible with focus tooltips',
    (tester) async {
      final theme = MixarThemeData.dark();
      SettingsSection? selected;
      var toggles = 0;
      await pumpSidebar(
        tester,
        active: SettingsSection.ui,
        collapsed: true,
        onSelect: (section) => selected = section,
        onToggle: () => toggles++,
      );
      final l10n = lookupAppLocalizations(const Locale('en'));

      final tooltips = tester.widgetList<AppTooltip>(find.byType(AppTooltip));
      expect(tooltips, isNotEmpty);
      expect(
        tooltips.every(
          (tooltip) => tooltip.triggers.contains(HintTrigger.focus),
        ),
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final toggleBoxes = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(SettingsSidebarToggleButton),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .where((decoration) => decoration.border != null)
          .toList();
      expect(toggleBoxes, hasLength(1));
      final toggleBorder = toggleBoxes.single.border;
      expect(toggleBorder, isA<Border>());
      if (toggleBorder is! Border) {
        fail('focused toggle should draw a border');
      }
      expect(toggleBorder.top.color, theme.colors.primary);
      expect(toggleBorder.top.width, 2);
      expect(find.text(l10n.settingsExpandMenu), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(toggles, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final selectedRow = find.byType(MTappable).at(1);
      final rowBoxes = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: selectedRow,
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .where((decoration) => decoration.border != null)
          .toList();
      expect(rowBoxes, hasLength(1));
      final rowBorder = rowBoxes.single.border;
      expect(rowBorder, isA<Border>());
      if (rowBorder is! Border) {
        fail('focused collapsed row should draw a border');
      }
      expect(rowBorder.top.color, theme.colors.primary);
      expect(rowBorder.top.width, 2);
      expect(find.text(SettingsSection.ui.label(l10n)), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(selected, SettingsSection.ui);
    },
  );

  testWidgets('reduced motion switches menu width immediately', (tester) async {
    await pumpPage(tester, reduceMotion: true);
    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.tap(find.bySemanticsLabel(l10n.settingsCollapseMenu));
    await tester.pump();
    expect(tester.getSize(find.byType(SettingsSidebar)).width, 56);
  });
}
