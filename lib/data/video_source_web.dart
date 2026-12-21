import 'dart:js_interop';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';
import 'package:web/web.dart' as web;

final Map<VideoPlayerController, String> _urls = {};

/// Видео из байтов БД: blob-URL для веб-плеера.
Future<VideoPlayerController> videoControllerForBytes(Uint8List bytes) async {
  final blob = web.Blob([bytes.toJS].toJS);
  final url = web.URL.createObjectURL(blob);
  final controller = VideoPlayerController.networkUrl(Uri.parse(url));
  _urls[controller] = url;
  return controller;
}

Future<void> releaseVideoSource(VideoPlayerController controller) async {
  final url = _urls.remove(controller);
  if (url != null) web.URL.revokeObjectURL(url);
}
