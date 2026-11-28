import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A colour theme for the whole app: the brand colour, its light shade
/// (selected tabs, chips, highlights) and the "good" accent.
enum AppPalette {
  green('Pharmacy green', Color(0xFF14493D), Color(0xFFD7EBE3), Color(0xFF1E8E5A)),
  ocean('Ocean blue', Color(0xFF15406B), Color(0xFFDCE8F5), Color(0xFF1F6FB8)),
  teal('Teal', Color(0xFF0F4C5C), Color(0xFFD5ECEF), Color(0xFF13838F)),
  royal('Royal purple', Color(0xFF3E2A6B), Color(0xFFE6E0F3), Color(0xFF6A4BB0)),
  maroon('Maroon', Color(0xFF5C1A2B), Color(0xFFF3DDE2), Color(0xFFA3324D)),
  graphite('Graphite', Color(0xFF263238), Color(0xFFE1E6EA), Color(0xFF4A6572));

  const AppPalette(this.label, this.primary, this.container, this.accent);
  final String label;
  final Color primary;
  final Color container;
  final Color accent;

  static AppPalette fromName(String? name) =>
      AppPalette.values.firstWhere((p) => p.name == name, orElse: () => AppPalette.green);
}

/// How big the text is across the app.
enum TextSize {
  normal('Normal', 1.0),
  large('Large', 1.12),
  extraLarge('Extra large', 1.25);

  const TextSize(this.label, this.scale);
  final String label;
  final double scale;

  static TextSize fromName(String? name) =>
      TextSize.values.firstWhere((t) => t.name == name, orElse: () => TextSize.normal);
}

class Appearance {
  final AppPalette palette;
  final TextSize textSize;
  const Appearance({this.palette = AppPalette.green, this.textSize = TextSize.normal});

  Appearance copyWith({AppPalette? palette, TextSize? textSize}) =>
      Appearance(palette: palette ?? this.palette, textSize: textSize ?? this.textSize);
}

/// The look chosen in Settings, kept on this device.
class AppearanceNotifier extends StateNotifier<Appearance> {
  AppearanceNotifier() : super(const Appearance()) {
    _load();
  }

  static const _paletteKey = 'appearance.palette';
  static const _textKey = 'appearance.textSize';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final loaded = Appearance(
        palette: AppPalette.fromName(prefs.getString(_paletteKey)),
        textSize: TextSize.fromName(prefs.getString(_textKey)),
      );
      if (mounted && (loaded.palette != state.palette || loaded.textSize != state.textSize)) state = loaded;
    } catch (_) {
      // Keep the default look.
    }
  }

  Future<void> setPalette(AppPalette palette) async {
    state = state.copyWith(palette: palette);
    try {
      await (await SharedPreferences.getInstance()).setString(_paletteKey, palette.name);
    } catch (_) {}
  }

  Future<void> setTextSize(TextSize size) async {
    state = state.copyWith(textSize: size);
    try {
      await (await SharedPreferences.getInstance()).setString(_textKey, size.name);
    } catch (_) {}
  }
}

final appearanceProvider = StateNotifierProvider<AppearanceNotifier, Appearance>((ref) => AppearanceNotifier());
