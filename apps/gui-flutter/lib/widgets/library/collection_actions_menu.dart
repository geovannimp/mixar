import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/collection_actions.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/shell/app_notice.dart';
import 'package:gui_flutter/providers/shell/mixar_overlay_controller.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/analyze_collection_dialog.dart';
import 'package:gui_flutter/widgets/library/export_cdj_usb_dialog.dart';
import 'package:gui_flutter/widgets/library/library_icon_button.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_anchor.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_body.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_group.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Three-dot menu for a collection (browse in Drive for folders, queue
/// collection-wide analysis, export to a CDJ USB drive, delete). Lives in the
/// track-list topbar — mirroring the history session actions menu — acting on
/// the active collection.
class CollectionActionsMenu extends ConsumerWidget {
  const new({required this.collection, super.key});

  final LibraryCollectionSummary collection;

  Future<void> _analyze(
    BuildContext context,
    WidgetRef ref,
    MixarOverlayController controller,
  ) async {
    controller.hide();
    if (!context.mounted) {
      return;
    }
    final options = await showAnalyzeCollectionDialog(
      context,
      collectionName: collection.name,
      trackCount: collection.trackCount,
    );
    if (options == null || !context.mounted) {
      return;
    }
    // Select the collection first so the analysis pills land on visible rows.
    ref.read(selectedCollectionIdProvider.notifier).set(collection.id);
    ref
        .read(librarySourceTabProvider.notifier)
        .set(LibrarySourceTab.collections);
    await analyzeCollectionAction(
      ref,
      collection.id,
      force: options.force,
      generateStems: options.generateStems,
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    MixarOverlayController controller,
  ) async {
    controller.hide();
    if (!context.mounted) {
      return;
    }
    final next = await showMixarDialog<String?>(
      context: context,
      builder: (context) =>
          _RenameCollectionDialogBody(initialName: collection.name),
    );
    if (next == null || next.isEmpty || !context.mounted) {
      return;
    }
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      await transport.renameCollection(collectionId: collection.id, name: next);
      ref.invalidate(collectionsProvider);
    } catch (e) {
      ref.read(appNoticeProvider.notifier).setError('$e');
    }
  }

  Future<void> _exportCdjUsb(
    BuildContext context,
    MixarOverlayController controller,
  ) async {
    controller.hide();
    if (!context.mounted) {
      return;
    }
    await showExportCdjUsbDialog(context, collection: collection);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    MixarOverlayController controller,
  ) async {
    controller.hide();
    if (!context.mounted) {
      return;
    }
    await deleteCollectionAction(context, ref, collection);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final browsePath = collection.kind == 'folder' ? collection.path : null;
    return MixarMenuAnchor(
      dialogTitle: 'Collection actions',
      menuBuilder: (menuContext, controller) => MixarMenuBody(
        groups: [
          MixarMenuGroup(
            children: [
              MixarMenuItem(
                title: const Text('Rename'),
                onPress: () {
                  unawaited(_rename(context, ref, controller));
                },
              ),
              if (browsePath != null)
                MixarMenuItem(
                  title: const Text('Browse in Drive'),
                  onPress: () {
                    controller.hide();
                    ref.read(driveCurrentPathProvider.notifier).set(browsePath);
                    ref
                        .read(librarySourceTabProvider.notifier)
                        .set(LibrarySourceTab.drive);
                  },
                ),
              MixarMenuItem(
                title: const Text('Analyze tracks…'),
                onPress: () {
                  unawaited(_analyze(context, ref, controller));
                },
              ),
              MixarMenuItem(
                title: const Text('Export to CDJ USB…'),
                onPress: () {
                  unawaited(_exportCdjUsb(context, controller));
                },
              ),
            ],
          ),
          MixarMenuGroup(
            children: [
              MixarMenuItem(
                title: const Text('Delete'),
                destructive: true,
                onPress: () {
                  unawaited(_delete(context, ref, controller));
                },
              ),
            ],
          ),
        ],
      ),
      childBuilder: (context, controller) => LibraryIconButton(
        icon: LucideIcons.ellipsisVertical,
        semanticsLabel: 'Collection actions',
        visualSize: 36,
        iconSize: 20,
        pressHeight: 48,
        pressWidth: 36,
        onPress: controller.toggle,
      ),
    );
  }
}

class _RenameCollectionDialogBody extends StatefulWidget {
  const new({required this.initialName});

  final String initialName;

  @override
  State<_RenameCollectionDialogBody> createState() =>
      _RenameCollectionDialogBodyState();
}

class _RenameCollectionDialogBodyState
    extends State<_RenameCollectionDialogBody> {
  late final TextEditingController _name;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
    _selectAll();
    WidgetsBinding.instance.addPostFrameCallback((_) => _selectAll());
  }

  void _selectAll() {
    if (!mounted) {
      return;
    }
    _name.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _name.text.length,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _trimmed => _name.text.trim();

  void _submit() {
    if (_trimmed.isEmpty) {
      return;
    }
    Navigator.of(context).pop(_trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = _trimmed.isNotEmpty;
    return MixarDialog(
      title: 'Rename collection',
      onSubmit: canSubmit ? _submit : null,
      actions: [
        AppButton(
          variant: .outline,
          onPress: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        AppButton(
          onPress: canSubmit ? _submit : null,
          child: const Text('Rename'),
        ),
      ],
      child: MixarInput(controller: _name, onChanged: (_) => setState(() {})),
    );
  }
}
