import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/messenger.dart';
import '../../../shared/app_sheet.dart';
import '../../../shared/app_shell.dart';
import '../../music/data/download_repository.dart' show formatBytes;
import '../../music/data/music_source.dart';
import '../../music/player/player_controller.dart';
import '../../music/presentation/music_widgets.dart';
import '../data/chat_realtime.dart';
import '../data/notifications.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';
import '../../../shared/glass.dart';

/// Máximo por archivo en el chat (también lo limita Supabase).
const maxChatFileBytes = 10 * 1024 * 1024;

/// Emojis rápidos para reaccionar.
const quickReactions = ['❤️', '😂', '😮', '😢', '👍', '🔥'];

class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final convs = ref.watch(conversationsProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mensajes'),
        actions: [
          GlassIconButton(
            tooltip: 'Nuevo mensaje',
            icon: const Icon(Icons.edit_square),
            onPressed: () => context.push('/social/buscar'),
          ),
          const TopActions(inMusic: false),
        ],
      ),
      body: SocialGuard(
        child: RefreshIndicator(
          onRefresh: () async => ref
            ..invalidate(conversationsProvider)
            ..invalidate(unreadTotalProvider),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 180),
            children: switch (convs) {
              AsyncData(:final value) when value.isEmpty => [
                EmptyState(
                  icon: Icons.send_outlined,
                  text:
                      'Aún no tienes chats. Busca a alguien y toca '
                      '"Mensaje" en su perfil.',
                  action: FilledButton.tonal(
                    onPressed: () => context.push('/social/buscar'),
                    child: const Text('Buscar personas'),
                  ),
                ),
              ],
              AsyncData(:final value) => [
                for (final (i, c) in value.indexed)
                  StaggeredIn(
                    index: i.clamp(0, 8),
                    child: ListTile(
                      leading: UserAvatar(c.other, radius: 26),
                      title: Text(
                        c.other.name,
                        style: TextStyle(
                          fontWeight: c.unread > 0
                              ? FontWeight.w900
                              : FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        c.lastMessage ?? 'Nuevo chat',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: c.unread > 0
                            ? TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              )
                            : null,
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            timeAgo(c.lastMessageAt),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (c.unread > 0) ...[
                            const SizedBox(height: 4),
                            Badge(label: Text('${c.unread}')),
                          ],
                        ],
                      ),
                      onTap: () => context.push(
                        '/social/mensajes/${c.id}',
                        extra: c.other,
                      ),
                    ),
                  ),
              ],
              AsyncError(:final error) => [
                ErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(conversationsProvider),
                ),
              ],
              _ => [const SkeletonList(count: 5)],
            },
          ),
        ),
      ),
    );
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.conversationId, this.other});
  final String conversationId;
  final Profile? other;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController();
  final _recorder = AudioRecorder();
  Message? _replyTo;
  int _uploading = 0;
  bool _hasText = false;

  // Nota de voz.
  bool _recording = false;
  DateTime? _recordStart;
  Timer? _recordTicker;

  // Escuchar juntos.
  bool _hosting = false;
  bool _following = false;
  StreamSubscription<ListenState>? _listenSub;
  StreamSubscription<void>? _helloSub;
  Timer? _hostTicker;
  ListenState? _shared;

  Timer? _readLater;

  String get _conv => widget.conversationId;

  /// La otra persona. Si el chat se abrió desde un aviso, se busca en la
  /// lista de chats.
  Profile? get _other =>
      widget.other ??
      ref
          .read(conversationsProvider)
          .value
          ?.where((c) => c.id == _conv)
          .firstOrNull
          ?.other;
  ChatRealtime? get _rt => ref.read(chatRealtimeProvider(_conv));

  @override
  void initState() {
    super.initState();
    _scheduleRead();
  }

  @override
  void dispose() {
    _text.dispose();
    _recorder.dispose();
    _recordTicker?.cancel();
    _listenSub?.cancel();
    _helloSub?.cancel();
    _hostTicker?.cancel();
    _readLater?.cancel();
    super.dispose();
  }

  /// Marca el chat como leído (un momento después de ver mensajes nuevos).
  void _scheduleRead() {
    _readLater?.cancel();
    _readLater = Timer(const Duration(milliseconds: 600), () {
      if (mounted) ref.read(socialActionsProvider).markRead(_conv);
    });
  }

  // ───────── Enviar ─────────

  Future<void> _run(Future<void> Function() action, String what) async {
    try {
      await action();
    } catch (e) {
      showAppMessage('No se pudo enviar $what: ${friendlyError(e)}');
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    final reply = _replyTo;
    _text.clear();
    setState(() {
      _replyTo = null;
      _hasText = false;
    });
    _rt?.typing(false);
    await _run(
      () => ref
          .read(socialActionsProvider)
          .sendMessage(_conv, body: body, replyToId: reply?.id),
      'el mensaje',
    );
  }

  Future<void> _sendSong() async {
    final t = await pickTrack(context);
    if (t == null) return;
    final reply = _replyTo;
    setState(() => _replyTo = null);
    await _run(
      () => ref
          .read(socialActionsProvider)
          .sendMessage(
            _conv,
            kind: MessageKind.track,
            track: t,
            replyToId: reply?.id,
          ),
      'la canción',
    );
  }

  Future<void> _upload({
    required MessageKind kind,
    required Uint8List bytes,
    required String ext,
    String? name,
    int? durationMs,
  }) async {
    if (bytes.length > maxChatFileBytes) {
      showAppMessage(
        'El archivo pesa ${formatBytes(bytes.length)}. El máximo es 10 MB.',
      );
      return;
    }
    final reply = _replyTo;
    setState(() {
      _uploading++;
      _replyTo = null;
    });
    try {
      await ref
          .read(socialActionsProvider)
          .sendFile(
            _conv,
            kind: kind,
            bytes: bytes,
            ext: ext,
            fileName: name,
            durationMs: durationMs,
            replyToId: reply?.id,
          );
    } catch (e) {
      showAppMessage('No se pudo enviar: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _uploading--);
    }
  }

  Future<void> _sendPhoto(ImageSource source) async {
    final img = await pickImage(source: source);
    if (img == null) return;
    await _upload(kind: MessageKind.image, bytes: img.bytes, ext: img.ext);
  }

  Future<void> _sendFile() async {
    final files = await FilePicker.pickFiles();
    final f = files.firstOrNull;
    if (f == null) return;
    final size = f.lengthSync() ?? await f.length();
    if (size != null && size > maxChatFileBytes) {
      showAppMessage(
        '"${f.name}" pesa ${formatBytes(size)}. El máximo es 10 MB.',
      );
      return;
    }
    await _upload(
      kind: MessageKind.file,
      bytes: await f.readAsBytes(),
      ext: f.extension ?? 'bin',
      name: f.name,
    );
  }

  Future<void> _attach() async {
    final scheme = Theme.of(context).colorScheme;
    Widget option(IconData icon, String label, VoidCallback onTap) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          iconSize: 28,
          padding: const EdgeInsets.all(16),
          icon: Icon(icon),
          onPressed: () {
            Navigator.of(context, rootNavigator: true).pop();
            onTap();
          },
        ),
        const SizedBox(height: 6),
        Text(label),
      ],
    );
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: scheme.surfaceContainer,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Wrap(
            alignment: WrapAlignment.spaceAround,
            runSpacing: 16,
            spacing: 16,
            children: [
              option(
                Icons.photo_library_outlined,
                'Galería',
                () => _sendPhoto(ImageSource.gallery),
              ),
              option(
                Icons.photo_camera_outlined,
                'Cámara',
                () => _sendPhoto(ImageSource.camera),
              ),
              option(Icons.attach_file, 'Archivo', _sendFile),
              option(Icons.music_note, 'Canción', _sendSong),
              option(Icons.headphones, 'Escuchar juntos', _startListening),
            ],
          ),
        ),
      ),
    );
  }

  // ───────── Nota de voz ─────────

  Future<void> _startRecording() async {
    if (_recording) return;
    try {
      if (!await _recorder.hasPermission()) {
        showAppMessage('Permite el micrófono para enviar notas de voz.');
        return;
      }
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/nota_${DateTime.now().millisecondsSinceEpoch}.m4a';
      // AAC mono a 32 kbps: ~240 KB por minuto.
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 32000,
          sampleRate: 22050,
          numChannels: 1,
        ),
        path: path,
      );
      HapticFeedback.mediumImpact();
      setState(() {
        _recording = true;
        _recordStart = DateTime.now();
      });
      _recordTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        // Máximo 5 minutos.
        if (_elapsed > const Duration(minutes: 5)) _stopRecording(send: true);
      });
    } catch (e) {
      showAppMessage('No se pudo grabar: ${friendlyError(e)}');
    }
  }

  Duration get _elapsed => _recordStart == null
      ? Duration.zero
      : DateTime.now().difference(_recordStart!);

  Future<void> _stopRecording({required bool send}) async {
    if (!_recording) return;
    _recordTicker?.cancel();
    final length = _elapsed;
    setState(() => _recording = false);
    try {
      if (!send) {
        await _recorder.cancel();
        return;
      }
      final path = await _recorder.stop();
      if (path == null || length < const Duration(milliseconds: 800)) return;
      final file = File(path);
      final bytes = await file.readAsBytes();
      unawaited(file.delete().catchError((Object _) => file));
      await _upload(
        kind: MessageKind.voice,
        bytes: bytes,
        ext: 'm4a',
        durationMs: length.inMilliseconds,
      );
    } catch (e) {
      showAppMessage('No se pudo enviar la nota de voz: ${friendlyError(e)}');
    }
  }

  // ───────── Escuchar juntos ─────────

  /// Invita a la otra persona a escuchar lo mismo que suena en tu celular.
  Future<void> _startListening() async {
    final now = ref.read(playerProvider).current;
    if (now == null) {
      showAppMessage('Pon una canción primero y luego invita a escuchar.');
      return;
    }
    final rt = _rt;
    if (rt == null) return;
    setState(() {
      _hosting = true;
      _following = false;
    });
    await _listenSub?.cancel();
    _helloSub ??= rt.listenHellos.listen((_) => _broadcastState());
    _hostTicker?.cancel();
    _hostTicker = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _broadcastState(),
    );
    _broadcastState();
    await _run(
      () => ref
          .read(socialActionsProvider)
          .sendMessage(_conv, kind: MessageKind.listen, track: now),
      'la invitación',
    );
  }

  void _broadcastState() {
    final s = ref.read(playerProvider);
    final t = s.current;
    if (!_hosting || t == null) return;
    _rt?.sendListen(
      ListenState(
        track: t,
        position: s.position,
        playing: s.isPlaying,
        sentAt: DateTime.now(),
      ),
    );
  }

  /// Te unes a la música de la otra persona.
  Future<void> _join() async {
    final rt = _rt;
    if (rt == null) return;
    _hostTicker?.cancel();
    setState(() {
      _following = true;
      _hosting = false;
    });
    await _listenSub?.cancel();
    _listenSub = rt.listenUpdates.listen(_follow);
    rt.askListenState();
    showAppMessage(
      'Te uniste. Escucharás lo mismo mientras el chat esté abierto.',
    );
  }

  Future<void> _follow(ListenState s) async {
    if (!_following) return;
    setState(() => _shared = s);
    final player = ref.read(playerProvider.notifier);
    final state = ref.read(playerProvider);
    if (state.current != s.track) {
      await player.playTracks([s.track]);
      await player.seek(s.positionNow);
    } else if ((state.position - s.positionNow).abs() >
        const Duration(seconds: 3)) {
      await player.seek(s.positionNow);
    }
    if (ref.read(playerProvider).isPlaying != s.playing) {
      await player.togglePlay();
    }
  }

  void _stopListening() {
    _listenSub?.cancel();
    _listenSub = null;
    _hostTicker?.cancel();
    setState(() {
      _hosting = false;
      _following = false;
      _shared = null;
    });
  }

  // ───────── Acciones sobre un mensaje ─────────

  Future<void> _react(Message m, String? emoji) => ref
      .read(socialActionsProvider)
      .react(_conv, m.id, emoji)
      .catchError((Object e) {
        showAppMessage('No se pudo reaccionar: ${friendlyError(e)}');
      });

  void _toggleHeart(Message m, String? current) {
    HapticFeedback.lightImpact();
    _react(m, current == '❤️' ? null : '❤️');
  }

  Future<void> _messageMenu(Message m, bool mine, String? myReaction) async {
    HapticFeedback.mediumImpact();
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (final e in quickReactions)
                    InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () {
                        Navigator.of(sheet).pop();
                        _react(m, myReaction == e ? null : e);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: myReaction == e
                              ? Theme.of(context).colorScheme.primaryContainer
                              : null,
                        ),
                        child: Text(e, style: const TextStyle(fontSize: 28)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (!m.deleted)
              ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('Responder'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  setState(() => _replyTo = m);
                },
              ),
            if (m.body != null && !m.deleted)
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Copiar'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  Clipboard.setData(ClipboardData(text: m.body!));
                  showAppMessage('Copiado');
                },
              ),
            if (m.track != null)
              ListTile(
                leading: const Icon(Icons.play_arrow_rounded),
                title: const Text('Reproducir'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  ref.read(playerProvider.notifier).playTrack(m.track!);
                },
              ),
            if (mine && !m.deleted)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Eliminar para todos'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  ref
                      .read(socialActionsProvider)
                      .deleteMessage(m)
                      .catchError(
                        (Object e) => showAppMessage(
                          'No se pudo eliminar: ${friendlyError(e)}',
                        ),
                      );
                },
              ),
          ],
        ),
      ),
    );
  }

  void _openInfo() => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => ChatInfoScreen(conversationId: _conv, other: _other),
    ),
  );

  // ───────── Vista ─────────

  @override
  Widget build(BuildContext context) {
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    final messages = ref.watch(messagesProvider(_conv));
    final reactions = ref.watch(reactionsProvider(_conv)).value ?? const {};
    final otherReadAt = ref.watch(otherReadAtProvider(_conv)).value;
    final rt = ref.watch(chatRealtimeProvider(_conv));
    if (widget.other == null) ref.watch(conversationsProvider);
    final other = _other;
    final scheme = Theme.of(context).colorScheme;

    // Al llegar mensajes nuevos de la otra persona, se marcan como leídos.
    ref.listen(messagesProvider(_conv), (prev, next) {
      final last = next.value?.lastOrNull;
      if (last != null && last.senderId != myId) _scheduleRead();
    });
    // Si eres quien comparte, avisa cada cambio de canción o pausa.
    ref.listen(
      playerProvider.select((s) => (s.current, s.isPlaying)),
      (_, _) => _broadcastState(),
    );

    final list = messages.value ?? const <Message>[];
    final byId = {for (final m in list) m.id: m};
    final myLast = list.lastWhere(
      (m) => m.senderId == myId,
      orElse: () => Message(id: '', senderId: '', createdAt: DateTime(2000)),
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        titleTextStyle: Theme.of(context).textTheme.titleMedium,
        title: other == null
            ? const Text('Chat')
            : InkWell(
                onTap: _openInfo,
                child: Row(
                  children: [
                    UserAvatar(other, radius: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            other.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          _Status(rt: rt, other: other),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        actions: [
          // "Escuchar juntos" ya está en el botón +; aquí va la info del
          // chat (fotos, audios y archivos enviados), como en WhatsApp.
          GlassIconButton(
            tooltip: 'Info del chat',
            icon: const Icon(Icons.more_vert),
            onPressed: _openInfo,
          ),
        ],
      ),
      body: SocialGuard(
        child: Column(
          children: [
            if (_uploading > 0) const LinearProgressIndicator(minHeight: 2),
            if (_hosting || _following)
              _ListenBanner(
                hosting: _hosting,
                track: _hosting
                    ? ref.watch(playerProvider.select((s) => s.current))
                    : _shared?.track,
                onStop: _stopListening,
              ),
            Expanded(
              child: switch (messages) {
                AsyncData() when list.isEmpty => EmptyState(
                  icon: Icons.waving_hand_outlined,
                  text: other == null
                      ? 'Escribe el primer mensaje.'
                      : 'Saluda a ${other.name} 👋',
                ),
                AsyncData() => ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final idx = list.length - 1 - i;
                    final m = list[idx];
                    final prev = idx > 0 ? list[idx - 1] : null;
                    final next = idx < list.length - 1 ? list[idx + 1] : null;
                    final mine = m.senderId == myId;
                    final mineReaction = reactions[m.id]?[myId];
                    final newGroup =
                        prev == null ||
                        prev.senderId != m.senderId ||
                        m.createdAt.difference(prev.createdAt).inMinutes > 15;
                    final showTime =
                        prev == null ||
                        m.createdAt.difference(prev.createdAt).inMinutes > 15;
                    final lastOfGroup =
                        next == null || next.senderId != m.senderId;
                    return Column(
                      crossAxisAlignment: mine
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.start,
                      children: [
                        if (showTime)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Center(
                              child: Text(
                                chatTime(m.createdAt),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ),
                        _SwipeToReply(
                          mine: mine,
                          onReply: m.deleted
                              ? null
                              : () => setState(() => _replyTo = m),
                          child: GestureDetector(
                            onDoubleTap: m.deleted
                                ? null
                                : () => _toggleHeart(m, mineReaction),
                            onLongPress: () =>
                                _messageMenu(m, mine, mineReaction),
                            child: Padding(
                              padding: EdgeInsets.only(
                                top: newGroup ? 6 : 1,
                                bottom: 1,
                              ),
                              child: _Bubble(
                                message: m,
                                mine: mine,
                                replyTo: byId[m.replyToId],
                                myId: myId,
                                otherName: other?.name,
                                onJoinListen: mine ? null : _join,
                              ),
                            ),
                          ),
                        ),
                        if (reactions[m.id] case final r? when r.isNotEmpty)
                          _Reactions(reactions: r),
                        if (mine && m.id == myLast.id && lastOfGroup)
                          Padding(
                            padding: const EdgeInsets.only(top: 2, right: 6),
                            child: Text(
                              otherReadAt != null &&
                                      !otherReadAt.isBefore(m.createdAt)
                                  ? 'Visto'
                                  : 'Enviado',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    );
                  },
                ),
                AsyncError(:final error) => ErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(messagesProvider(_conv)),
                ),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
            if (rt != null)
              ValueListenableBuilder(
                valueListenable: rt.otherTyping,
                builder: (_, typing, _) => typing
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${other?.name ?? 'Alguien'} está escribiendo…',
                            style: TextStyle(
                              fontStyle: FontStyle.italic,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            if (_replyTo != null)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                  border: Border(
                    left: BorderSide(color: scheme.primary, width: 3),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _replyTo!.senderId == myId
                                ? 'Respondiéndote a ti'
                                : 'Respondiendo a ${other?.name ?? ''}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            _replyTo!.preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cancelar respuesta',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _replyTo = null),
                    ),
                  ],
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: _recording
                    ? _RecordingBar(
                        elapsed: _elapsed,
                        onCancel: () => _stopRecording(send: false),
                        onSend: () => _stopRecording(send: true),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton.filledTonal(
                            tooltip: 'Adjuntar',
                            icon: const Icon(Icons.add),
                            onPressed: _attach,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _text,
                              minLines: 1,
                              maxLines: 5,
                              textCapitalization: TextCapitalization.sentences,
                              onChanged: (v) {
                                final has = v.trim().isNotEmpty;
                                if (has != _hasText) {
                                  setState(() => _hasText = has);
                                }
                                rt?.typing(has);
                              },
                              decoration: InputDecoration(
                                hintText: 'Mensaje…',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide.none,
                                ),
                                suffixIcon: IconButton(
                                  tooltip: 'Enviar canción',
                                  icon: const Icon(Icons.music_note_outlined),
                                  onPressed: _sendSong,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (_hasText)
                            IconButton.filled(
                              tooltip: 'Enviar',
                              icon: const Icon(Icons.send_rounded),
                              onPressed: _send,
                            )
                          else
                            IconButton.filled(
                              tooltip: 'Grabar nota de voz',
                              icon: const Icon(Icons.mic_rounded),
                              onPressed: _startRecording,
                            ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "En línea", "Activo hace 5 min"…
class _Status extends StatelessWidget {
  const _Status({required this.rt, required this.other});
  final ChatRealtime? rt;
  final Profile other;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final seen = other.lastSeenAt;
    final offline = seen == null
        ? null
        : 'Activo ${timeAgo(seen).toLowerCase()}';
    final rt = this.rt;
    if (rt == null) {
      return offline == null
          ? const SizedBox.shrink()
          : Text(offline, style: style);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([rt.otherOnline, rt.otherTyping]),
      builder: (context, _) {
        if (rt.otherTyping.value) return Text('Escribiendo…', style: style);
        if (rt.otherOnline.value) {
          return Text(
            'En línea',
            style: style?.copyWith(color: Colors.green.shade600),
          );
        }
        return offline == null
            ? const SizedBox.shrink()
            : Text(offline, style: style);
      },
    );
  }
}

/// Deslizar un mensaje hacia el centro para responderlo.
class _SwipeToReply extends StatefulWidget {
  const _SwipeToReply({
    required this.child,
    required this.mine,
    required this.onReply,
  });
  final Widget child;
  final bool mine;
  final VoidCallback? onReply;

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  double _dx = 0;
  bool _fired = false;
  static const _limit = 70.0;

  @override
  Widget build(BuildContext context) {
    if (widget.onReply == null) return widget.child;
    final sign = widget.mine ? -1.0 : 1.0;
    return GestureDetector(
      onHorizontalDragUpdate: (d) {
        final v = (_dx + d.primaryDelta! * sign).clamp(0.0, _limit);
        if (v >= _limit * 0.8 && !_fired) {
          _fired = true;
          HapticFeedback.selectionClick();
        }
        setState(() => _dx = v);
      },
      onHorizontalDragEnd: (_) {
        if (_fired) widget.onReply!();
        setState(() {
          _dx = 0;
          _fired = false;
        });
      },
      child: Stack(
        alignment: widget.mine ? Alignment.centerRight : Alignment.centerLeft,
        children: [
          Opacity(
            opacity: (_dx / _limit).clamp(0.0, 1.0),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.reply, size: 20),
            ),
          ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dx == 0 ? 180 : 0),
            transform: Matrix4.translationValues(_dx * sign, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _Reactions extends StatelessWidget {
  const _Reactions({required this.reactions});
  final Map<String, String> reactions;

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final e in reactions.values) {
      counts[e] = (counts[e] ?? 0) + 1;
    }
    final scheme = Theme.of(context).colorScheme;
    return Transform.translate(
      offset: const Offset(0, -4),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 10),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.surface, width: 2),
        ),
        child: Text(
          [
            for (final e in counts.entries)
              e.value > 1 ? '${e.key}${e.value}' : e.key,
          ].join(' '),
          style: const TextStyle(fontSize: 13),
        ),
      ),
    );
  }
}

/// Burbuja de un mensaje según su tipo.
class _Bubble extends ConsumerWidget {
  const _Bubble({
    required this.message,
    required this.mine,
    required this.myId,
    this.replyTo,
    this.otherName,
    this.onJoinListen,
  });
  final Message message;
  final bool mine;
  final String? myId;
  final Message? replyTo;
  final String? otherName;
  final VoidCallback? onJoinListen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final m = message;
    final fg = mine ? scheme.onPrimary : scheme.onSurface;
    final bg = mine ? scheme.primary : scheme.surfaceContainerHigh;
    final maxW = MediaQuery.sizeOf(context).width * 0.72;

    Widget box(Widget child, {EdgeInsets? padding, Color? color}) => Container(
      constraints: BoxConstraints(maxWidth: maxW),
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: color ?? bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );

    Widget content;
    if (m.deleted) {
      content = box(
        Text(
          'Mensaje eliminado',
          style: TextStyle(
            fontStyle: FontStyle.italic,
            color: scheme.onSurfaceVariant,
          ),
        ),
        color: Colors.transparent,
      );
      content = DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(20),
        ),
        child: content,
      );
    } else if (m.expired) {
      content = box(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.timer_off_outlined, size: 18, color: fg),
            const SizedBox(width: 6),
            Text('Archivo vencido (30 días)', style: TextStyle(color: fg)),
          ],
        ),
      );
    } else {
      content = switch (m.kind) {
        MessageKind.text => box(
          Text(m.body ?? '', style: TextStyle(color: fg, fontSize: 15)),
        ),
        MessageKind.track || MessageKind.listen when m.track == null => box(
          Text(m.preview, style: TextStyle(color: fg)),
        ),
        MessageKind.track => box(
          _TrackCard(track: m.track!, color: fg),
          padding: const EdgeInsets.all(6),
        ),
        MessageKind.listen => box(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                mine
                    ? '🎧 Invitaste a escuchar juntos'
                    : '🎧 ${otherName ?? 'Te'} invita a escuchar juntos',
                style: TextStyle(color: fg, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              _TrackCard(track: m.track!, color: fg),
              if (onJoinListen != null) ...[
                const SizedBox(height: 6),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.headphones),
                  label: const Text('Unirme'),
                  onPressed: onJoinListen,
                ),
              ],
            ],
          ),
          padding: const EdgeInsets.all(10),
        ),
        MessageKind.image => _ChatImage(path: m.mediaPath),
        MessageKind.file => box(
          _FileCard(message: m, color: fg),
          padding: const EdgeInsets.all(10),
        ),
        MessageKind.voice => box(
          _VoiceNote(message: m, color: fg),
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        ),
        MessageKind.post => _SharedPost(message: m, maxWidth: maxW),
      };
    }

    final reply = replyTo;
    if (reply == null || m.replyToId == null) return content;
    return Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Container(
          constraints: BoxConstraints(maxWidth: maxW * 0.9),
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            '${reply.senderId == myId ? 'Tú' : (otherName ?? '')}: ${reply.preview}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        content,
      ],
    );
  }
}

class _TrackCard extends ConsumerWidget {
  const _TrackCard({required this.track, required this.color});
  final Track track;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => showSongSheet(context, ref, track),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Artwork(track.artworkUrl, size: 52, radius: 10),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color.withValues(alpha: 0.8)),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Reproducir',
            color: color,
            icon: const Icon(Icons.play_circle_fill, size: 32),
            onPressed: () => ref.read(playerProvider.notifier).playTrack(track),
          ),
        ],
      ),
    );
  }
}

