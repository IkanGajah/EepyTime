import 'package:eepy_time/controllers/timer_controller.dart';
import 'package:eepy_time/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('theme setting switches between dark and light mode', (
    WidgetTester tester,
  ) async {
    final _FakeThemeTimerController controller = _FakeThemeTimerController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(EepyTimeApp(controller: controller));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    final ThemeMode? initialThemeMode = tester
        .widget<MaterialApp>(find.byType(MaterialApp))
        .themeMode;

    await tester.tap(find.byKey(const Key('theme-mode-switch')));
    await tester.pumpAndSettle();

    final ThemeMode expectedThemeMode = initialThemeMode == ThemeMode.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      expectedThemeMode,
    );
    expect(
      Theme.of(tester.element(find.byKey(const Key('theme-mode-switch'))))
          .brightness,
      expectedThemeMode == ThemeMode.dark ? Brightness.dark : Brightness.light,
    );
  });
}

class _FakeThemeTimerController extends TimerController {
  bool _darkMode = true;

  @override
  Future<void> initialize() async {}

  @override
  bool get isDarkMode => _darkMode;

  @override
  Future<void> toggleDarkMode(bool enabled) async {
    _darkMode = enabled;
    notifyListeners();
  }
}
