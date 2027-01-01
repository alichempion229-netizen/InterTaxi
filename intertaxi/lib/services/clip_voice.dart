import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import 'assistant_voice.dart';

/// Speaks with the recorded Tajik clips: each "sentence" is a file name in
/// `assets/audios/`.
class ClipAssistantVoice implements AssistantVoice {
  VideoPlayerController? _player;
  Completer<void>? _finished;
  bool _stopped = false;

  /// The clips to come; the next one is opened while one plays, so there is no
  /// gap between them.
  List<String> _queue = const [];
  int _position = 0;
  Future<VideoPlayerController?>? _next;

  /// The recorded file names.
  static Future<Set<String>> available() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return {
      for (final asset in manifest.listAssets())
        if (asset.startsWith('assets/audios/')) asset.split('/').last,
    };
  }

  /// Opens the first of [clips] before it is needed.
  void queue(List<String> clips) {
    _queue = clips;
    _position = 0;
    if (clips.isNotEmpty) _next = _open(clips.first);
  }

  Future<VideoPlayerController?> _open(String clip) async {
    VideoPlayerController? player;
    try {
      // The player cannot open Cyrillic asset names, so it gets a plain copy.
      final data = await rootBundle.load('assets/audios/$clip');
      final folder = await getTemporaryDirectory();
      final file = File('${folder.path}/assistant_${clip.hashCode}.m4a');
      if (!await file.exists() || await file.length() != data.lengthInBytes) {
        await file.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
      player = VideoPlayerController.file(file);
      await player.initialize();
      await player.setPlaybackSpeed(1.1);
      return player;
    } catch (_) {
      await player?.dispose();
      return null;
    }
  }

  @override
  Future<bool> speak(String sentence, {VoidCallback? onStart}) async {
    final queued = _position < _queue.length && _queue[_position] == sentence;
    final opening = queued && _next != null ? _next! : _open(sentence);
    _next = null;
    final player = await opening;
    if (player == null) return false;
    try {
      if (_stopped) return true;
      _player = player;
      final finished = _finished = Completer<void>();
      var started = false;
      player.addListener(() {
        final value = player.value;
        // Only a position that moves means there is sound.
        if (!started && value.isPlaying && value.position > Duration.zero) {
          started = true;
          onStart?.call();
        }
        if ((value.isCompleted || value.hasError) && !finished.isCompleted) {
          finished.complete();
        }
      });
      await player.play();
      if (queued && ++_position < _queue.length) {
        _next = _open(_queue[_position]);
      }
      await finished.future.timeout(
        player.value.duration + const Duration(seconds: 3),
        onTimeout: () {},
      );
      return !player.value.hasError;
    } catch (_) {
      return false;
    } finally {
      _player = null;
      await player.dispose();
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    final finished = _finished;
    if (finished != null && !finished.isCompleted) finished.complete();
    final next = _next;
    _next = null;
    unawaited(next?.then((player) => player?.dispose()));
    try {
      await _player?.pause();
    } catch (_) {
      // Already closed.
    }
  }
}
