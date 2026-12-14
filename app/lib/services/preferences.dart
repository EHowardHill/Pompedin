import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/util/color.dart';
import '../editor/editor.dart';

/// App-level preferences (not saved in projects).
class Preferences {
  Preferences(this._p);

  static Future<Preferences> load() async => Preferences(await SharedPreferences.getInstance());

  final SharedPreferences _p;

  static const _ws = 'pompedin.workspace';
  static const _keymap = 'pompedin.keymap';
  static const _panels = 'pompedin.panels';
  static const _layersHeight = 'pompedin.layersHeight';
  static const _layersFit = 'pompedin.layersFit';
  static const _onboarded = 'pompedin.onboarded';
  static const _recent = 'pompedin.recent';
  static const _theme = 'pompedin.theme';

  WorkspacePrefs get workspace {
    final raw = _p.getString(_ws);
    if (raw == null) return const WorkspacePrefs();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return WorkspacePrefs(
        canvasBackground: Rgba.tryParse(j['bg'] as String?) ?? Rgba.white,
        transparentBackground: j['transparent'] == true,
        legacyTablet: j['legacyTablet'] == true,
      );
    } on Object {
      return const WorkspacePrefs();
    }
  }

  Future<void> setWorkspace(WorkspacePrefs w) => _p.setString(
    _ws,
    jsonEncode({
      'bg': w.canvasBackground.toHex(),
      'transparent': w.transparentBackground,
      'legacyTablet': w.legacyTablet,
    }),
  );

  /// 'system' | 'light' | 'dark'
  String get theme => _p.getString(_theme) ?? 'system';
  Future<void> setTheme(String t) => _p.setString(_theme, t);

  Map<String, String?>? get keymap {
    final raw = _p.getString(_keymap);
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as Map<String, dynamic>).map((k, v) => MapEntry(k, v as String?));
    } on Object {
      return null;
    }
  }

  Future<void> setKeymap(Map<String, String?> m) => _p.setString(_keymap, jsonEncode(m));

  /// Panel sizes: right panel width and timeline height.
  ({double right, double bottom}) get panels {
    final raw = _p.getString(_panels);
    try {
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        return (
          right: (j['right'] as num).toDouble().clamp(220, 480),
          bottom: (j['bottom'] as num).toDouble().clamp(120, 520),
        );
      }
    } on Object {
      // fall through to defaults
    }
    return (right: 280, bottom: 210);
  }

  /// Height of the Layers panel under the Inspector.
  double get layersHeight => (_p.getDouble(_layersHeight) ?? 320).clamp(140, 1200);

  Future<void> setLayersHeight(double h) => _p.setDouble(_layersHeight, h);

  /// Whether the Layers panel follows its contents (rows) instead of a
  /// height the user dragged to.
  bool get layersFit => _p.getBool(_layersFit) ?? true;

  Future<void> setLayersFit(bool fit) => _p.setBool(_layersFit, fit);

  Future<void> setPanels(double right, double bottom) =>
      _p.setString(_panels, jsonEncode({'right': right, 'bottom': bottom}));

  bool get onboarded => _p.getBool(_onboarded) ?? false;
  Future<void> setOnboarded() => _p.setBool(_onboarded, true);

  List<String> get recentFiles => _p.getStringList(_recent) ?? const [];
  Future<void> addRecent(String path) {
    final list = [path, ...recentFiles.where((p) => p != path)].take(10).toList();
    return _p.setStringList(_recent, list);
  }

  Future<void> clearRecent() => _p.remove(_recent);
}
