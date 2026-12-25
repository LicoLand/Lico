import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

List<String> nativeCommand(List<String> arguments, {String? dataHome}) {
  final prefix = [
    if (dataHome != null) ...['--data-home', dataHome],
    '--owner-pid',
    '$pid',
  ];
  expect(arguments.take(prefix.length), prefix);
  return arguments.sublist(prefix.length);
}
