import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/bus_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/src/rust/api/bus.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/controller_offer_bridge.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_transport.dart';
import 'support/mixar_material_app.dart';

const _mappingId = 'pioneer.ddj-400';
const _portName = 'DDJ-400';
const _productName = 'Pioneer DDJ-400';

const _mapping = ControllerMappingInfo(
  id: _mappingId,
  deviceId: _mappingId,
  vendorName: 'Pioneer DJ',
  productName: _productName,
  updateAvailable: false,
  midiNameContains: ['DDJ-400'],
  audio: ControllerAudioHints(
    outputNameContains: ['DDJ-400'],
    masterChannels: ControllerChannelPair(left: 1, right: 2),
    headphoneChannels: ControllerChannelPair(left: 3, right: 4),
  ),
  attached: true,
);

final _device = OutputDevice(
  id: 'ddj-audio',
  name: _productName,
  isDefault: false,
  maxChannels: 4,
  defaultSampleRates: Uint32List.fromList([48000]),
  mixSampleRate: 48000,
  sampleRateRanges: const [SampleRateRange(min: 48000, max: 48000)],
);

class _FakeBusTransport implements BusTransport {
  final _events = StreamController<Event>.broadcast();
  var _disposed = false;

  void emit(Event event) => _events.add(event);

  @override
  Future<void> publishEvt({required Event event}) async => _events.add(event);

  @override
  Stream<Event> subscribeEvents() => _events.stream;

  @override
  void dispose() {
    _disposed = true;
    unawaited(_events.close());
  }

  @override
  bool get isDisposed => _disposed;
}

class _FakeControllerTransport implements ControllerTransport {
  var _disposed = false;

  @override
  void dispose() => _disposed = true;

  @override
  bool get isDisposed => _disposed;

  @override
  Future<void> disableMapping({required String mappingId}) async {}

  @override
  Future<void> enableMapping({
    required String mappingId,
    String? portName,
  }) async {}

  @override
  Future<List<ControllerDeviceInfo>> listDevices() async => const [
    ControllerDeviceInfo(
      portName: _portName,
      direction: ControllerDeviceDirection.input,
      matchedMappingId: _mappingId,
    ),
  ];

  @override
  Future<List<ControllerMappingInfo>> listMappings() async => const [_mapping];

  @override
  Future<List<Event>> pendingOffers() async => const [];

  @override
  Future<void> updateAllMappings() async {}

  @override
  Future<void> updateMapping({required String mappingId}) async {}
}

typedef _OfferHarness = ({
  _FakeBusTransport bus,
  FakeSettingsTransport settings,
});

Future<_OfferHarness> _pumpAudioOffer(
  WidgetTester tester, {
  required Size size,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final bus = _FakeBusTransport();
  addTearDown(bus.dispose);
  final settings = FakeSettingsTransport(defaultAppSettings());
  final controller = _FakeControllerTransport();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        busTransportProvider.overrideWith((ref) async => bus),
        controllerTransportProvider.overrideWith((ref) async => controller),
        settingsTransportProvider.overrideWith((ref) async => settings),
        audioDevicesProvider.overrideWith((ref) async => [_device]),
      ],
      child: mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: const Scaffold(body: ControllerOfferBridge()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  bus.emit(
    const Event.mappingAttached(
      MappingAttached(mappingId: _mappingId, portName: _portName),
    ),
  );
  await tester.pump();
  await tester.pumpAndSettle();
  return (bus: bus, settings: settings);
}

void main() {
  testWidgets(
    'audio offer: Remember is above the buttons and nothing overflows at 390',
    (tester) async {
      await _pumpAudioOffer(tester, size: const Size(390, 844));

      expect(
        find.text('Switch audio outputs to $_productName?'),
        findsOneWidget,
      );
      expect(find.text('Remember'), findsOneWidget);
      expect(find.text('Keep current'), findsOneWidget);
      expect(find.text('Switch outputs'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final rememberBottom = tester.getBottomLeft(find.text('Remember')).dy;
      expect(
        tester.getTopLeft(find.text('Keep current')).dy,
        greaterThanOrEqualTo(rememberBottom),
        reason: 'Remember sits on its own line above the buttons',
      );
      expect(
        tester.getTopLeft(find.text('Switch outputs')).dy,
        greaterThanOrEqualTo(rememberBottom),
        reason: 'Remember sits on its own line above the buttons',
      );

      final card = find.ancestor(
        of: find.text('Switch audio outputs to $_productName?'),
        matching: find.byType(IntrinsicWidth),
      );
      final cardRect = tester.getRect(card);
      expect(cardRect.left, closeTo(16, 0.5));
      expect(cardRect.right, closeTo(374, 0.5));
      expect(
        tester.getRect(find.text('Switch outputs')).right,
        lessThanOrEqualTo(cardRect.right),
      );

      final keepButton = find.widgetWithText(AppButton, 'Keep current');
      final switchButton = find.widgetWithText(AppButton, 'Switch outputs');
      expect(tester.getSize(keepButton).height, 48);
      expect(tester.getSize(switchButton).height, 48);
      expect(
        tester.getSize(keepButton).width,
        moreOrLessEquals(tester.getSize(switchButton).width, epsilon: 0.5),
        reason: 'the two phone actions share the full width',
      );
      expect(
        tester.getRect(switchButton).right,
        lessThanOrEqualTo(cardRect.right),
      );
    },
  );

  testWidgets('audio offer: the restart warning is an icon and plain text, '
      'without a filled bar', (tester) async {
    final theme = MixarThemeData.dark();
    await _pumpAudioOffer(tester, size: const Size(800, 600));

    const warning = 'Warning: Mixar will restart the audio engine.';
    final warningFinder = find.text(warning);
    expect(warningFinder, findsOneWidget);
    final warningText = tester.widget<Text>(warningFinder);
    expect(
      warningText.data,
      warning,
      reason: 'the warning is plain text, not a rich label',
    );
    expect(warningText.style?.color, theme.colors.foreground);
    expect(warningText.style?.fontWeight, isNot(FontWeight.w700));

    final iconFinder = find.byIcon(LucideIcons.triangleAlert);
    expect(iconFinder, findsOneWidget);
    expect(tester.widget<Icon>(iconFinder).color, theme.colors.mutedForeground);

    final ancestors = tester.widgetList<DecoratedBox>(
      find.ancestor(of: warningFinder, matching: find.byType(DecoratedBox)),
    );
    for (final box in ancestors) {
      final decoration = box.decoration;
      if (decoration is BoxDecoration) {
        expect(decoration.color, isNot(theme.colors.cueTint));
        expect(decoration.color, isNot(theme.colors.cueOn));
        expect(
          decoration.color,
          isNot(theme.colors.cueOn.withValues(alpha: 0.12)),
        );
      }
    }
    expect(tester.takeException(), isNull);
  });
}
