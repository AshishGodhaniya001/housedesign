import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:royalnest_planner/main.dart';
import 'package:royalnest_planner/services/theme_controller.dart';

void main() {
  testWidgets('toggling theme in the running app does not throw', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final controller = ThemeController(ThemeMode.dark);

    await tester.pumpWidget(MyApp(themeController: controller));
    await tester.pump(const Duration(milliseconds: 3400));
    await tester.pump(const Duration(milliseconds: 800));

    final toggle = find.byTooltip('Theme');
    expect(toggle, findsOneWidget);

    for (var i = 0; i < 3; i++) {
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final error = tester.takeException();
      expect(error, isNull,
          reason: 'Unexpected exception after theme toggle #$i');
    }

    await tester.pump(const Duration(milliseconds: 400));
    expect(
      controller.mode,
      ThemeMode.dark,
      reason: '3 toggles from dark: dark->system->light->dark',
    );
  });
}
