import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/app_shell.dart';
import '../../music/data/music_source.dart';
import '../../music/player/player_controller.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';
import 'story_viewer.dart';

enum _Kind { story, post }

const storyColors = [
  '#242820',
  '#5B3DF5',
  '#E2554A',
  '#0F7FA8',
  '#B5C96A',
  '#C2407A',
];

class CreatePostScreen extends ConsumerStatefulWidget {
  const CreatePostScreen({super.key, this.startWithStory = false});
  final bool startWithStory;

  @override
  ConsumerState<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends ConsumerState<CreatePostScreen> {
  late _Kind _kind = widget.startWithStory ? _Kind.story : _Kind.post;
  PickedImage? _image;
  String _color = storyColors.first;
  Track? _track;
  final _text = TextEditingController();
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    // Propone la canción que está sonando.
    _track = ref.read(playerProvider).current;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _canPublish =>
      !_publishing &&
      (_image != null || _track != null || _text.text.trim().isNotEmpty);

  Future<void> _publish() async {
    final repo = ref.read(socialRepositoryProvider)!;
    setState(() => _publishing = true);
    try {
      final text = _text.text.trim().isEmpty ? null : _text.text.trim();
      if (_kind == _Kind.story) {
        await repo.createStory(
          image: _image?.bytes,
          imageExt: _image?.ext,
          backgroundColor: _image == null ? _color : null,
          text: text,
          track: _track,
        );
      } else {
        await repo.createPost(
          image: _image?.bytes,
          imageExt: _image?.ext,
          caption: text,
          track: _track,
        );
      }
      ref.read(socialActionsProvider).refreshAfterPublishing();
      if (!mounted) return;
      setState(() {
        _image = null;
        _text.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _kind == _Kind.story ? 'Historia publicada' : 'Publicación lista',
          ),
        ),
      );
      context.go('/social');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo publicar: $e')));
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isStory = _kind == _Kind.story;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Crear'),
        actions: const [TopActions(inMusic: false)],
      ),
      body: SocialGuard(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 180),
          children: [
            SegmentedButton<_Kind>(
              segments: const [
                ButtonSegment(
                  value: _Kind.story,
                  label: Text('Historia'),
                  icon: Icon(Icons.amp_stories_outlined),
                ),
                ButtonSegment(
                  value: _Kind.post,
                  label: Text('Publicación'),
                  icon: Icon(Icons.grid_on),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (v) => setState(() => _kind = v.first),
            ),
            const SizedBox(height: 16),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: AspectRatio(
                  aspectRatio: isStory ? 9 / 16 : 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(
                          color: isStory
                              ? parseHexColor(_color, scheme.surfaceContainer)
                              : scheme.surfaceContainer,
                        ),
                        if (_image != null)
                          Image.memory(_image!.bytes, fit: BoxFit.cover)
                        else if (!isStory && _track?.artworkUrl != null)
                          Image.network(_track!.artworkUrl!, fit: BoxFit.cover),
                        if (isStory && _text.text.trim().isNotEmpty)
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                _text.text,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  shadows: [
                                    Shadow(
                                      blurRadius: 8,
                                      color: Colors.black54,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (_track != null)
                          Positioned(
                            left: 16,
                            right: 16,
                            bottom: 20,
                            child: Center(
                              child: SongChip(_track!, onDark: true),
                            ),
                          ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: _image == null
                              ? IconButton.filledTonal(
                                  tooltip: 'Elegir foto',
                                  icon: const Icon(
                                    Icons.add_photo_alternate_outlined,
                                  ),
                                  onPressed: () async {
                                    final img = await pickImage();
                                    if (img == null) return;
                                    setState(() => _image = img);
                                  },
                                )
                              : IconButton.filledTonal(
                                  tooltip: 'Quitar foto',
                                  icon: const Icon(Icons.close),
                                  onPressed: () =>
                                      setState(() => _image = null),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (isStory && _image == null) ...[
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                children: [
                  for (final c in storyColors)
                    GestureDetector(
                      onTap: () => setState(() => _color = c),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: c == _color
                            ? scheme.primary
                            : Colors.transparent,
                        child: CircleAvatar(
                          radius: 13,
                          backgroundColor: parseHexColor(c, Colors.black),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _text,
              maxLines: 3,
              minLines: 1,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: isStory
                    ? 'Escribe algo (opcional)'
                    : 'Escribe una descripción',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.music_note),
              label: Text(
                _track == null ? 'Agregar canción' : 'Cambiar canción',
              ),
              onPressed: () async {
                final t = await pickTrack(context);
                if (t != null) setState(() => _track = t);
              },
            ),
            if (_track != null)
              TextButton(
                onPressed: () => setState(() => _track = null),
                child: const Text('Quitar canción'),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _canPublish ? _publish : null,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _publishing
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(isStory ? 'Compartir historia' : 'Publicar'),
            ),
          ],
        ),
      ),
    );
  }
}
