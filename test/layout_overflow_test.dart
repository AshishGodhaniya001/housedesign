import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:royalnest_planner/main.dart';
import 'package:royalnest_planner/services/theme_controller.dart';

void main() {
  for (final size in [const Size(320, 568), const Size(360, 800), const Size(412, 915)]) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('no overflow at ${size.width.toInt()}x${size.height.toInt()} ($mode)',
          (WidgetTester tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({});
        final controller = ThemeController(mode);

        await tester.pumpWidget(MyApp(themeController: controller));
        await tester.pump(const Duration(milliseconds: 3400));
        await tester.pump(const Duration(milliseconds: 800));

        const tabs = ['Home', 'Designs', 'AI', 'Profile'];
        for (var tab = 0; tab < tabs.length; tab++) {
          if (tab > 0) {
            await tester.tap(find.text(tabs[tab]));
            await tester.pump(const Duration(milliseconds: 250));
          }
          final custom = find.byType(CustomScrollView);
          final list = find.byType(ListView);
          for (var i = 0; i < 6; i++) {
            if (custom.hitTestable().evaluate().isNotEmpty) {
              await tester.drag(
                custom.hitTestable().first,
                const Offset(0, -300),
                warnIfMissed: false,
              );
            } else if (list.hitTestable().evaluate().isNotEmpty) {
              await tester.drag(
                list.hitTestable().first,
                const Offset(0, -300),
                warnIfMissed: false,
              );
            }
            await tester.pump(const Duration(milliseconds: 100));
            expect(tester.takeException(), isNull,
                reason: 'overflow tab=${tabs[tab]} scroll=$i (${size.width}x${size.height}) ($mode)');
          }
        }
      });
    }
  }
}
