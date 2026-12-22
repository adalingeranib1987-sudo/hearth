import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/core/theme/hearth_theme.dart';
import 'package:hearth/core/theme/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _relativeLuminance(Color color) {
  double linear(double channel) {
    return channel <= 0.03928
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * linear(color.r) +
      0.7152 * linear(color.g) +
      0.0722 * linear(color.b);
}

double _contrastRatio(Color a, Color b) {
  final l1 = _relativeLuminance(a);
  final l2 = _relativeLuminance(b);
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HearthTheme tokens', () {
    test('light theme matches design system hex values exactly', () {
      const c = HearthColors.light;
      expect(c.bgCanvas, const Color(0xFFFAF9F7));
      expect(c.bgSurface, const Color(0xFFFFFFFF));
      expect(c.accentPrimary, const Color(0xFFB2462E));
      expect(c.statusLive, const Color(0xFF246A56));
    });

    test('dark theme matches design system hex values exactly', () {
      const c = HearthColors.dark;
      expect(c.bgCanvas, const Color(0xFF131210));
      expect(c.bgSurface, const Color(0xFF1C1A18));
      expect(c.accentPrimary, const Color(0xFFDA6C52));
      expect(c.statusLive, const Color(0xFF48A88D));
    });

    test('primary text and CTA colors meet WCAG AA contrast', () {
      expect(
        _contrastRatio(
          HearthColors.light.textPrimary,
          HearthColors.light.bgCanvas,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          Colors.white,
          HearthColors.light.accentPrimary,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          HearthColors.dark.textPrimary,
          HearthColors.dark.bgCanvas,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          HearthColors.dark.textSecondary,
          HearthColors.dark.bgSurface,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });
  });

  group('ThemeModeController persistence', () {
    test('serializes and parses theme modes safely', () {
      expect(parseThemeMode('dark'), ThemeMode.dark);
      expect(parseThemeMode('light'), ThemeMode.light);
      expect(parseThemeMode('system'), ThemeMode.system);
      expect(parseThemeMode(null), ThemeMode.system);
      expect(serializeThemeMode(ThemeMode.dark), 'dark');
    });

    test('persists selected theme mode in SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(themeModeProvider.notifier).setThemeMode(
            ThemeMode.dark,
          );
      expect(container.read(themeModeProvider), ThemeMode.dark);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('hearth_theme_mode'), 'dark');
    });
  });
}
