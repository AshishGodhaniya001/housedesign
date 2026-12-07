import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:royalnest_planner/main.dart';
import 'package:royalnest_planner/services/theme_controller.dart';

void main() {
  testWidgets('rapid repeated theme taps do not throw', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = ThemeController(ThemeMode.dark);

    await tester.pumpWidget(MyApp(themeController: controller));
    await tester.pump(const Duration(milliseconds: 3400));
    await tester.pump(const Duration(milliseconds: 800));

    final toggle = find.byTooltip('Theme');
    expect(toggle, findsOneWidget);

    // Slam many taps with minimal pumping between them.
    for (var i = 0; i < 8; i++) {
      await tester.tap(toggle, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 16));
      final error = tester.takeException();
      expect(error, isNull, reason: 'Unexpected exception after tap #$i');
    }

    await tester.pump(const Duration(milliseconds: 300));
    final error = tester.takeException();
    expect(error, isNull, reason: 'Unexpected exception after idle settle');
  });
}
