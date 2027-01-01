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

  /// The recorded file names.
  static Future<Set<String>> available() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return {
      for (final asset in manifest.listAssets())
        if (asset.startsWith('assets/audios/')) asset.split('/').last,
    };
  }

  @override
  Future<bool> speak(String sentence) async {
    VideoPlayerController? player;
    try {
      // The player cannot open Cyrillic asset names, so it gets a plain copy.
      final data = await rootBundle.load('assets/audios/$sentence');
      final folder = await getTemporaryDirectory();
      final file = File('${folder.path}/assistant_clip.m4a');
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      if (_stopped) return true;
      player = _player = VideoPlayerController.file(file);
      await player.initialize();
      await player.setPlaybackSpeed(1.1);
      final finished = _finished = Completer<void>();
      player.addListener(() {
        final value = player!.value;
        if ((value.isCompleted || value.hasError) && !finished.isCompleted) {
          finished.complete();
        }
      });
      if (_stopped) return true;
      await player.play();
      await finished.future.timeout(
        player.value.duration + const Duration(seconds: 3),
        onTimeout: () {},
      );
      return !player.value.hasError;
    } catch (_) {
      return false;
    } finally {
      _player = null;
      await player?.dispose();
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    final finished = _finished;
    if (finished != null && !finished.isCompleted) finished.complete();
    try {
      await _player?.pause();
    } catch (_) {
      // Already closed.
    }
  }
}
