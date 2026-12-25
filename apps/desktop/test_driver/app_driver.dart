import 'package:flutter_driver/driver_extension.dart';
import 'package:licoup/main.dart' as app;

/// Debug-only Flutter Driver entry point for live desktop walkthroughs.
///
/// Kept outside `lib/` so release builds never link `flutter_driver` and
/// `lib/` stays free of `dev_dependencies` imports. Launch via:
/// `flutter run -d macos -t test_driver/app_driver.dart`
void main(List<String> arguments) {
  enableFlutterDriverExtension();
  app.main(arguments);
}
