import 'dart:ui' show Color;

/// Layer colour tags, in display order (spec §1.4).
const tagColorIds = ['none', 'red', 'orange', 'yellow', 'green', 'blue', 'purple', 'pink'];

const _tagColors = <String, Color>{
  'red': Color(0xFFEF4444),
  'orange': Color(0xFFF97316),
  'yellow': Color(0xFFEAB308),
  'green': Color(0xFF22C55E),
  'blue': Color(0xFF3B82F6),
  'purple': Color(0xFFA855F7),
  'pink': Color(0xFFEC4899),
};

/// The colour for a tag id, or null for `none` / unknown ids.
Color? tagColor(String? id) => _tagColors[id];
