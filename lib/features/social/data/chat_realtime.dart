import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config.dart';
import '../../auth/auth_providers.dart';
import '../../music/data/music_source.dart';

/// Lo que manda quien comparte su música en "Escuchar juntos".
class ListenState {
  const ListenState({
    required this.track,
    required this.position,
    required this.playing,
    required this.sentAt,
  });
  final Track track;
  final Duration position;
  final bool playing;
  final DateTime sentAt;

  /// Posición estimada ahora (lo que avanzó desde que se envió).
  Duration get positionNow =>
      playing ? position + DateTime.now().difference(sentAt) : position;

  Map<String, dynamic> toJson() => {
    'track': track.toJson(),
    'position_ms': position.inMilliseconds,
    'playing': playing,
    'sent_at': sentAt.toUtc().toIso8601String(),
  };

  static ListenState? fromJson(Map<String, dynamic> j) {
    final t = j['track'];
    if (t is! Map) return null;
    return ListenState(
      track: Track.fromJson(t.cast<String, dynamic>()),
      position: Duration(
        milliseconds: (j['position_ms'] as num?)?.toInt() ?? 0,
      ),
      playing: j['playing'] == true,
      sentAt:
          DateTime.tryParse(j['sent_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

/// Canal en tiempo real de un chat (no guarda nada en la base de datos):
/// quién está en línea, "Escribiendo…" y "Escuchar juntos".
class ChatRealtime {
  ChatRealtime(this._db, this.conversationId, this.myId) {
    _channel = _db.channel(
      'chat:$conversationId',
      opts: RealtimeChannelConfig(key: myId),
    );
    _channel
      ..onPresenceSync((_) => _syncPresence())
      ..onBroadcast(
        event: 'typing',
        callback: (p) {
          if (p['user'] == myId) return;
          otherTyping.value = p['typing'] == true;
          _typingTimeout?.cancel();
          if (otherTyping.value) {
            _typingTimeout = Timer(
              const Duration(seconds: 5),
              () => otherTyping.value = false,
            );
          }
        },
      )
      ..onBroadcast(
        event: 'listen',
        callback: (p) {
          if (p['user'] == myId) return;
          final s = ListenState.fromJson(p);
          if (s != null) _listen.add(s);
        },
      )
      ..onBroadcast(
        event: 'listen_hello',
        callback: (p) {
          if (p['user'] != myId) _hello.add(null);
        },
      )
      ..subscribe((status, _) {
        if (status == RealtimeSubscribeStatus.subscribed) {
          _channel.track({'user': myId});
        }
      });
  }

  final SupabaseClient _db;
  final String conversationId;
  final String myId;
  late final RealtimeChannel _channel;
  Timer? _typingTimeout;
  DateTime _lastTypingSent = DateTime(2000);

  final otherOnline = ValueNotifier<bool>(false);
  final otherTyping = ValueNotifier<bool>(false);
  final _listen = StreamController<ListenState>.broadcast();
  final _hello = StreamController<void>.broadcast();

  /// Lo que suena en el celular de quien invitó a escuchar juntos.
  Stream<ListenState> get listenUpdates => _listen.stream;

  /// Alguien se unió y pide saber qué suena.
  Stream<void> get listenHellos => _hello.stream;

  void _syncPresence() {
    final others = _channel.presenceState().where((s) => s.key != myId);
    otherOnline.value = others.isNotEmpty;
  }

  /// Avisa que estás escribiendo (como mucho cada 2 segundos).
  void typing(bool value) {
    final now = DateTime.now();
    if (value && now.difference(_lastTypingSent).inSeconds < 2) return;
    _lastTypingSent = value ? now : DateTime(2000);
    _channel.sendBroadcastMessage(
      event: 'typing',
      payload: {'user': myId, 'typing': value},
    );
  }

  void sendListen(ListenState s) => _channel.sendBroadcastMessage(
    event: 'listen',
    payload: {'user': myId, ...s.toJson()},
  );

  void askListenState() => _channel.sendBroadcastMessage(
    event: 'listen_hello',
    payload: {'user': myId},
  );

  Future<void> dispose() async {
    _typingTimeout?.cancel();
    await _listen.close();
    await _hello.close();
    otherOnline.dispose();
    otherTyping.dispose();
    await _db.removeChannel(_channel);
  }
}

/// `null` sin Supabase (por ejemplo, en las pruebas).
final chatRealtimeProvider = Provider.autoDispose.family<ChatRealtime?, String>(
  (ref, conversationId) {
    if (!AppConfig.hasSupabase) return null;
    final user = ref.watch(currentUserProvider);
    if (user == null) return null;
    final rt = ChatRealtime(
      ref.watch(supabaseProvider),
      conversationId,
      user.id,
    );
    ref.onDispose(rt.dispose);
    return rt;
  },
);
