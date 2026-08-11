import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../services/ffmpeg_service.dart';

class EditorScreen extends StatefulWidget {
  final String videoPath;
  const EditorScreen({super.key, required this.videoPath});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late String _currentPath;
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  bool _busy = false;
  String _busyLabel = '';

  // Trim range, set once video duration is known.
  RangeValues? _trimRange;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _currentPath = widget.videoPath;
    _loadVideo(_currentPath);
  }

  Future<void> _loadVideo(String path) async {
    _chewieController?.dispose();
    await _videoController?.dispose();

    final controller = VideoPlayerController.file(File(path));
    await controller.initialize();

    setState(() {
      _videoController = controller;
      _duration = controller.value.duration;
      _trimRange = RangeValues(0, _duration.inMilliseconds.toDouble());
      _chewieController = ChewieController(
        videoPlayerController: controller,
        autoPlay: false,
        looping: false,
      );
      _currentPath = path;
    });
  }

  Future<void> _runOp(Future<String> Function() op, String label) async {
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      final result = await op();
      await _loadVideo(result);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$label failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cut() async {
    if (_trimRange == null) return;
    final start = Duration(milliseconds: _trimRange!.start.round());
    final end = Duration(milliseconds: _trimRange!.end.round());
    await _runOp(
      () => FFmpegService.cutVideo(inputPath: _currentPath, start: start, end: end),
      'Cutting video',
    );
  }

  Future<void> _removeAudio() async {
    await _runOp(
      () => FFmpegService.removeAudio(_currentPath),
      'Removing audio',
    );
  }

  Future<void> _addMusic() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio);
    if (result == null || result.files.single.path == null) return;
    final musicPath = result.files.single.path!;
    await _runOp(
      () => FFmpegService.addBackgroundMusic(
        inputVideoPath: _currentPath,
        musicPath: musicPath,
      ),
      'Adding music',
    );
  }

  Future<void> _addText() async {
    final textController = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add text overlay'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Enter caption text'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textController.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;

    await _runOp(
      () => FFmpegService.addTextOverlay(inputPath: _currentPath, text: text.trim()),
      'Adding text',
    );
  }

  Future<void> _pickFilter() async {
    final filter = await showModalBottomSheet<VideoFilter>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: VideoFilter.values.map((f) {
            return ListTile(
              title: Text(f.label),
              onTap: () => Navigator.pop(ctx, f),
            );
          }).toList(),
        ),
      ),
    );
    if (filter == null || filter == VideoFilter.none) return;

    await _runOp(
      () => FFmpegService.applyFilter(inputPath: _currentPath, filter: filter),
      'Applying filter',
    );
  }

  Future<void> _export() async {
    await Share.shareXFiles([XFile(_currentPath)], text: 'Edited with Video Editor');
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Editor'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.ios_share),
            tooltip: 'Export / Share',
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (_chewieController != null)
                  Chewie(controller: _chewieController!)
                else
                  const CircularProgressIndicator(),
                if (_busy)
                  Container(
                    color: Colors.black87,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 12),
                          Text(_busyLabel, style: const TextStyle(color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_trimRange != null && _duration.inMilliseconds > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                children: [
                  const Align(alignment: Alignment.centerLeft, child: Text('Trim range')),
                  RangeSlider(
                    values: _trimRange!,
                    min: 0,
                    max: _duration.inMilliseconds.toDouble(),
                    onChanged: (values) => setState(() => _trimRange = values),
                  ),
                ],
              ),
            ),
          _buildToolbar(),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    final tools = <_Tool>[
      _Tool(Icons.content_cut, 'Cut', _cut),
      _Tool(Icons.volume_off, 'Remove Sound', _removeAudio),
      _Tool(Icons.music_note, 'Add Music', _addMusic),
      _Tool(Icons.text_fields, 'Add Text', _addText),
      _Tool(Icons.auto_awesome, 'Filters', _pickFilter),
    ];

    return SafeArea(
      child: SizedBox(
        height: 96,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: tools.map((t) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: InkWell(
                onTap: _busy ? null : t.onTap,
                borderRadius: BorderRadius.circular(12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(t.icon, color: _busy ? Colors.white24 : Colors.white),
                    const SizedBox(height: 4),
                    Text(
                      t.label,
                      style: TextStyle(
                        fontSize: 11,
                        color: _busy ? Colors.white24 : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _Tool {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  _Tool(this.icon, this.label, this.onTap);
}
