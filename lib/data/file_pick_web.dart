import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Выбор JSON-файла в браузере и чтение его текста.
Future<String?> pickJsonFile() {
  final completer = Completer<String?>();
  final input = web.document.createElement('input') as web.HTMLInputElement
    ..type = 'file'
    ..accept = '.json,application/json';
  input.addEventListener(
      'change',
      ((web.Event event) {
        final files = input.files;
        if (files == null || files.length == 0) {
          if (!completer.isCompleted) completer.complete(null);
          return;
        }
        final reader = web.FileReader();
        reader.addEventListener(
            'load',
            ((web.Event _) {
              if (!completer.isCompleted) {
                completer.complete((reader.result as JSString).toDart);
              }
            }).toJS);
        reader.addEventListener(
            'error',
            ((web.Event _) {
              if (!completer.isCompleted) completer.complete(null);
            }).toJS);
        reader.readAsText(files.item(0)!);
      }).toJS);
  input.click();
  return completer.future;
}
