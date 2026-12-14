/// The right-hand inspector: a native segmented tab strip over Brush,
/// Onion, Guides, Camera, Project and Export pages (replaces the original
/// ribbon's settings groups).
library;

import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../editor/editor.dart';
import '../../render/assets.dart';
import 'brush_page.dart';
import 'camera_page.dart';
import 'export_page.dart';
import 'export_request.dart';
import 'guides_page.dart';
import 'onion_page.dart';
import 'project_page.dart';
import 'selection_style.dart';

export 'export_request.dart';
export 'selection_style.dart';

/// App-shell hooks used by the inspector. All are optional; missing ones
/// disable or hide the corresponding control.
class InspectorCallbacks {
  const InspectorCallbacks({
    this.pickColor,
    this.refreshBrushes,
    this.openBrushFolder,
    this.selectionStyle,
    this.applySelectionStyle,
    this.loadAudio,
    this.removeAudio,
    this.onPrefsChanged,
    this.theme,
    this.setTheme,
    this.editShortcuts,
    this.export,
    this.toast,
  });

  /// Starts the eyedropper; the picked colour goes to the fill when
  /// [isFill], else to the stroke (selection-aware, like the colour wells).
  final void Function(bool isFill)? pickColor;

  /// Reloads the brush library. Defaults to `brushes.load()`.
  final Future<void> Function()? refreshBrushes;

  /// Reveals the user brush folder in Finder.
  final VoidCallback? openBrushFolder;

  /// The current canvas selection's style (null = no selection).
  final SelectionStyleGetter? selectionStyle;

  /// Applies a style change to the selection.
  final SelectionStyleApplier? applySelectionStyle;

  /// Opens the "Load Audio Track" dialog.
  final VoidCallback? loadAudio;

  /// Removes the soundtrack (the shell should confirm first, spec §5.1).
  final VoidCallback? removeAudio;

  /// Persists workspace prefs after the inspector set `editor.prefs`.
  final void Function(WorkspacePrefs prefs)? onPrefsChanged;

  /// Current theme: `'system' | 'light' | 'dark'`.
  final String Function()? theme;

  /// Applies and persists a theme (`'system' | 'light' | 'dark'`).
  final void Function(String theme)? setTheme;

  /// Opens the keyboard-shortcuts editor.
  final VoidCallback? editShortcuts;

  /// Runs an export from the Export page.
  final void Function(ExportRequest request)? export;

  /// Shows a transient message.
  final void Function(String message)? toast;
}

/// Inspector pages, in tab order.
enum InspectorPage {
  brush('Brush'),
  onion('Onion'),
  guides('Guides'),
  camera('Camera'),
  project('Project'),
  export('Export');

  const InspectorPage(this.label);
  final String label;
}

class Inspector extends StatefulWidget {
  const Inspector({
    super.key,
    required this.editor,
    required this.brushes,
    required this.callbacks,
    this.initialPage = InspectorPage.brush,
  });

  final Editor editor;
  final BrushLibrary brushes;
  final InspectorCallbacks callbacks;
  final InspectorPage initialPage;

  @override
  State<Inspector> createState() => InspectorState();
}

/// Public so the shell can switch pages (e.g. File › Export… → Export tab)
/// through a `GlobalKey<InspectorState>`.
class InspectorState extends State<Inspector> {
  late final MacosTabController _tabs = MacosTabController(
    length: InspectorPage.values.length,
    initialIndex: widget.initialPage.index,
  );

  /// Export settings survive tab switches.
  final ExportPageModel _export = ExportPageModel();
  String? _theme;

  InspectorPage get page => InspectorPage.values[_tabs.index];

  void showPage(InspectorPage p) => _tabs.index = p.index;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTab);
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    super.dispose();
  }

  void _onTab() => setState(() {});

  String get _currentTheme => widget.callbacks.theme?.call() ?? _theme ?? 'system';

  void _setTheme(String t) {
    setState(() => _theme = t);
    widget.callbacks.setTheme?.call(t);
  }

  Widget _page() {
    final e = widget.editor;
    final cb = widget.callbacks;
    return switch (page) {
      InspectorPage.brush => BrushPage(editor: e, brushes: widget.brushes, callbacks: cb),
      InspectorPage.onion => OnionPage(editor: e),
      InspectorPage.guides => GuidesPage(editor: e),
      InspectorPage.camera => CameraPage(editor: e),
      InspectorPage.project => ProjectPage(
        editor: e,
        callbacks: cb,
        theme: _currentTheme,
        onTheme: _setTheme,
      ),
      InspectorPage.export => ExportPage(editor: e, callbacks: cb, model: _export),
    };
  }

  @override
  Widget build(BuildContext context) {
    final divider = MacosTheme.of(context).dividerColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: MacosSegmentedControl(
                controller: _tabs,
                tabs: [for (final p in InspectorPage.values) MacosTab(label: p.label)],
              ),
            ),
          ),
        ),
        Container(height: 1, color: divider),
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([widget.editor, widget.brushes]),
            builder: (context, _) => SingleChildScrollView(
              key: PageStorageKey('inspector.${page.name}'),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
              child: _page(),
            ),
          ),
        ),
      ],
    );
  }
}
