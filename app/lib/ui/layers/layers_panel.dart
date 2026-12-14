import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide BlendMode;
import 'package:macos_ui/macos_ui.dart';

import '../../core/document/document.dart';
import '../../core/model/layer.dart';
import '../../core/model/project.dart';
import '../../core/model/tree.dart';
import '../../editor/editor.dart';
import 'layer_settings_dialog.dart';
import 'tag_colors.dart';

const double kLayerRowH = 26;

/// Height of the opacity bar above the rows.
const double kLayerOpacityBarH = 34;

/// Height of the button bar below the rows.
const double kLayerToolbarH = 32;
const double kLayerIndent = 14;

/// Where a dragged row lands relative to the target row.
enum DropZone { above, inside, below }

/// Drop-zone rule (spec §1.4): folders — top 33 % above, else inside;
/// layers — top 50 % above, else below. [fraction] is 0..1 within the row.
DropZone dropZoneFor(LayerNode target, double fraction) {
  if (target is FolderNode) return fraction < 0.33 ? DropZone.above : DropZone.inside;
  return fraction < 0.5 ? DropZone.above : DropZone.below;
}

/// Native source-list styled layer tree with opacity control and toolbar.
class LayersPanel extends StatefulWidget {
  const LayersPanel({super.key, required this.editor, this.onImportImage, this.backgroundColor});

  /// Height that shows [rows] rows with no scrolling (bars and dividers
  /// included).
  static double contentHeight(int rows) =>
      kLayerOpacityBarH + 1 + rows * kLayerRowH + 1 + kLayerToolbarH;

  final Editor editor;

  /// Called by the toolbar's Import Image button (the shell owns file picking).
  final VoidCallback? onImportImage;

  /// Panel background; defaults to the theme's canvas colour. Pass
  /// transparent when hosting inside a translucent macOS sidebar.
  final Color? backgroundColor;

  @override
  State<LayersPanel> createState() => _LayersPanelState();
}

class _LayersPanelState extends State<LayersPanel> {
  final _scroll = ScrollController();
  final _opCtl = TextEditingController();
  final _opFocus = FocusNode();
  bool _opGestureRecorded = false;

  // Pointer / drag state.
  bool _buttonHit = false;
  int? _pressId;
  Offset _pressPos = Offset.zero;
  bool _dragging = false;
  Offset _dragPos = Offset.zero;
  int? _dropTarget;
  DropZone? _dropZone;
  int? _lastClickId;
  DateTime _lastClick = DateTime.fromMillisecondsSinceEpoch(0);

  Editor get ed => widget.editor;
  Document get doc => ed.doc;
  Project get project => doc.project;

  @override
  void initState() {
    super.initState();
    doc.addListener(_onDoc);
    _syncOpacity();
  }

  @override
  void didUpdateWidget(LayersPanel old) {
    super.didUpdateWidget(old);
    if (old.editor.doc != doc) {
      old.editor.doc.removeListener(_onDoc);
      doc.addListener(_onDoc);
    }
  }

  @override
  void dispose() {
    doc.removeListener(_onDoc);
    _scroll.dispose();
    _opCtl.dispose();
    _opFocus.dispose();
    super.dispose();
  }

  void _onDoc() {
    if (!mounted) return;
    _syncOpacity();
    setState(() {});
  }

  void _syncOpacity() {
    if (_opFocus.hasFocus) return;
    final n = doc.activeNode;
    _opCtl.text = n == null ? '' : '${(n.opacity * 100).round()}';
  }

  // ───────────────────────────── opacity ─────────────────────────────

  void _setOpacityLive(double v) {
    final id = doc.activeId;
    if (id == null) return;
    if (!_opGestureRecorded) {
      doc.checkpoint();
      _opGestureRecorded = true;
    }
    doc.updateNode(id, (n) => n.withBase(opacity: v.clamp(0.0, 1.0)), record: false);
  }

  void _commitOpacityField() {
    final id = doc.activeId;
    final v = int.tryParse(_opCtl.text.trim());
    if (id == null || v == null) {
      _syncOpacity();
      return;
    }
    final o = v.clamp(0, 100) / 100;
    if ((project.byId(id)!.opacity - o).abs() > 1e-9) {
      doc.updateNode(id, (n) => n.withBase(opacity: o));
    }
    _opCtl.text = '${v.clamp(0, 100)}';
  }

