import 'dart:io';

/// flutter_test выставляет FLUTTER_TEST: в тестах платформенных плагинов нет.
bool get isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');
