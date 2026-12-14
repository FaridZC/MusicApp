-- Music App: Social parte 2 (chat estilo Instagram, editor de historias,
-- historias vistas, perfil musical, listas compartidas, descargas y tema en
-- tu cuenta).
-- Ejecútalo UNA vez en Supabase > SQL Editor, después de
-- 20261207000000_social.sql. Todo cabe en el plan gratis: no usa funciones
-- de pago ni extensiones extra.

-- ───────────── Perfiles que faltaban ─────────────
-- Si alguien se registró antes de crear las tablas (o el disparador falló),
-- existía en Authentication pero no en `profiles`, y por eso la búsqueda
-- de personas no lo encontraba. Esto crea los que falten.
insert into public.profiles (id, username)
select u.id,
       coalesce(nullif(u.raw_user_meta_data ->> 'username', ''),
                'user_' || substr(u.id::text, 1, 8))
from auth.users u
where not exists (select 1 from public.profiles p where p.id = u.id)
on conflict do nothing;

-- Por si el nombre de usuario ya estaba ocupado: segundo intento con uno
-- automático.
insert into public.profiles (id, username)
select u.id, 'user_' || substr(u.id::text, 1, 8)
from auth.users u
where not exists (select 1 from public.profiles p where p.id = u.id)
on conflict do nothing;

-- La app lo llama al iniciar sesión: crea tu perfil si no existe.
create or replace function public.ensure_my_profile() returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  wanted text;
begin
  if me is null then return; end if;
  if exists (select 1 from public.profiles where id = me) then return; end if;
  select nullif(raw_user_meta_data ->> 'username', '') into wanted
  from auth.users where id = me;
  begin
    insert into public.profiles (id, username)
    values (me, coalesce(wanted, 'user_' || substr(me::text, 1, 8)));
  exception when unique_violation or check_violation then
    insert into public.profiles (id, username)
    values (me, 'user_' || substr(me::text, 1, 8))
    on conflict do nothing;
  end;
end;
$$;
grant execute on function public.ensure_my_profile() to authenticated;

-- Tema y apariencia (para que se copien al entrar en otro celular) y
-- última vez activo ("Activo hace 5 min").
alter table public.profiles
  add column if not exists settings jsonb not null default '{}'::jsonb,
  add column if not exists last_seen_at timestamptz;

-- ───────────── Descargas recordadas ─────────────
-- Solo la lista de canciones (no los archivos): sirve para bajarlas de
-- nuevo en otro celular.
create table if not exists public.user_downloads (
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  track_id uuid not null references public.tracks (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, track_id)
);
alter table public.user_downloads enable row level security;
create policy "mis descargas" on public.user_downloads
  for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ───────────── Chat ─────────────
alter table public.messages
  add column if not exists kind text not null default 'text',
  add column if not exists media_path text,
  add column if not exists file_name text,
  add column if not exists file_size int,
  add column if not exists duration_ms int,
  add column if not exists post_id uuid references public.posts (id) on delete set null,
  add column if not exists reply_to_id uuid references public.messages (id) on delete set null,
  add column if not exists deleted_at timestamptz;

alter table public.messages drop constraint if exists messages_check;
alter table public.messages drop constraint if exists messages_kind_check;
alter table public.messages add constraint messages_kind_check
  check (kind in ('text', 'track', 'image', 'file', 'voice', 'post', 'listen'));
alter table public.messages add constraint messages_check check (
  deleted_at is not null or kind = 'listen' or body is not null
  or track_id is not null or media_path is not null or post_id is not null);

-- "Eliminar para todos": solo quien lo envió.
create policy "editar mis mensajes" on public.messages
  for update to authenticated
  using (sender_id = auth.uid()) with check (sender_id = auth.uid());

-- Reacciones (❤️ con doble toque, o emojis).
create table if not exists public.message_reactions (
  message_id uuid not null references public.messages (id) on delete cascade,
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  emoji text not null check (char_length(emoji) <= 16),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
create index if not exists message_reactions_conv on public.message_reactions (conversation_id);
alter table public.message_reactions enable row level security;
create policy "ver reacciones" on public.message_reactions
  for select to authenticated using (public.is_conversation_member(conversation_id));
create policy "reaccionar" on public.message_reactions
  for insert to authenticated
  with check (user_id = auth.uid() and public.is_conversation_member(conversation_id));
create policy "cambiar mi reacción" on public.message_reactions
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "quitar mi reacción" on public.message_reactions
  for delete to authenticated using (user_id = auth.uid());

-- Visto y no leídos.
alter table public.conversation_members
  add column if not exists last_read_at timestamptz not null default now();
create policy "marcar leído" on public.conversation_members
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Mensajes sin leer por chat (solo los de la otra persona).
create or replace function public.unread_counts()
returns table (conversation_id uuid, unread int)
language sql stable security definer set search_path = '' as $$
  select m.conversation_id, count(*)::int
  from public.conversation_members cm
  join public.messages m on m.conversation_id = cm.conversation_id
  where cm.user_id = auth.uid()
    and m.sender_id <> auth.uid()
    and m.created_at > cm.last_read_at
    and m.deleted_at is null
  group by m.conversation_id;
$$;
grant execute on function public.unread_counts() to authenticated;

alter publication supabase_realtime add table public.message_reactions;
alter publication supabase_realtime add table public.conversation_members;

-- Archivos del chat: bucket PRIVADO, máx. 10 MB por archivo. Ruta:
-- <id del chat>/<tu id>/<archivo>. Solo los miembros del chat lo ven.
-- La app borra tus archivos de más de 30 días.
insert into storage.buckets (id, name, public, file_size_limit)
values ('chat', 'chat', false, 10485760)
on conflict (id) do update set public = false, file_size_limit = 10485760;

create policy "chat: subir" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
    and public.is_conversation_member(((storage.foldername(name))[1])::uuid));
