import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

final Map<VideoPlayerController, File> _files = {};

/// Видео из байтов БД: временный файл для нативного плеера.
Future<VideoPlayerController> videoControllerForBytes(Uint8List bytes) async {
  final dir = await getTemporaryDirectory();
  final file = File(
      '${dir.path}${Platform.pathSeparator}gym_video_${DateTime.now().microsecondsSinceEpoch}.mp4');
  await file.writeAsBytes(bytes);
  final controller = VideoPlayerController.file(file);
  _files[controller] = file;
  return controller;
}

Future<void> releaseVideoSource(VideoPlayerController controller) async {
  final file = _files.remove(controller);
  if (file != null) {
    try {
      await file.delete();
    } catch (_) {}
  }
}