/// Enlace temporal de un archivo del chat (privado).
final _chatUrlProvider = FutureProvider.family<String, String>(
  (ref, path) => ref.watch(socialRepositoryProvider)!.chatFileUrl(path),
);

class _ChatImage extends ConsumerWidget {
  const _ChatImage({required this.path});
  final String? path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final p = path;
    final url = p == null ? null : ref.watch(_chatUrlProvider(p)).value;
    final size = MediaQuery.sizeOf(context).width * 0.62;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: size,
        height: size,
        child: url == null
            ? ColoredBox(color: scheme.surfaceContainerHigh)
            : GestureDetector(
                onTap: () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _ImageViewer(url: url, cacheKey: p),
                  ),
                ),
                child: Hero(
                  tag: p!,
                  child: CachedNetworkImage(
                    imageUrl: url,
                    // La ruta no cambia aunque el enlace temporal sí: así
                    // la foto queda guardada en el celular y no se vuelve
                    // a descargar (ahorra datos de Supabase).
                    cacheKey: p,
                    fit: BoxFit.cover,
                    placeholder: (_, _) =>
                        ColoredBox(color: scheme.surfaceContainerHigh),
                  ),
                ),
              ),
      ),
    );
  }
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.url, required this.cacheKey});
  final String url;
  final String cacheKey;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Abrir en el navegador (para guardarla)',
            icon: const Icon(Icons.download_rounded),
            onPressed: () =>
                launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Hero(
            tag: cacheKey,
            child: CachedNetworkImage(imageUrl: url, cacheKey: cacheKey),
          ),
        ),
      ),
    );
  }
}

