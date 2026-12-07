import 'dart:convert';
import 'dart:io';

/// Скачивание текста по HTTP (локальная сеть, cleartext разрешён в манифесте).
Future<String> fetchText(String url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
    }
    return await response.transform(utf8.decoder).join();
  } finally {
    client.close();
  }
}
