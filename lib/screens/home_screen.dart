import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'editor_screen.dart';
import 'merge_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ImagePicker _picker = ImagePicker();
  bool _busy = false;

  Future<void> _ensurePermissions() async {
    await [
      Permission.camera,
      Permission.microphone,
      Permission.photos,
      Permission.videos,
      Permission.storage,
    ].request();
  }

  Future<void> _pickSingleVideo() async {
    await _ensurePermissions();
    setState(() => _busy = true);
    final video = await _picker.pickVideo(source: ImageSource.gallery);
    setState(() => _busy = false);
    if (video != null && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => EditorScreen(videoPath: video.path)),
      );
    }
  }

  void _goToMergeScreen() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const MergeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Video Editor')),
      body: Center(
        child: _busy
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.movie_creation_outlined, size: 96, color: Colors.white38),
                    const SizedBox(height: 24),
                    const Text(
                      'Edit videos locally with FFmpeg',
                      style: TextStyle(fontSize: 18, color: Colors.white70),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    FilledButton.icon(
                      onPressed: _pickSingleVideo,
                      icon: const Icon(Icons.video_library),
                      label: const Text('Pick a video to edit'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _goToMergeScreen,
                      icon: const Icon(Icons.merge_type),
                      label: const Text('Merge multiple videos'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