class _FileCard extends ConsumerWidget {
  const _FileCard({required this.message, required this.color});
  final Message message;
  final Color color;

  IconData get _icon {
    final name = (message.fileName ?? '').toLowerCase();
    if (name.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
    if (RegExp(r'\.(docx?|txt|odt)$').hasMatch(name)) {
      return Icons.description_outlined;
    }
    if (RegExp(r'\.(xlsx?|csv)$').hasMatch(name)) {
      return Icons.table_chart_outlined;
    }
    if (RegExp(r'\.(mp3|m4a|wav|ogg)$').hasMatch(name)) {
      return Icons.audio_file_outlined;
    }
    if (RegExp(r'\.(zip|rar|7z)$').hasMatch(name)) {
      return Icons.folder_zip_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = message.fileSize;
    return InkWell(
      onTap: () async {
        final path = message.mediaPath;
        if (path == null) return;
        try {
          final url = await ref.read(_chatUrlProvider(path).future);
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        } catch (e) {
          showAppMessage('No se pudo abrir: ${friendlyError(e)}');
        }
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_icon, color: color, size: 34),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.fileName ?? 'Archivo',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
                Text(
                  '${size == null ? '' : '${formatBytes(size)} · '}Toca para abrir',
                  style: TextStyle(
                    color: color.withValues(alpha: 0.8),
                    fontSize: 12,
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

/// Nota de voz: play/pausa, barra y duración.
class _VoiceNote extends ConsumerStatefulWidget {
  const _VoiceNote({required this.message, required this.color});
  final Message message;
  final Color color;

  @override
  ConsumerState<_VoiceNote> createState() => _VoiceNoteState();
}

class _VoiceNoteState extends ConsumerState<_VoiceNote> {
  AudioPlayer? _player;
  bool _loading = false;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    var p = _player;
    if (p == null) {
      final path = widget.message.mediaPath;
      if (path == null) return;
      setState(() => _loading = true);
      try {
        final url = await ref.read(_chatUrlProvider(path).future);
        p = AudioPlayer();
        await p.setUrl(url);
        p.playerStateStream.listen((s) {
          if (s.processingState == ProcessingState.completed) {
            p!
              ..pause()
              ..seek(Duration.zero);
          }
        });
        if (!mounted) return;
        setState(() => _player = p);
      } catch (e) {
        showAppMessage('No se pudo reproducir: ${friendlyError(e)}');
        return;
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
    if (p.playing) {
      await p.pause();
    } else {
      // Pausa la música para escuchar la nota.
      final main = ref.read(playerProvider);
      if (main.isPlaying) await ref.read(playerProvider.notifier).togglePlay();
      unawaited(p.play());
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final total = Duration(milliseconds: widget.message.durationMs ?? 0);
    final p = _player;
    final c = widget.color;
    return SizedBox(
      width: 210,
      child: Row(
        children: [
          IconButton(
            color: c,
            icon: _loading
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: c),
                  )
                : Icon(
                    p?.playing == true
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
            onPressed: _loading ? null : _toggle,
          ),
          Expanded(
            child: StreamBuilder<Duration>(
              stream: p?.positionStream ?? const Stream.empty(),
              builder: (context, snap) {
                final pos = snap.data ?? Duration.zero;
                final ms = total.inMilliseconds;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(
                      value: ms == 0
                          ? 0
                          : (pos.inMilliseconds / ms).clamp(0, 1),
                      color: c,
                      backgroundColor: c.withValues(alpha: 0.25),
                      minHeight: 3,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatDuration(pos == Duration.zero ? total : pos),
                      style: TextStyle(color: c, fontSize: 12),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SharedPost extends StatelessWidget {
  const _SharedPost({required this.message, required this.maxWidth});
  final Message message;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final post = message.post;
    final id = message.postId;
    if (id == null) {
      return const Text('Publicación no disponible');
    }
    final image = post?.mediaUrl ?? post?.track?.artworkUrl;
    return GestureDetector(
      onTap: () => context.push('/social/p/$id'),
      child: Container(
        width: maxWidth * 0.85,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(18),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (post != null)
              ListTile(
                dense: true,
                leading: UserAvatar(post.author, radius: 14),
                title: Text(
                  post.author.username,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            if (image != null)
              AspectRatio(
                aspectRatio: 1,
                child: CachedNetworkImage(imageUrl: image, fit: BoxFit.cover),
              ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                post?.caption ??
                    post?.playlist?.name ??
                    post?.track?.title ??
                    'Ver publicación',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordingBar extends StatelessWidget {
  const _RecordingBar({
    required this.elapsed,
    required this.onCancel,
    required this.onSend,
  });
  final Duration elapsed;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Descartar',
            icon: const Icon(Icons.delete_outline),
            onPressed: onCancel,
          ),
          const Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
          const SizedBox(width: 8),
          Text(
            'Grabando ${formatDuration(elapsed)}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          IconButton.filled(
            tooltip: 'Enviar nota de voz',
            icon: const Icon(Icons.send_rounded),
            onPressed: onSend,
          ),
        ],
      ),
    );
  }
}

class _ListenBanner extends StatelessWidget {
  const _ListenBanner({
    required this.hosting,
    required this.track,
    required this.onStop,
  });
  final bool hosting;
  final Track? track;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.tertiaryContainer,
      child: ListTile(
        dense: true,
        leading: Icon(Icons.headphones, color: scheme.onTertiaryContainer),
        title: Text(
          hosting ? 'Compartiendo lo que escuchas' : 'Escuchando juntos',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: scheme.onTertiaryContainer,
          ),
        ),
        subtitle: Text(
          track == null
              ? 'Esperando la canción…'
              : '${track!.title} · ${track!.artist}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: scheme.onTertiaryContainer),
        ),
        trailing: TextButton(onPressed: onStop, child: const Text('Salir')),
      ),
    );
  }
}

/// Hora de un mensaje: "14:05", "Ayer 14:05" o "3/12 14:05".
String chatTime(DateTime t) {
  final local = t.toLocal();
  final now = DateTime.now();
  final hm =
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return hm;
  if (diff == 1) return 'Ayer $hm';
  return '${local.day}/${local.month} $hm';
}

/// Lo enviado en un chat que se puede volver a ver: fotos, notas de voz y
/// archivos (sin lo eliminado ni lo vencido), del más nuevo al más viejo.
({List<Message> photos, List<Message> voices, List<Message> files}) chatMedia(
  List<Message> messages,
) {
  final visible = [
    for (final m in messages.reversed)
      if (!m.deleted && !m.expired && m.mediaPath != null) m,
  ];
  return (
    photos: [
      for (final m in visible)
        if (m.kind == MessageKind.image) m,
    ],
    voices: [
      for (final m in visible)
        if (m.kind == MessageKind.voice) m,
    ],
    files: [
      for (final m in visible)
        if (m.kind == MessageKind.file) m,
    ],
  );
}

/// "Info del chat": la otra persona y lo que se enviaron.
class ChatInfoScreen extends ConsumerWidget {
  const ChatInfoScreen({super.key, required this.conversationId, this.other});
  final String conversationId;
  final Profile? other;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages =
        ref.watch(messagesProvider(conversationId)).value ?? const <Message>[];
    final media = chatMedia(messages);
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final other = this.other;

    Widget empty(IconData icon, String label) =>
        EmptyState(icon: icon, text: label);

    Widget dated(Message m, Widget child) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${m.senderId == myId ? 'Tú' : (other?.name ?? 'Contacto')} · '
            '${chatTime(m.createdAt)}',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
            ),
            child: child,
          ),
        ],
      ),
    );

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(title: const Text('Info del chat')),
        body: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            if (other != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    children: [
                      UserAvatar(other, radius: 48),
                      const SizedBox(height: 12),
                      Text(
                        other.name,
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '@${other.username}',
                        style: text.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.person_outline),
                        label: const Text('Ver perfil'),
                        onPressed: () {
                          final router = GoRouter.of(context);
                          Navigator.of(context).pop();
                          router.push('/social/u/${other.id}');
                        },
                      ),
                    ],
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: SwitchListTile(
                secondary: const Icon(Icons.notifications_off_outlined),
                title: const Text('Silenciar chat'),
                subtitle: const Text('No te llegan avisos de este chat.'),
                value:
                    ref.watch(chatMutedProvider(conversationId)).value ?? false,
                onChanged: (v) async {
                  try {
                    await ref
                        .read(socialRepositoryProvider)
                        ?.setChatMuted(conversationId, v);
                  } catch (e) {
                    showAppMessage('No se pudo cambiar: ${friendlyError(e)}');
                  }
                  ref.invalidate(chatMutedProvider(conversationId));
                },
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabsHeader(
                TabBar(
                  tabs: [
                    Tab(text: 'Fotos (${media.photos.length})'),
                    Tab(text: 'Audios (${media.voices.length})'),
                    Tab(text: 'Archivos (${media.files.length})'),
                  ],
                ),
                scheme.surface,
              ),
            ),
          ],
          body: TabBarView(
            children: [
              media.photos.isEmpty
                  ? empty(Icons.photo_outlined, 'Aún no se enviaron fotos.')
                  : GridView.builder(
                      padding: const EdgeInsets.all(2),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 2,
                            crossAxisSpacing: 2,
                          ),
                      itemCount: media.photos.length,
                      itemBuilder: (_, i) =>
                          _ChatThumb(path: media.photos[i].mediaPath!),
                    ),
              media.voices.isEmpty
                  ? empty(Icons.mic_none, 'Aún no hay notas de voz.')
                  : ListView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: [
                        for (final m in media.voices)
                          dated(
                            m,
                            _VoiceNote(message: m, color: scheme.onSurface),
                          ),
                      ],
                    ),
              media.files.isEmpty
                  ? empty(
                      Icons.insert_drive_file_outlined,
                      'Aún no se enviaron archivos.',
                    )
                  : ListView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: [
                        for (final m in media.files)
                          dated(
                            m,
                            _FileCard(message: m, color: scheme.onSurface),
                          ),
                      ],
                    ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabsHeader extends SliverPersistentHeaderDelegate {
  _TabsHeader(this.tabs, this.color);
  final TabBar tabs;
  final Color color;

  @override
  double get minExtent => tabs.preferredSize.height;
  @override
  double get maxExtent => tabs.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      ColoredBox(color: color, child: tabs);

  @override
  bool shouldRebuild(_TabsHeader old) => old.color != color;
}

/// Miniatura cuadrada de una foto del chat; al tocarla se ve en grande.
class _ChatThumb extends ConsumerWidget {
  const _ChatThumb({required this.path});
  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final url = ref.watch(_chatUrlProvider(path)).value;
    if (url == null) return ColoredBox(color: scheme.surfaceContainerHigh);
    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _ImageViewer(url: url, cacheKey: path),
        ),
      ),
      child: Hero(
        tag: path,
        child: CachedNetworkImage(
          imageUrl: url,
          cacheKey: path,
          fit: BoxFit.cover,
          placeholder: (_, _) => ColoredBox(color: scheme.surfaceContainerHigh),
        ),
      ),
    );
  }
}
