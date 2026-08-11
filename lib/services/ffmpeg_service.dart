import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';

/// Central place for every FFmpeg command the app runs.
/// Every method returns the output file path on success, or throws
/// an Exception with the FFmpeg log on failure.
class FFmpegService {
  /// Generates a fresh output path inside the app's temp directory.
  static Future<String> _newOutputPath(String extension) async {
    final dir = await getTemporaryDirectory();
    final name = 'edit_${DateTime.now().millisecondsSinceEpoch}.$extension';
    return '${dir.path}/$name';
  }

  static Future<String> _run(String command, String outputPath) async {
    final session = await FFmpegKit.execute(command);
    final returnCode = await session.getReturnCode();

    if (ReturnCode.isSuccess(returnCode)) {
      return outputPath;
    } else {
      final logs = await session.getAllLogsAsString();
      throw Exception('FFmpeg failed (rc=$returnCode):\n$logs');
    }
  }

  // ---------------------------------------------------------------------
  // 1. CUT / TRIM VIDEO
  // ---------------------------------------------------------------------
  /// Cuts [inputPath] between [start] and [end] (Duration from video start).
  /// Uses stream copy (fast, no re-encode) when possible.
  static Future<String> cutVideo({
    required String inputPath,
    required Duration start,
    required Duration end,
  }) async {
    final output = await _newOutputPath('mp4');
    final startSec = _formatDuration(start);
    final durationSec = (end - start).inMilliseconds / 1000.0;

    final cmd = '-i "$inputPath" -ss $startSec -t $durationSec '
        '-c:v copy -c:a copy "$output"';

    return _run(cmd, output);
  }

  // ---------------------------------------------------------------------
  // 2. MERGE / CONCATENATE MULTIPLE VIDEOS
  // ---------------------------------------------------------------------
  /// Merges a list of video paths, in order, into one file.
  /// Re-encodes to a common format so clips with different codecs/resolutions
  /// still concatenate correctly.
  static Future<String> mergeVideos(List<String> inputPaths) async {
    if (inputPaths.length < 2) {
      throw Exception('Need at least 2 videos to merge');
    }

    // Build a concat-demuxer list file (requires re-encode step first for
    // safety since source clips may differ in codec/resolution).
    final dir = await getTemporaryDirectory();
    final normalized = <String>[];

    // Step 1: normalize each clip to the same codec/resolution/fps.
    for (var i = 0; i < inputPaths.length; i++) {
      final normPath = '${dir.path}/norm_$i.mp4';
      final cmd = '-i "${inputPaths[i]}" '
          '-vf scale=1280:720,fps=30 '
          '-c:v libx264 -preset veryfast -crf 23 '
          '-c:a aac -b:a 128k '
          '"$normPath"';
      await _run(cmd, normPath);
      normalized.add(normPath);
    }

    // Step 2: write the concat list file.
    final listFile = File('${dir.path}/concat_list.txt');
    final buffer = StringBuffer();
    for (final path in normalized) {
      buffer.writeln("file '$path'");
    }
    await listFile.writeAsString(buffer.toString());

    // Step 3: concatenate.
    final output = await _newOutputPath('mp4');
    final cmd = '-f concat -safe 0 -i "${listFile.path}" '
        '-c:v copy -c:a copy "$output"';

    return _run(cmd, output);
  }

  // ---------------------------------------------------------------------
  // 3. ADD TEXT OVERLAY
  // ---------------------------------------------------------------------
  /// Burns [text] onto the video using the drawtext filter.
  /// [fontSize] in px, [fontColor] as an FFmpeg color name/hex (e.g. "white").
  /// Position controlled via [x] / [y] expressions (FFmpeg drawtext syntax,
  /// defaults center the text horizontally near the bottom).
  static Future<String> addTextOverlay({
    required String inputPath,
    required String text,
    int fontSize = 48,
    String fontColor = 'white',
    String x = '(w-text_w)/2',
    String y = 'h-th-50',
    Duration? startTime,
    Duration? endTime,
  }) async {
    final output = await _newOutputPath('mp4');

    // Escape characters FFmpeg's drawtext filter treats specially.
    final escapedText = text
        .replaceAll('\\', '\\\\')
        .replaceAll(':', '\\:')
        .replaceAll("'", "\\'");

    var enableExpr = '';
    if (startTime != null && endTime != null) {
      enableExpr = ':enable=\'between(t,${startTime.inSeconds},${endTime.inSeconds})\'';
    }

    final drawtext = "drawtext=text='$escapedText':fontsize=$fontSize:"
        "fontcolor=$fontColor:x=$x:y=$y:"
        "box=1:boxcolor=black@0.4:boxborderw=10$enableExpr";

    final cmd = '-i "$inputPath" -vf "$drawtext" '
        '-c:a copy "$output"';

    return _run(cmd, output);
  }

