import 'dart:ui' show Color;

import '../../core/settings/models/appearance_preferences.dart';
import '../../core/settings/models/custom_theme_style.dart';
import 'app_palette.dart';

CustomThemeStyle? resolveThemeStyle(AppearancePreferences preferences) =>
    switch (preferences.themeSelection) {
      AppThemeSelection.defaultTheme => null,
      AppThemeSelection.custom => preferences.customTheme,
    };

CustomThemeStyle exportThemeStyle(AppearancePreferences preferences) =>
    resolveThemeStyle(preferences) ??
    CustomThemeStyle(
      light: AppPalette.light.toSemanticColors(),
      dark: AppPalette.dark.toSemanticColors(),
    );

enum PosterPalette {
  jade('松石', 0xFF007568, 0xFF56DCC2),
  iris('鸢尾', 0xFF6843BE, 0xFFBDA3FF),
  rose('蔷薇', 0xFFB12E60, 0xFFFF90BB),
  amber('琥珀', 0xFF96500C, 0xFFFFBC63),
  ocean('深海', 0xFF126491, 0xFF70CDF7);

  const PosterPalette(this.label, this.light, this.dark);
  final String label;
  final int light;
  final int dark;

  CustomThemeStyle get style => CustomThemeStyle(
    light: _colors(AppPalette.light, light, false),
    dark: _colors(AppPalette.dark, dark, true),
  );

  Map<String, int> _colors(AppPalette base, int value, bool night) {
    final accent = Color(value);
    final roles = base.toSemanticColors();
    return {
      ...roles,
      for (final role in ['bg', 's1', 's2', 's3', 'pop', 'raise'])
        role: Color.lerp(
          Color(roles[role]!),
          accent,
          night ? .055 : .035,
        )!.toARGB32(),
      'accent': value,
      'accentHover': Color.lerp(
        accent,
        Color(night ? 0xFFFFFFFF : 0xFF000000),
        .12,
      )!.toARGB32(),
      'onAccent': night ? 0xFF101318 : 0xFFFFFFFF,
      'ink': value,
      'wash': accent.withValues(alpha: night ? .18 : .11).toARGB32(),
    };
  }
}
