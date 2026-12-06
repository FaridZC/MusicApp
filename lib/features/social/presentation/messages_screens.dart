import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/app_shell.dart';
import '../data/social_models.dart';
import '../data/social_providers.dart';
import 'social_widgets.dart';

class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final convs = ref.watch(conversationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mensajes'),
        actions: [
          IconButton(
            tooltip: 'Nuevo mensaje',
            icon: const Icon(Icons.edit_square),
            onPressed: () => context.push('/social/buscar'),
          ),
          const TopActions(inMusic: false),
        ],
      ),
      body: SocialGuard(
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(conversationsProvider),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 180),
            children: switch (convs) {
              AsyncData(:final value) when value.isEmpty => [
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Aún no tienes chats. Busca a alguien y toca "Mensaje" en su perfil.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              AsyncData(:final value) => [
                for (final c in value)
                  ListTile(
                    leading: UserAvatar(c.other, radius: 24),
                    title: Text(
                      c.other.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      c.lastMessage ?? 'Nuevo chat',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(timeAgo(c.lastMessageAt)),
                    onTap: () => context.push(
                      '/social/mensajes/${c.id}',
                      extra: c.other,
                    ),
                  ),
              ],
              AsyncError(:final error) => [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('No se pudieron cargar tus chats: $error'),
                ),
              ],
              _ => [
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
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

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    _text.clear();
    await ref
        .read(socialActionsProvider)
        .sendMessage(widget.conversationId, body: body);
  }

  Future<void> _sendSong() async {
    final t = await pickTrack(context);
    if (t == null) return;
    await ref
        .read(socialActionsProvider)
        .sendMessage(widget.conversationId, track: t);
  }

  @override
  Widget build(BuildContext context) {
    final myId = ref.watch(socialRepositoryProvider)?.myId;
    final messages = ref.watch(messagesProvider(widget.conversationId));
    final scheme = Theme.of(context).colorScheme;
    final other = widget.other;

    return Scaffold(
      appBar: AppBar(
        titleTextStyle: Theme.of(context).textTheme.titleMedium,
        title: other == null
            ? const Text('Chat')
            : InkWell(
                onTap: () => context.push('/social/u/${other.id}'),
                child: Row(
                  children: [
                    UserAvatar(other, radius: 18),
                    const SizedBox(width: 10),
                    Text(
                      other.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
      ),
      body: SocialGuard(
        child: Column(
          children: [
            Expanded(
              child: switch (messages) {
                AsyncData(:final value) => ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: value.length,
                  itemBuilder: (context, i) {
                    final m = value[value.length - 1 - i];
                    final mine = m.senderId == myId;
                    return Align(
                      alignment: mine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        constraints: const BoxConstraints(maxWidth: 300),
                        padding: m.track != null
                            ? const EdgeInsets.all(4)
                            : const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                        decoration: BoxDecoration(
                          color: mine
                              ? scheme.primary
                              : scheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: m.track != null
                            ? SongChip(m.track!, onDark: mine)
                            : Text(
                                m.body ?? '',
                                style: TextStyle(
                                  color: mine ? scheme.onPrimary : null,
                                ),
                              ),
                      ),
                    );
                  },
                ),
                AsyncError(:final error) => Center(child: Text('$error')),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Enviar canción',
                      icon: const Icon(Icons.music_note),
                      onPressed: _sendSong,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'Mensaje...',
                        ),
                      ),
                    ),
                    IconButton.filled(
                      tooltip: 'Enviar',
                      icon: const Icon(Icons.send),
                      onPressed: _send,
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