  // ---------------------------------------------------------------------
  // 4. ADD BACKGROUND MUSIC
  // ---------------------------------------------------------------------
  /// Mixes [musicPath] into the video's audio track.
  /// If the video already has audio, both tracks are mixed together
  /// (music volume reduced by default so it doesn't drown speech).
  /// If [replaceOriginalAudio] is true, the original audio is dropped.
  static Future<String> addBackgroundMusic({
    required String inputVideoPath,
    required String musicPath,
    double musicVolume = 0.4,
    bool replaceOriginalAudio = false,
    bool loopMusicToFitVideo = true,
  }) async {
    final output = await _newOutputPath('mp4');

    final loopFlag = loopMusicToFitVideo ? '-stream_loop -1' : '';

    String cmd;
    if (replaceOriginalAudio) {
      cmd = '-i "$inputVideoPath" $loopFlag -i "$musicPath" '
          '-map 0:v -map 1:a -c:v copy -shortest "$output"';
    } else {
      // Mix original audio + music together.
      cmd = '-i "$inputVideoPath" $loopFlag -i "$musicPath" '
          '-filter_complex '
          '"[1:a]volume=$musicVolume[music];[0:a][music]amix=inputs=2:duration=first:dropout_transition=2[aout]" '
          '-map 0:v -map "[aout]" -c:v copy -shortest "$output"';
    }

    return _run(cmd, output);
  }

  // ---------------------------------------------------------------------
  // 5. REMOVE SOUND (MUTE)
  // ---------------------------------------------------------------------
  static Future<String> removeAudio(String inputPath) async {
    final output = await _newOutputPath('mp4');
    final cmd = '-i "$inputPath" -c:v copy -an "$output"';
    return _run(cmd, output);
  }

  // ---------------------------------------------------------------------
  // 6. FILTERS
  // ---------------------------------------------------------------------
  static Future<String> applyFilter({
    required String inputPath,
    required VideoFilter filter,
  }) async {
    final output = await _newOutputPath('mp4');
    final cmd = '-i "$inputPath" -vf "${filter.ffmpegExpression}" '
        '-c:a copy "$output"';
    return _run(cmd, output);
  }

  static String _formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    final ms = (d.inMilliseconds % 1000).toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }
}

/// Preset filters. Add more by extending this enum.
enum VideoFilter {
  none,
  grayscale,
  sepia,
  vintage,
  brightness,
  contrast,
  vignette,
  blur,
}

extension VideoFilterExpression on VideoFilter {
  String get label {
    switch (this) {
      case VideoFilter.none:
        return 'None';
      case VideoFilter.grayscale:
        return 'Grayscale';
      case VideoFilter.sepia:
        return 'Sepia';
      case VideoFilter.vintage:
        return 'Vintage';
      case VideoFilter.brightness:
        return 'Bright';
      case VideoFilter.contrast:
        return 'High Contrast';
      case VideoFilter.vignette:
        return 'Vignette';
      case VideoFilter.blur:
        return 'Blur';
    }
  }

  /// The actual FFmpeg -vf filter expression for each preset.
  String get ffmpegExpression {
    switch (this) {
      case VideoFilter.none:
        return 'null';
      case VideoFilter.grayscale:
        return 'hue=s=0';
      case VideoFilter.sepia:
        return 'colorchannelmixer=.393:.769:.189:0:.349:.686:.168:0:.272:.534:.131';
      case VideoFilter.vintage:
        return 'curves=vintage,vignette';
      case VideoFilter.brightness:
        return 'eq=brightness=0.15:saturation=1.2';
      case VideoFilter.contrast:
        return 'eq=contrast=1.4';
      case VideoFilter.vignette:
        return 'vignette=PI/4';
      case VideoFilter.blur:
        return 'boxblur=5:1';
    }
  }
}
