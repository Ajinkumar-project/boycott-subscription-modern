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

  static String displayLabel(String preset) {
    return switch (preset.toLowerCase()) {
      'pink' => 'Pink',
      'crimson' => 'Crimson',
      'red' => 'Red',
      'indigo' => 'Indigo',
      'purple' => 'Purple',
      'cyan' => 'Cyan',
      'green' => 'Green',
      'teal' => 'Teal',
      'orange' => 'Orange',
      'amber' => 'Amber',
      'blue' => 'Blue',
      _ => preset,
    };
  }

  /// Deduplicated `(preset, argb, label)` entries for dropdown menus so
  /// `DropdownButton<int>` never receives duplicate values or misses presets
  /// configured in [SettingsPage] or returned by the backend.
  static List<({String preset, int argb, String label})> get uniqueArgbOptions {
    final seen = <int>{};
    final options = <({String preset, int argb, String label})>[];
    for (final preset in availablePresets) {
      final argb = toArgb(preset);
      if (seen.add(argb)) {
        options.add((preset: preset, argb: argb, label: displayLabel(preset)));
      }
    }
    return options;
  }

  /// Returns [argb] if it matches one of [uniqueArgbOptions], otherwise falls
  /// back safely to the default `'pink'` ARGB value.
  static int resolveSafeArgb(int argb) {
    for (final option in uniqueArgbOptions) {
      if (option.argb == argb) {
        return option.argb;
      }
    }
    return toArgb(fromArgb(argb));
  }
}
