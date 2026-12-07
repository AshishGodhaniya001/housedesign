import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:royalnest_planner/services/theme_controller.dart';

void main() {
  testWidgets('theme toggle rebuilds MaterialApp with new mode', (
    WidgetTester tester,
  ) async {
    final controller = ThemeController(ThemeMode.dark);

    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeController>.value(
        value: controller,
        child: Consumer<ThemeController>(
          builder: (context, theme, _) => MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: Colors.blue,
                brightness: Brightness.light,
              ),
            ),
            darkTheme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: Colors.blue,
                brightness: Brightness.dark,
              ),
            ),
            themeMode: theme.mode,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    context.read<ThemeController>().toggle(),
                child: const Text('Toggle'),
              ),
            ),
          ),
        ),
      ),
    );

    final scaffoldFinder = find.byType(TextButton);
    expect(Theme.of(tester.element(scaffoldFinder)).brightness, Brightness.dark);

    await tester.tap(find.text('Toggle'));
    await tester.pumpAndSettle();

    expect(Theme.of(tester.element(scaffoldFinder)).brightness, Brightness.light);
    expect(controller.mode, ThemeMode.system);
  });
}
