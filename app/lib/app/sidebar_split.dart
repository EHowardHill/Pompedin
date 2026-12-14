import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../core/document/document.dart';
import '../core/model/tree.dart';
import '../services/preferences.dart';
import '../ui/layers/layers_panel.dart';
import 'touch.dart';

/// The right sidebar's split: [top] (the Inspector) fills, and the Layers
/// panel below sizes itself to its rows. Dragging the divider sets a
/// height of your own; dragging back near the fitted height snaps to it
/// (and the panel follows its rows again), as does double-clicking it.
class SidebarSplit extends StatefulWidget {
  const SidebarSplit({
    super.key,
    required this.doc,
    required this.prefs,
    required this.top,
    required this.layers,
  });

  final Document doc;
  final Preferences prefs;
  final Widget top;

  /// The Layers section (header + panel).
  final Widget layers;

  /// Height of the "LAYERS" header above the panel.
  static const headerH = 28.0;

  /// Space the Inspector keeps.
  static const minTop = 200.0;

  /// The shortest Layers can get (about two rows).
  static const minBottom = 120.0;

  /// How close (logical px) a drag must end to the fitted height to snap.
  static const snapDistance = 28.0;

  /// The Layers height that shows [rows] rows without scrolling.
  static double fitHeight(int rows) => headerH + LayersPanel.contentHeight(math.max(rows, 1)) + 4;

  @override
  State<SidebarSplit> createState() => SidebarSplitState();
}

class SidebarSplitState extends State<SidebarSplit> {
  late bool _fit = widget.prefs.layersFit;
  late double _manual = widget.prefs.layersHeight;
  double? _drag;

  /// Layout from the last build, for drag handlers that run before the
  /// next frame.
  double _fitH = 0, _maxH = double.infinity;
  late int _rows = _rowCount();

  /// Whether Layers is following its contents (for tests).
  bool get fitted => _fit;

  int _rowCount() => widget.doc.project.visibleTree().length;

  @override
  void initState() {
    super.initState();
    widget.doc.addListener(_onDoc);
  }

  @override
  void didUpdateWidget(SidebarSplit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.doc != widget.doc) {
      oldWidget.doc.removeListener(_onDoc);
      widget.doc.addListener(_onDoc);
    }
  }

  @override
  void dispose() {
    widget.doc.removeListener(_onDoc);
    super.dispose();
  }

  /// The document notifies on every edit; only the row count matters.
  void _onDoc() {
    final n = _rowCount();
    if (n != _rows) setState(() => _rows = n);
  }

  void _snapToFit() {
    setState(() {
      _fit = true;
      _drag = null;
    });
    widget.prefs.setLayersFit(true);
  }

  /// The height a drag to [drag] shows: the fitted height is magnetic.
  double _dragged(double drag) {
    if ((drag - _fitH).abs() <= SidebarSplit.snapDistance) return _fitH;
    return drag.clamp(SidebarSplit.minBottom, _maxH);
  }

  @override
  Widget build(BuildContext context) {
    final dark = MacosTheme.brightnessOf(context) == Brightness.dark;
    final touch = isTouchPlatform;
    return LayoutBuilder(
      builder: (context, c) {
        final maxH = math.max(SidebarSplit.minBottom, c.maxHeight - SidebarSplit.minTop);
        double clampH(double h) => h.clamp(SidebarSplit.minBottom, maxH);
        final fit = clampH(SidebarSplit.fitHeight(_rows));
        _fitH = fit;
        _maxH = maxH;
        final drag = _drag;
        final dragH = drag == null ? null : _dragged(drag);
        final h = dragH ?? (_fit ? fit : clampH(_manual));
        final grip = touch ? 16.0 : 7.0;
        return Column(
          children: [
            Expanded(child: widget.top),
            MouseRegion(
              cursor: SystemMouseCursors.resizeRow,
              child: GestureDetector(
                key: const Key('sidebar.divider'),
                behavior: HitTestBehavior.opaque,
                // Measure from the press, so the divider stays under the
                // pointer instead of lagging by the drag slop.
                dragStartBehavior: DragStartBehavior.down,
                onDoubleTap: _snapToFit,
                onVerticalDragStart: (_) => setState(() => _drag = h),
                onVerticalDragUpdate: (d) => setState(() => _drag = (_drag ?? h) - d.delta.dy),
                onVerticalDragEnd: (_) {
                  final end = _dragged(_drag ?? h);
                  if (end == _fitH) {
                    _snapToFit();
                    return;
                  }
                  setState(() {
                    _fit = false;
                    _manual = end;
                    _drag = null;
                  });
                  widget.prefs.setLayersFit(false);
                  widget.prefs.setLayersHeight(end);
                },
                child: SizedBox(
                  height: grip,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        height: 1,
                        color: dark ? const Color(0xFF000000) : const Color(0xFFD1D1D1),
                      ),
                      // A grabber pill on iPad, where there's no resize cursor.
                      if (touch)
                        Container(
                          width: 36,
                          height: 5,
                          decoration: BoxDecoration(
                            color: dark ? const Color(0xFF48484A) : const Color(0xFFC7C7CC),
                            borderRadius: BorderRadius.circular(2.5),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedContainer(
              key: const Key('sidebar.layers'),
              duration: drag == null ? const Duration(milliseconds: 180) : Duration.zero,
              curve: Curves.easeOutCubic,
              height: h,
              child: widget.layers,
            ),
          ],
        );
      },
    );
  }
}
