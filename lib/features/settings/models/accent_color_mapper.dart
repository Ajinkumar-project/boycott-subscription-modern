import 'package:material_ui/material_ui.dart';

/// Bidirectional mapping between backend string color presets and local ARGB integers.
abstract final class AccentColorMapper {
  static const Map<String, int> nameToArgb = <String, int>{
    'pink': 0xFFFF4081, // Colors.pinkAccent
    'crimson': 0xFFDC143C,
    'red': 0xFFFF5252, // Colors.redAccent
    'indigo': 0xFF536DFE, // Colors.indigoAccent
    'purple': 0xFF7C4DFF, // Colors.deepPurpleAccent
    'cyan': 0xFF18FFFF, // Colors.cyanAccent
    'green': 0xFF00E676, // Colors.greenAccent.shade400
    'teal': 0xFF64FFDA, // Colors.tealAccent
    'orange': 0xFFFFAB40, // Colors.orangeAccent
    'amber': 0xFFFFD740, // Colors.amberAccent
    'blue': 0xFF448AFF, // Colors.blueAccent
  };

  static const List<String> availablePresets = <String>[
    'pink',
    'crimson',
    'red',
    'indigo',
    'purple',
    'cyan',
    'green',
    'teal',
    'orange',
    'amber',
    'blue',
  ];

  static int toArgb(String? preset) {
    if (preset == null) return nameToArgb['pink']!;
    return nameToArgb[preset.toLowerCase()] ?? nameToArgb['pink']!;
  }

  static String fromArgb(int argb) {
    for (final entry in nameToArgb.entries) {
      if (entry.value == argb) {
        return entry.key;
      }
    }
    // Also match legacy deepPurpleAccent if encountered
    if (argb == Colors.deepPurpleAccent.toARGB32()) {
      return 'purple';
    }
    if (argb == Colors.greenAccent.shade400.toARGB32()) {
      return 'green';
    }
    return 'pink';
  }

  static Color toColor(String? preset) => Color(toArgb(preset));
}
