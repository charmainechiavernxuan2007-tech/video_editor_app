import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/ffmpeg_service.dart';
import 'editor_screen.dart';

class MergeScreen extends StatefulWidget {
  const MergeScreen({super.key});

  @override
  State<MergeScreen> createState() => _MergeScreenState();
}

class _MergeScreenState extends State<MergeScreen> {
  final ImagePicker _picker = ImagePicker();
  final List<String> _clips = [];
  bool _busy = false;

  Future<void> _addClip() async {
    final video = await _picker.pickVideo(source: ImageSource.gallery);
    if (video != null) {
      setState(() => _clips.add(video.path));
    }
  }

  Future<void> _merge() async {
    if (_clips.length < 2) return;
    setState(() => _busy = true);
    try {
      final merged = await FFmpegService.mergeVideos(_clips);
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => EditorScreen(videoPath: merged)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Merge failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Merge videos')),
      body: Column(
        children: [
          Expanded(
            child: _clips.isEmpty
                ? const Center(child: Text('Add 2 or more clips, in order'))
                : ReorderableListView.builder(
                    itemCount: _clips.length,
                    onReorder: (oldIndex, newIndex) {
                      setState(() {
                        if (newIndex > oldIndex) newIndex -= 1;
                        final item = _clips.removeAt(oldIndex);
                        _clips.insert(newIndex, item);
                      });
                    },
                    itemBuilder: (context, index) {
                      final path = _clips[index];
                      return ListTile(
                        key: ValueKey(path),
                        leading: CircleAvatar(child: Text('${index + 1}')),
                        title: Text(path.split('/').last, overflow: TextOverflow.ellipsis),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => setState(() => _clips.removeAt(index)),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _addClip,
                    icon: const Icon(Icons.add),
                    label: const Text('Add clip'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: (_busy || _clips.length < 2) ? null : _merge,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.merge_type),
                    label: const Text('Merge'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