  // ───────────────────────────── row pointer handling ─────────────────────────────

  List<({LayerNode node, int depth})> get _rows => project.visibleTree();

  int _rowIndexAt(double localY) => ((localY + _scroll.offset) / kLayerRowH).floor();

  void _down(PointerDownEvent e) {
    if (_buttonHit) {
      _buttonHit = false;
      _pressId = null;
      return;
    }
    if (e.buttons & kPrimaryMouseButton == 0) return;
    final rows = _rows;
    final i = _rowIndexAt(e.localPosition.dy);
    if (i < 0 || i >= rows.length) return;
    _pressId = rows[i].node.id;
    _pressPos = e.localPosition;
    _dragging = false;
  }

  void _move(PointerMoveEvent e) {
    if (_pressId == null) return;
    final d = e.localPosition - _pressPos;
    if (!_dragging && d.dx.abs() + d.dy.abs() > 5) _dragging = true;
    if (!_dragging) return;
    _dragPos = e.localPosition;
    final rows = _rows;
    final y = e.localPosition.dy + _scroll.offset;
    final i = (y / kLayerRowH).floor();
    if (i < 0 || i >= rows.length) {
      _dropTarget = null;
      _dropZone = null;
    } else {
      final target = rows[i].node;
      final frac = (y - i * kLayerRowH) / kLayerRowH;
      final drag = project.byId(_pressId);
      final valid = drag != null && target.id != drag.id && !project.isDescendant(target, drag.id);
      _dropTarget = valid ? target.id : null;
      _dropZone = valid ? dropZoneFor(target, frac) : null;
    }
    setState(() {});
  }

  void _up(PointerUpEvent e) {
    final id = _pressId;
    _pressId = null;
    if (id == null) return;
    if (_dragging) {
      _dragging = false;
      final t = _dropTarget, z = _dropZone;
      _dropTarget = null;
      _dropZone = null;
      if (t != null && z != null) {
        doc.moveNode(id, t, switch (z) {
          DropZone.above => -1,
          DropZone.inside => 0,
          DropZone.below => 1,
        });
      }
      setState(() {});
      return;
    }
    final now = DateTime.now();
    final isDouble =
        _lastClickId == id && now.difference(_lastClick) < const Duration(milliseconds: 400);
    _lastClickId = id;
    _lastClick = now;
    if (doc.activeId != id) doc.setActive(id);
    if (isDouble) {
      _lastClickId = null;
      _openSettings(id);
    }
  }

  void _cancel() {
    _pressId = null;
    _dragging = false;
    _dropTarget = null;
    _dropZone = null;
    setState(() {});
  }

  void _openSettings([int? id]) {
    final target = id ?? doc.activeId;
    if (target == null) return;
    showLayerSettingsDialog(context, doc, target);
  }

