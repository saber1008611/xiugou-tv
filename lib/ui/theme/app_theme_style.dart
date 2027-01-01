import '../../core/settings/models/appearance_preferences.dart';
import '../../core/settings/models/custom_theme_style.dart';
import 'app_palette.dart';

CustomThemeStyle? resolveThemeStyle(AppearancePreferences preferences) =>
    switch (preferences.themeSelection) {
      AppThemeSelection.defaultTheme => null,
      AppThemeSelection.custom => preferences.customTheme,
    };

CustomThemeStyle exportThemeStyle(AppearancePreferences preferences) =>
    resolveThemeStyle(preferences) ?? CustomThemeStyle(
      light: AppPalette.light.toSemanticColors(),
      dark: AppPalette.dark.toSemanticColors(),
    );
