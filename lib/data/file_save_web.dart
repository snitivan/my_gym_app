import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Скачивание файла в браузере.
Future<String> saveBytes(List<int> bytes, String filename) async {
  final blob = web.Blob([Uint8List.fromList(bytes).toJS].toJS);
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = filename;
  anchor.click();
  web.URL.revokeObjectURL(url);
  return filename;
}