  // ───────────────────────────── build ─────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final rows = _rows;
    final active = doc.activeNode;
    return ColoredBox(
      color: widget.backgroundColor ?? theme.canvasColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _opacityBar(theme, active),
          Container(height: 1, color: theme.dividerColor),
          Expanded(
            child: Listener(
              onPointerDown: _down,
              onPointerMove: _move,
              onPointerUp: _up,
              onPointerCancel: (_) => _cancel(),
              child: Stack(
                children: [
                  ScrollConfiguration(
                    // Mouse drags reorder rows; only the trackpad scrolls.
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(dragDevices: {PointerDeviceKind.trackpad}),
                    child: ListView.builder(
                      controller: _scroll,
                      padding: EdgeInsets.zero,
                      itemExtent: kLayerRowH,
                      itemCount: rows.length,
                      itemBuilder: (context, i) => _row(theme, rows[i].node, rows[i].depth),
                    ),
                  ),
                  if (_dragging && _pressId != null) _ghost(theme),
                ],
              ),
            ),
          ),
          Container(height: 1, color: theme.dividerColor),
          _toolbar(theme),
        ],
      ),
    );
  }

  Widget _ghost(MacosThemeData theme) {
    final n = project.byId(_pressId);
    if (n == null) return const SizedBox.shrink();
    return Positioned(
      left: _dragPos.dx + 8,
      top: _dragPos.dy - 10,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: theme.primaryColor.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(n.name, style: const TextStyle(fontSize: 12, color: Color(0xFFFFFFFF))),
        ),
      ),
    );
  }

  Widget _opacityBar(MacosThemeData theme, LayerNode? active) {
    final op = (active?.opacity ?? 1).clamp(0.0, 1.0);
    return Container(
      height: kLayerOpacityBarH,
      padding: const EdgeInsets.fromLTRB(10, 0, 8, 0),
      child: Row(
        children: [
          Text('Opacity', style: theme.typography.body.copyWith(fontSize: 12)),
          const SizedBox(width: 8),
          Expanded(
            child: Listener(
              onPointerDown: (_) => _opGestureRecorded = false,
              onPointerUp: (_) => _opGestureRecorded = false,
              child: MacosSlider(
                key: const ValueKey('layers-opacity-slider'),
                value: op,
                color: theme.primaryColor,
                onChanged: active == null ? (_) {} : _setOpacityLive,
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 40,
            height: 22,
            child: Focus(
              onFocusChange: (f) {
                if (!f) _commitOpacityField();
              },
              child: MacosTextField(
                key: const ValueKey('layers-opacity-field'),
                controller: _opCtl,
                focusNode: _opFocus,
                style: theme.typography.body.copyWith(fontSize: 12),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onSubmitted: (_) => _commitOpacityField(),
              ),
            ),
          ),
          Text('%', style: theme.typography.body.copyWith(fontSize: 12)),
        ],
      ),
    );
  }

  Widget _toolbar(MacosThemeData theme) {
    Widget b(IconData icon, String tip, VoidCallback? onTap, String key) => MacosTooltip(
      message: tip,
      child: MacosIconButton(
        key: ValueKey(key),
        icon: MacosIcon(icon, size: 16, color: theme.typography.body.color),
        boxConstraints: const BoxConstraints(
          minWidth: 26,
          minHeight: 24,
          maxWidth: 30,
          maxHeight: 26,
        ),
        padding: const EdgeInsets.all(3),
        onPressed: onTap,
      ),
    );
    final id = doc.activeId;
    return SizedBox(
      height: kLayerToolbarH,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            b(CupertinoIcons.plus, 'New Layer', () => doc.addLayer(), 'layers-new'),
            b(
              CupertinoIcons.folder_badge_plus,
              'New Folder',
              () => doc.addFolder(),
              'layers-folder',
            ),
            b(
              CupertinoIcons.arrow_right_arrow_left_square,
              'New Switch Folder',
              () => doc.addFolder(switcher: true),
              'layers-switch',
            ),
            b(
              CupertinoIcons.plus_square_on_square,
              'Duplicate',
              id == null ? null : () => doc.duplicateNode(id),
              'layers-duplicate',
            ),
            b(
              CupertinoIcons.trash,
              'Delete',
              id == null ? null : () => doc.deleteNode(id),
              'layers-delete',
            ),
            const Spacer(),
            b(CupertinoIcons.photo, 'Import Image', widget.onImportImage, 'layers-import'),
            b(
              CupertinoIcons.gear,
              'Layer Settings',
              id == null ? null : () => _openSettings(),
              'layers-settings',
            ),
          ],
        ),
      ),
    );
  }

  /// Small tap target that keeps the row from treating the press as a
  /// select / drag.
  Widget _hit({required Widget child, required VoidCallback onTap, Key? key, String? tip}) {
    Widget w = Listener(
      onPointerDown: (_) => _buttonHit = true,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 18,
          height: kLayerRowH,
          child: Center(child: child),
        ),
      ),
    );
    if (tip != null) w = MacosTooltip(message: tip, child: w);
    return w;
  }

  Widget _row(MacosThemeData theme, LayerNode n, int depth) {
    final selected = n.id == doc.activeId;
    final dark = theme.brightness == Brightness.dark;
    final fg = selected
        ? const Color(0xFFFFFFFF)
        : (dark ? const Color(0xFFE5E5E7) : const Color(0xFF1D1D1F));
    final dim = fg.withValues(alpha: 0.6);
    final parent = project.parentOf(n);
    final inSwitch = n is DrawLayer && parent != null && parent.isSwitch;
    final isPick = inSwitch && project.switchChild(parent, doc.frame) == n.id;
    final tag = tagColor(n.colorTag);
    final badgeStyle = TextStyle(fontSize: 10, color: dim, fontWeight: FontWeight.w600);

    final children = <Widget>[SizedBox(width: depth * kLayerIndent)];
    if (n is FolderNode) {
      children.add(
        _hit(
          key: ValueKey('layer-disclose-${n.id}'),
          onTap: () => doc.updateNode(
            n.id,
            (x) => (x as FolderNode).copyWith(expanded: !x.expanded),
            record: false,
          ),
          child: AnimatedRotation(
            turns: n.expanded ? 0.25 : 0,
            duration: const Duration(milliseconds: 120),
            child: Icon(CupertinoIcons.right_chevron, size: 10, color: dim),
          ),
        ),
      );
    } else {
      children.add(const SizedBox(width: kLayerIndent + 4));
    }
    children.add(
      _hit(
        key: ValueKey('layer-vis-${n.id}'),
        tip: inSwitch ? 'Show this child from the current frame' : 'Toggle visibility',
        onTap: () => doc.toggleVisibility(n.id),
        child: inSwitch
            ? Icon(
                isPick ? CupertinoIcons.largecircle_fill_circle : CupertinoIcons.circle,
                size: 12,
                color: isPick ? fg : dim,
              )
            : Icon(
                n.visible ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                size: 13,
                color: n.visible ? fg : dim,
              ),
      ),
    );
    children.add(const SizedBox(width: 4));
    final IconData icon = switch (n) {
      FolderNode(isSwitch: true) => CupertinoIcons.arrow_right_arrow_left_square,
      FolderNode() => n.expanded ? CupertinoIcons.folder_open : CupertinoIcons.folder,
      DrawLayer(isImage: true) => CupertinoIcons.photo,
      DrawLayer() => CupertinoIcons.pencil_outline,
    };
    children.add(
      Icon(icon, size: 14, color: selected ? fg : (n is FolderNode ? theme.primaryColor : dim)),
    );
    children.add(const SizedBox(width: 6));
    children.add(
      Expanded(
        child: Text(
          n.name,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            color: fg,
            fontWeight: n is FolderNode ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
    // Badges.
    final badges = <Widget>[];
    if (n is FolderNode) {
      if (n.isSwitch) badges.add(Text('SW', style: badgeStyle));
      if (n.opacity < 0.995) badges.add(Text('${(n.opacity * 100).round()}%', style: badgeStyle));
    } else if (n is DrawLayer) {
      if (n.locked) badges.add(Icon(CupertinoIcons.lock_fill, size: 10, color: dim));
      if (n.reference) badges.add(Icon(CupertinoIcons.scope, size: 11, color: dim));
      if (n.wobble.enabled) badges.add(Icon(CupertinoIcons.waveform, size: 11, color: dim));
      if (n.blendMode != BlendMode.normal) {
        badges.add(Text(n.blendMode.label[0].toUpperCase(), style: badgeStyle));
      }
      if (n.opacity < 0.995) badges.add(Text('${(n.opacity * 100).round()}%', style: badgeStyle));
    }
    for (final b in badges) {
      children.add(Padding(padding: const EdgeInsets.only(left: 4), child: b));
    }
    children.add(
      _hit(
        key: ValueKey('layer-gear-${n.id}'),
        onTap: () => _openSettings(n.id),
        child: Icon(CupertinoIcons.gear, size: 12, color: dim),
      ),
    );
    children.add(const SizedBox(width: 4));

    final isDrop = _dragging && _dropTarget == n.id;
    final lineColor = theme.primaryColor;
    return Opacity(
      key: ValueKey('layer-row-${n.id}'),
      opacity: inSwitch && !isPick ? 0.45 : 1,
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? theme.primaryColor
                    : (isDrop && _dropZone == DropZone.inside
                          ? theme.primaryColor.withValues(alpha: 0.2)
                          : null),
                borderRadius: BorderRadius.circular(5),
                border: isDrop && _dropZone == DropZone.inside
                    ? Border.all(color: lineColor, width: 1.5)
                    : null,
              ),
            ),
          ),
          if (tag != null)
            Positioned(
              left: 6,
              top: 4,
              bottom: 4,
              width: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(color: tag, borderRadius: BorderRadius.circular(1.5)),
              ),
            ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(left: 10, right: 6),
              child: Row(children: children),
            ),
          ),
          if (isDrop && _dropZone != DropZone.inside)
            Positioned(
              left: 10 + depth * kLayerIndent,
              right: 8,
              top: _dropZone == DropZone.above ? 0 : null,
              bottom: _dropZone == DropZone.below ? 0 : null,
              height: 2,
              child: ColoredBox(color: lineColor),
            ),
        ],
      ),
    );
  }
}
