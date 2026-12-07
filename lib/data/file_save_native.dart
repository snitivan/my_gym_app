import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Сохраняет файл в общедоступную папку загрузок (или документы) и возвращает путь.
Future<String> saveBytes(List<int> bytes, String filename) async {
  Directory dir;
  try {
    dir = await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
  } catch (_) {
    dir = await getApplicationDocumentsDirectory();
  }
  final file = File('${dir.path}${Platform.pathSeparator}$filename');
  await file.writeAsBytes(bytes);
  return file.path;
}
