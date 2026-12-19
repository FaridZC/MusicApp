import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/messenger.dart';
import '../../../core/theme/appearance_controller.dart';
import '../../../core/theme/theme_controller.dart';
import '../../music/data/music_source.dart';
import '../../music/player/player_controller.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';
import 'story_layers.dart';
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
  const CreatePostScreen({
    super.key,
    this.startWithStory = false,
    this.initialImage,
  });
  final bool startWithStory;

  /// Imagen ya lista (p. ej. la tarjeta de una letra para compartir).
  final PickedImage? initialImage;

  @override
  ConsumerState<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends ConsumerState<CreatePostScreen> {
  late _Kind _kind = widget.startWithStory ? _Kind.story : _Kind.post;
  late PickedImage? _image = widget.initialImage;
  String _color = storyColors.first;
  Track? _track;
  final _caption = TextEditingController();
  List<StoryLayer> _layers = [];
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    // Propone la canción que está sonando, con su sticker.
    final now = ref.read(playerProvider).current;
    if (now != null) _setTrack(now);
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _setTrack(Track? t) {
    _track = t;
    final i = _layers.indexWhere((l) => l.isSong);
    if (t == null) {
      if (i != -1) _layers = [..._layers]..removeAt(i);
    } else if (i == -1) {
      _layers = [..._layers, const StoryLayer(type: 'song', y: 0.78)];
    }
  }

  Future<void> _addText([int? index]) async {
    final edited = await editTextLayer(
      context,
      index == null ? null : _layers[index],
    );
    if (!mounted) return;
    setState(() {
      if (index == null) {
        if (edited != null) _layers = [..._layers, edited];
      } else if (edited == null) {
        _layers = [..._layers]..removeAt(index);
      } else {
        _layers = [..._layers]..[index] = edited;
      }
    });
  }

  Future<void> _pickSong() async {
    final t = await pickTrack(context);
    if (t != null) setState(() => _setTrack(t));
  }

  void _tapLayer(int i) {
    final l = _layers[i];
    if (l.isSong) {
      // Cambia el estilo del sticker: tarjeta → mini → solo portada.
      setState(
        () =>
            _layers = [..._layers]..[i] = l.copyWith(style: (l.style + 1) % 3),
      );
    } else {
      _addText(i);
    }
  }

  bool get _canPublish =>
      !_publishing &&
      (_image != null ||
          _track != null ||
          _layers.isNotEmpty ||
          _caption.text.trim().isNotEmpty);

  Future<void> _publish() async {
    final repo = ref.read(socialRepositoryProvider)!;
    setState(() => _publishing = true);
    try {
      final caption = _caption.text.trim();
      if (_kind == _Kind.story) {
        await repo.createStory(
          image: _image?.bytes,
          imageExt: _image?.ext,
          backgroundColor: _image == null ? _color : null,
          track: _track,
          overlays: _layers,
        );
      } else {
        await repo.createPost(
          image: _image?.bytes,
          imageExt: _image?.ext,
          caption: caption.isEmpty ? null : caption,
          track: _track,
          overlays: _layers,
        );
      }
      ref.read(socialActionsProvider).refreshAfterPublishing();
      if (!mounted) return;
      setState(() {
        _image = null;
        _layers = [];
        _caption.clear();
        _setTrack(null);
      });
      showAppMessage(
        _kind == _Kind.story ? 'Historia publicada' : 'Publicación lista',
      );
      context.go('/social');
    } catch (e) {
      showAppMessage('No se pudo publicar: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isStory = _kind == _Kind.story;

    Widget tool(IconData icon, String tip, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: IconButton.filledTonal(
        tooltip: tip,
        style: IconButton.styleFrom(
          backgroundColor: Colors.black45,
          foregroundColor: Colors.white,
        ),
        icon: Icon(icon),
        onPressed: onTap,
      ),
    );

    // Editor a pantalla completa, siempre oscuro (como el de Instagram),
    // con los colores de la paleta elegida.
    final palette = ref.watch(appearanceProvider).neonOn
        ? ref.watch(neonPaletteProvider)
        : ref.watch(themeControllerProvider);
    return Theme(
      data: palette.toTheme(Brightness.dark, pureBlack: true),
      child: PopScope(
        canPop: !_dirty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: Builder(builder: (context) => _editor(context, isStory, tool)),
      ),
    );
  }

  /// Hay algo sin publicar.
  bool get _dirty =>
      _image != null ||
      _layers.any((l) => !l.isSong) ||
      _caption.text.isNotEmpty;

  Future<void> _close() async {
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('¿Descartar?'),
          content: const Text('Se perderá lo que preparaste.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Seguir editando'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Descartar'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
      setState(() {
        _image = null;
        _layers = [..._layers.where((l) => l.isSong)];
        _caption.clear();
      });
    }
    if (!mounted) return;
    context.canPop() ? context.pop() : context.go('/social');
  }

  Widget _editor(
    BuildContext context,
    bool isStory,
    Widget Function(IconData, String, VoidCallback) tool,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Cerrar',
          icon: const Icon(Icons.close_rounded),
          onPressed: _close,
        ),
        title: Text(isStory ? 'Nueva historia' : 'Nueva publicación'),
      ),
      body: SocialGuard(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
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
                          color: isStory || _image != null
                              ? parseHexColor(_color, scheme.surfaceContainer)
                              : scheme.surfaceContainer,
                        ),
                        if (_image != null)
                          Image.memory(_image!.bytes, fit: BoxFit.cover)
                        else if (!isStory && _track?.artworkUrl != null)
                          Image.network(_track!.artworkUrl!, fit: BoxFit.cover),
                        LayersView(
                          layers: _layers,
                          track: _track,
                          onChanged: (i, l) =>
                              setState(() => _layers = [..._layers]..[i] = l),
                          onDelete: (i) => setState(() {
                            if (_layers[i].isSong) {
                              _track = null;
                            }
                            _layers = [..._layers]..removeAt(i);
                          }),
                          onTapLayer: _tapLayer,
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Column(
                            children: [
                              if (_image == null)
                                tool(
                                  Icons.add_photo_alternate_outlined,
                                  'Elegir foto',
                                  () async {
                                    final img = await pickImage();
                                    if (img != null) {
                                      setState(() => _image = img);
                                    }
                                  },
                                )
                              else
                                tool(
                                  Icons.hide_image_outlined,
                                  'Quitar foto',
                                  () => setState(() => _image = null),
                                ),
                              tool(
                                Icons.text_fields,
                                'Agregar texto',
                                _addText,
                              ),
                              tool(
                                Icons.music_note,
                                _track == null
                                    ? 'Agregar canción'
                                    : 'Cambiar canción',
                                _pickSong,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Arrastra para mover · pellizca para agrandar o girar · '
              'suéltalo en el basurero para quitarlo · toca la canción '
              'para cambiar su estilo',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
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
            if (!isStory) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _caption,
                maxLines: 3,
                minLines: 1,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Escribe una descripción',
                ),
              ),
            ],
            if (_track != null)
              TextButton.icon(
                icon: const Icon(Icons.music_off_outlined),
                onPressed: () => setState(() => _setTrack(null)),
                label: Text('Quitar "${_track!.title}"'),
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
