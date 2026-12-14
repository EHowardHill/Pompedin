import 'layer.dart';
import 'project.dart';

/// Read-only queries over the flat layer list.
extension LayerTree on Project {
  /// Children of [parentId] (null = root), back → front.
  List<LayerNode> childrenOf(int? parentId) {
    final kids = [
      for (final l in layers)
        if (l.parentId == parentId) l,
    ];
    kids.sort((a, b) => a.z.compareTo(b.z));
    return kids;
  }

  /// Every drawable layer in render order (back → front), folders flattened.
  List<DrawLayer> get drawables {
    final out = <DrawLayer>[];
    void walk(int? parent) {
      for (final n in childrenOf(parent)) {
        if (n is FolderNode) {
          walk(n.id);
        } else if (n is DrawLayer) {
          out.add(n);
        }
      }
    }

    walk(null);
    return out;
  }

  /// Drawables top-first (the "layer index" space for multi-key ops).
  List<DrawLayer> get drawablesTopFirst => drawables.reversed.toList();

  FolderNode? parentOf(LayerNode n) {
    final p = byId(n.parentId);
    return p is FolderNode ? p : null;
  }

  Iterable<FolderNode> ancestorsOf(LayerNode n) sync* {
    var p = parentOf(n);
    final seen = <int>{};
    while (p != null && seen.add(p.id)) {
      yield p;
      p = parentOf(p);
    }
  }

  bool isDescendant(LayerNode n, int ancestorId) => ancestorsOf(n).any((a) => a.id == ancestorId);

  /// Switch folders show one child per frame; frames before the first key
  /// use the first key's pick. Falls back to the top child.
  int? switchChild(FolderNode folder, int frame) {
    final kids = childrenOf(folder.id);
    if (kids.isEmpty) return null;
    final topDefault = kids.last.id;
    if (folder.switchKeys.isEmpty) return topDefault;
    final keys = folder.switchKeys.keys.toList()..sort();
    var chosen = folder.switchKeys[keys.first]!;
    for (final k in keys) {
      if (k <= frame) {
        chosen = folder.switchKeys[k]!;
      } else {
        break;
      }
    }
    return kids.any((k) => k.id == chosen) ? chosen : topDefault;
  }

  /// Whether [l] draws at [frame]: own and ancestor visibility, and every
  /// switch ancestor picks the branch containing it.
  bool isRenderable(LayerNode l, int frame) {
    if (l is FolderNode || !l.visible) return false;
    LayerNode node = l;
    var p = parentOf(node);
    final seen = <int>{};
    while (p != null && seen.add(p.id)) {
      if (!p.visible) return false;
      if (p.isSwitch && switchChild(p, frame) != node.id) return false;
      node = p;
      p = parentOf(p);
    }
    return true;
  }

  /// Visible, but hidden by a switch ancestor at [frame] (for UI hints).
  bool isHiddenBySwitch(LayerNode l, int frame) {
    LayerNode node = l;
    for (final p in ancestorsOf(l)) {
      if (p.isSwitch && switchChild(p, frame) != node.id) return true;
      node = p;
    }
    return false;
  }

  double ancestorOpacity(LayerNode l) => ancestorsOf(l).fold(1.0, (o, f) => o * f.opacity);

  /// Rows for the layers panel / timeline: top-first, depth-annotated,
  /// collapsed folders hide their children.
  List<({LayerNode node, int depth})> visibleTree() {
    final out = <({LayerNode node, int depth})>[];
    void walk(int? parent, int depth) {
      for (final n in childrenOf(parent).reversed) {
        out.add((node: n, depth: depth));
        if (n is FolderNode && n.expanded) walk(n.id, depth + 1);
      }
    }

    walk(null, 0);
    return out;
  }

  int nextZ(int? parentId) {
    final sib = childrenOf(parentId);
    return sib.isEmpty ? 0 : sib.last.z + 1;
  }
}
