import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/shell_tab.dart';
import 'package:gui_flutter/core/utils/app_assets.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart' show FxSlotState;
import 'package:gui_flutter/src/rust/api/settings.dart' show AppSettings;
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/header_drag_area.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'bus_events.dart';
import 'fake_engine_transport.dart';
import 'fx_events.dart';
import 'mixar_material_app.dart';

class HeaderHarness {
  const new({
    required this.container,
    required this.engine,
    required this.updateSettings,
  });

  final ProviderContainer container;
  final FakeEngineTransport engine;
  final void Function(AppSettings settings) updateSettings;
}

Future<HeaderHarness> pumpAppHeader(
  WidgetTester tester, {
  double width = 932,
  double height = 600,
  bool desktop = false,
  bool macOSPreview = false,
  double textScale = 1.0,
  ShellTab tab = ShellTab.mixer,
  bool libraryDrawerEnabled = false,
  bool showFxBar = true,
  bool previewEnabled = false,
  int numDecks = 2,
  bool running = true,
  List<FxSlotState>? fxSlots,
  HeaderWindowDragHooks? dragHooks,
  Future<void> Function(ShellTab)? onTabChanged,
  Locale locale = const Locale('en'),
}) async {
  debugOverrideDesktopWindow = desktop;
  debugOverrideMacOSChromePreview = macOSPreview;
  addTearDown(() {
    debugOverrideDesktopWindow = null;
    debugOverrideMacOSChromePreview = null;
  });
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final engine = FakeEngineTransport();
  var settings = copyAppSettings(
    defaultAppSettings(),
    libraryDrawerEnabled: libraryDrawerEnabled,
    showFxBar: showFxBar,
    previewEnabled: previewEnabled,
    numDecks: numDecks,
  );
  final container = ProviderContainer(
    overrides: [
      engineTransportProvider.overrideWith((ref) async => engine),
      appSettingsProvider.overrideWith((ref) async => settings),
    ],
  );
  addTearDown(container.dispose);
  container
      .read(engineUiProvider.notifier)
      .apply(engineSnapshotEvent(running: running));
  applyDeckFx(container, fxSlots ?? const []);

  final theme = MixarThemeData.dark();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: mixarTestMaterialApp(
        theme: theme,
        locale: locale,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, height),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: Column(
              children: [
                AppHeader(
                  appTitle: 'Mixar',
                  tab: tab,
                  onTabChanged: onTabChanged ?? (_) async {},
                  windowDragHooks: dragHooks,
                ),
                const Expanded(child: SizedBox.expand()),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final logoContext = tester.element(find.byType(AppHeader));
  await tester.runAsync(() async {
    await precacheImage(const AssetImage(kMixarLogoDarkAsset), logoContext);
    await precacheImage(const AssetImage(kMixarLogoLightAsset), logoContext);
  });
  await tester.pumpAndSettle();
  return HeaderHarness(
    container: container,
    engine: engine,
    updateSettings: (next) {
      settings = next;
      container.invalidate(appSettingsProvider);
    },
  );
}

Finder headerTappable(String label) => find.byWidgetPredicate(
  (widget) => widget is MTappable && widget.semanticsLabel == label,
);

Finder pagesMenuButton() => find.descendant(
  of: find.byType(AppHeader),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is AppButton &&
        (widget.semanticsLabel?.startsWith('Pages') ?? false),
  ),
);
