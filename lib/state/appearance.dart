import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A place the app can stand in. Its picture runs behind the title bars, in
/// the light the sun gives just then (see presentation/scenery).
enum Place { forest, ocean, underwater, space, christmas }

/// A theme for the whole app: the brand colour, its light shade (selected
/// tabs, chips, highlights) and the "good" accent, with a place or without.
/// The names are what every device has saved: they must never change.
enum AppPalette {
  forest('Forest', Color(0xFF14493D), Color(0xFFD7EBE3), Color(0xFF1E8E5A), Place.forest),
  sea('Ocean', Color(0xFF15406B), Color(0xFFDCE8F5), Color(0xFF1F6FB8), Place.ocean),
  reef('Underwater', Color(0xFF0B4F6C), Color(0xFFD3EBF1), Color(0xFF0F7690), Place.underwater),
  space('Space', Color(0xFF322A6B), Color(0xFFE5E2F5), Color(0xFF5B4BB8), Place.space),
  christmas('Christmas', Color(0xFF8E1B2E), Color(0xFFF8DFE1), Color(0xFF1F7A4D), Place.christmas),
  green('Green', Color(0xFF14493D), Color(0xFFD7EBE3), Color(0xFF1E8E5A)),
  ocean('Blue', Color(0xFF15406B), Color(0xFFDCE8F5), Color(0xFF1F6FB8)),
  teal('Teal', Color(0xFF0F4C5C), Color(0xFFD5ECEF), Color(0xFF13838F)),
  royal('Purple', Color(0xFF3E2A6B), Color(0xFFE6E0F3), Color(0xFF6A4BB0)),
  maroon('Maroon', Color(0xFF5C1A2B), Color(0xFFF3DDE2), Color(0xFFA3324D)),
  graphite('Graphite', Color(0xFF263238), Color(0xFFE1E6EA), Color(0xFF4A6572));

  const AppPalette(this.label, this.primary, this.container, this.accent, [this.place]);
  final String label;
  final Color primary;
  final Color container;
  final Color accent;
  final Place? place;

  /// The lighter end of a card in the brand colour. Red never runs into
  /// green: that would be brown halfway.
  Color get sheen => this == christmas ? const Color(0xFFBF3347) : Color.lerp(primary, accent, 0.7)!;

  static AppPalette fromName(String? name) =>
      AppPalette.values.firstWhere((p) => p.name == name, orElse: () => AppPalette.forest);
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

  /// Whether the picture of a place moves.
  final bool motion;

  const Appearance({this.palette = AppPalette.forest, this.textSize = TextSize.normal, this.motion = true});

  Appearance copyWith({AppPalette? palette, TextSize? textSize, bool? motion}) => Appearance(
        palette: palette ?? this.palette,
        textSize: textSize ?? this.textSize,
        motion: motion ?? this.motion,
      );
}

/// The look chosen in Settings, kept on this device.
class AppearanceNotifier extends StateNotifier<Appearance> {
  /// Starts with the look [saved] before the app opened, so it opens in its
  /// own colours; without one it is read now.
  AppearanceNotifier([Appearance? saved]) : super(saved ?? const Appearance()) {
    if (saved == null) _load();
  }

  Future<void> _load() async {
    final look = await load();
    if (!mounted) return;
    if (look.palette != state.palette || look.textSize != state.textSize || look.motion != state.motion) state = look;
  }

  static const _paletteKey = 'appearance.palette';
  static const _textKey = 'appearance.textSize';
  static const _motionKey = 'appearance.motion';

  static Future<Appearance> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return Appearance(
        palette: AppPalette.fromName(prefs.getString(_paletteKey)),
        textSize: TextSize.fromName(prefs.getString(_textKey)),
        motion: prefs.getBool(_motionKey) ?? true,
      );
    } catch (_) {
      return const Appearance();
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

  Future<void> setMotion(bool motion) async {
    state = state.copyWith(motion: motion);
    try {
      await (await SharedPreferences.getInstance()).setBool(_motionKey, motion);
    } catch (_) {}
  }
}

final appearanceProvider = StateNotifierProvider<AppearanceNotifier, Appearance>((ref) => AppearanceNotifier());

/// The place the chosen theme stands in, or null for a plain colour.
final placeProvider = Provider<Place?>((ref) => ref.watch(appearanceProvider.select((a) => a.palette.place)));
