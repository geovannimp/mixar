import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The non-modal panel anchored under the top bar, at most one at a time.
enum HeaderPanel { none, levels, beatFx }

class HeaderPanelController extends Notifier<HeaderPanel> {
  @override
  HeaderPanel build() => HeaderPanel.none;

  void open(HeaderPanel panel) {
    if (state != panel) {
      state = panel;
    }
  }

  void close() {
    if (state != HeaderPanel.none) {
      state = HeaderPanel.none;
    }
  }

  void toggle(HeaderPanel panel) =>
      state = state == panel ? HeaderPanel.none : panel;
}

final headerPanelProvider =
    NotifierProvider<HeaderPanelController, HeaderPanel>(
      HeaderPanelController.new,
    );
