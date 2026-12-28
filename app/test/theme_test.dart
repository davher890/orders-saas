import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/shared/theme.dart';
import 'package:orders_app/shared/widgets.dart';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  const plain = {
    'paper': AppColors.paper,
    'background': AppColors.background,
    'selected': AppColors.selected,
  };
  const tints = {
    'infoSoft': AppColors.infoSoft,
    'waitingSoft': AppColors.waitingSoft,
    'successSoft': AppColors.successSoft,
    'dangerSoft': AppColors.dangerSoft,
  };

  void expectContrast(
    String name,
    Color color,
    Map<String, Color> backgrounds,
    double least,
  ) {
    for (final MapEntry(key: on, value: background) in backgrounds.entries) {
      expect(
        _contrast(color, background),
        greaterThanOrEqualTo(least),
        reason: '$name on $on',
      );
    }
  }

  test('text can be read in direct sunlight', () {
    expectContrast('ink', AppColors.ink, {...plain, ...tints}, 7);
    expectContrast('inkSoft', AppColors.inkSoft, {...plain, ...tints}, 7);
    expectContrast('accent', AppColors.accent, plain, 7);
    for (final tone in Tone.values) {
      expectContrast(tone.name, tone.strong, {...plain, 'its': tone.soft}, 7);
    }
    // The notices of a table that is still to be confirmed.
    expectContrast('info', AppColors.info, {
      'waitingSoft': AppColors.waitingSoft,
    }, 7);
    expectContrast('paper', AppColors.paper, {
      'ink': AppColors.ink,
      'accent': AppColors.accent,
      'danger': AppColors.danger,
    }, 7);
    expectContrast('gold', AppColors.gold, {'ink': AppColors.ink}, 7);
  });

  test('borders of controls and the focus are visible on their own', () {
    expectContrast('outline', AppColors.outline, {...plain, ...tints}, 3);
    expectContrast('accent', AppColors.accent, {...plain, ...tints}, 3);
    expectContrast('gold', AppColors.gold, {'danger': AppColors.danger}, 3);
    expectContrast('waitingBright', AppColors.waitingBright, {
      ...plain,
      'ink': AppColors.ink,
      'waitingSoft': AppColors.waitingSoft,
    }, 3);
  });
}