create policy "chat: ver" on storage.objects
  for select to authenticated
  using (bucket_id = 'chat'
    and public.is_conversation_member(((storage.foldername(name))[1])::uuid));
create policy "chat: borrar lo mío" on storage.objects
  for delete to authenticated
  using (bucket_id = 'chat' and (storage.foldername(name))[2] = auth.uid()::text);

-- Para que la app pueda listar (y borrar) sus fotos viejas de historias.
create policy "media: ver lo mío" on storage.objects
  for select to authenticated
  using (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text);

-- Fotos de historias, publicaciones y avatares: también máx. 10 MB.
update storage.buckets set file_size_limit = 10485760 where id = 'media';

-- ───────────── Historias y publicaciones ─────────────
-- Textos y sticker de música que se mueven sobre la imagen (posiciones
-- relativas, 0 a 1, para que se vea igual en cualquier pantalla).
alter table public.stories add column if not exists overlays jsonb;
alter table public.posts add column if not exists overlays jsonb;

-- Lista de reproducción publicada (listas compartidas).
alter table public.posts
  add column if not exists playlist_id uuid references public.playlists (id) on delete set null;

-- Quién vio cada historia.
create table if not exists public.story_views (
  story_id uuid not null references public.stories (id) on delete cascade,
  viewer_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key (story_id, viewer_id)
);
alter table public.story_views enable row level security;
create policy "marcar historia vista" on public.story_views
  for insert to authenticated with check (viewer_id = auth.uid());
create policy "ver vistas" on public.story_views
  for select to authenticated using (
    viewer_id = auth.uid()
    or exists (select 1 from public.stories s
               where s.id = story_id and s.author_id = auth.uid()));

-- El autor de una publicación puede borrar comentarios en ella.
create policy "borrar comentarios de mis publicaciones" on public.post_comments
  for delete to authenticated using (exists (
    select 1 from public.posts p where p.id = post_id and p.author_id = auth.uid()));

-- ───────────── Perfil musical ─────────────
-- Top 3 artistas de los últimos 30 días de alguien (el historial es
-- privado; esto solo expone los nombres de artistas).
create or replace function public.top_artists(uid uuid, days int default 30)
returns table (artist text, plays int)
language sql stable security definer set search_path = '' as $$
  select t.artist, count(*)::int as plays
  from public.listening_history h
  join public.tracks t on t.id = h.track_id
  where h.user_id = uid and h.played_at > now() - make_interval(days => days)
  group by t.artist
  order by plays desc
  limit 3;
$$;
grant execute on function public.top_artists(uuid, int) to authenticated;

-- Compatibilidad musical contigo: % de artistas en común (favoritos e
-- historial de 90 días) y las canciones que ambos tienen en favoritos.
create or replace function public.music_match(other uuid)
returns jsonb
language sql stable security definer set search_path = '' as $$
  with mine as (
    select distinct lower(t.artist) a from public.tracks t
    where t.id in (select track_id from public.favorites where user_id = auth.uid()
                   union select track_id from public.listening_history
                   where user_id = auth.uid() and played_at > now() - interval '90 days')
  ), theirs as (
    select distinct lower(t.artist) a from public.tracks t
    where t.id in (select track_id from public.favorites where user_id = other
                   union select track_id from public.listening_history
                   where user_id = other and played_at > now() - interval '90 days')
  ), common_tracks as (
    select t.source, t.source_id, t.title, t.artist, t.artwork_url, t.duration_seconds
    from public.favorites f1
    join public.favorites f2 on f2.track_id = f1.track_id and f2.user_id = other
    join public.tracks t on t.id = f1.track_id
    where f1.user_id = auth.uid()
    limit 20
  )
  select jsonb_build_object(
    'percent', case when (select count(*) from (select a from mine union select a from theirs) u) = 0 then 0
      else round(100.0 * (select count(*) from (select a from mine intersect select a from theirs) i)
                 / (select count(*) from (select a from mine union select a from theirs) u)) end,
    'artists', coalesce((select jsonb_agg(a) from (select a from mine intersect select a from theirs limit 10) x), '[]'::jsonb),
    'tracks', coalesce((select jsonb_agg(to_jsonb(c)) from common_tracks c), '[]'::jsonb)
  );
$$;
grant execute on function public.music_match(uuid) to authenticated;
