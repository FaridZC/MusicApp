import 'package:material_ui/material_ui.dart';

import '../../../shared/app_shell.dart';

class SocialHomeScreen extends StatelessWidget {
  const SocialHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Social'),
        actions: const [TopActions(inMusic: false)],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          SizedBox(
            height: 104,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 34,
                        backgroundColor: scheme.primary,
                        child: Icon(Icons.add, color: scheme.onPrimary),
                      ),
                      const SizedBox(height: 6),
                      const Text('Tu historia'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 200),
          const ComingSoon(
            icon: Icons.dynamic_feed_outlined,
            text: 'Aquí verás las publicaciones de quienes sigues y '
                'sugerencias de música (paso 4).',
          ),
        ],
      ),
    );
  }
}

class MessagesScreen extends StatelessWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Mensajes'),
          actions: const [TopActions(inMusic: false)],
        ),
        body: const ComingSoon(
          icon: Icons.send_outlined,
          text: 'Chats 1 a 1 con canciones que se pueden reproducir (paso 4).',
        ),
      );
}

class CreatePostScreen extends StatelessWidget {
  const CreatePostScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Crear'),
          actions: const [TopActions(inMusic: false)],
        ),
        body: const ComingSoon(
          icon: Icons.add_box_outlined,
          text: 'Crea historias y publicaciones con una canción (paso 4).',
        ),
      );
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Perfil'),
          actions: const [TopActions(inMusic: false)],
        ),
        body: const ComingSoon(
          icon: Icons.person_outline,
          text: 'Tu perfil, tus publicaciones y tu canción del momento (paso 4).',
        ),
      );
}
