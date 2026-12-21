import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../data/video_source.dart';

/// Просмотр видео упражнения с простыми контролами (play/pause, перемотка).
/// Возвращает true, если пользователь нажал «Удалить».
Future<bool> showVideoPlayerDialog(BuildContext context, Uint8List bytes,
    {bool allowDelete = false}) async {
  final deleted = await showDialog<bool>(
    context: context,
    builder: (_) => _VideoPlayerDialog(bytes: bytes, allowDelete: allowDelete),
  );
  return deleted == true;
}

class _VideoPlayerDialog extends StatefulWidget {
  const _VideoPlayerDialog({required this.bytes, required this.allowDelete});

  final Uint8List bytes;
  final bool allowDelete;

  @override
  State<_VideoPlayerDialog> createState() => _VideoPlayerDialogState();
}

class _VideoPlayerDialogState extends State<_VideoPlayerDialog> {
  VideoPlayerController? _controller;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final controller = await videoControllerForBytes(widget.bytes);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        await releaseVideoSource(controller);
        return;
      }
      setState(() {
        _controller = controller;
        _ready = true;
      });
      controller.play();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) {
      controller.dispose();
      releaseVideoSource(controller);
    }
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return AlertDialog(
      title: const Text('Видео'),
      content: SizedBox(
        width: 480,
        child: _error != null
            ? Text('Не удалось открыть видео: $_error')
            : !_ready || controller == null
                ? const SizedBox(
                    height: 120,
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AspectRatio(
                        aspectRatio: controller.value.aspectRatio == 0
                            ? 16 / 9
                            : controller.value.aspectRatio,
                        child: VideoPlayer(controller),
                      ),
                      ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: controller,
                        builder: (context, value, _) {
                          final duration = value.duration;
                          final position = value.position;
                          return Column(
                            children: [
                              Slider(
                                value: position.inMilliseconds
                                    .clamp(0, duration.inMilliseconds)
                                    .toDouble(),
                                max: duration.inMilliseconds == 0
                                    ? 1
                                    : duration.inMilliseconds.toDouble(),
                                onChanged: (v) => controller.seekTo(
                                    Duration(milliseconds: v.round())),
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    icon: Icon(value.isPlaying
                                        ? Icons.pause
                                        : Icons.play_arrow),
                                    onPressed: () => value.isPlaying
                                        ? controller.pause()
                                        : controller.play(),
                                  ),
                                  Text(
                                      '${_fmt(position)} / ${_fmt(duration)}'),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
      ),
      actions: [
        if (widget.allowDelete)
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}
