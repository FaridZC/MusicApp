-- Notificaciones: "Actividad" dentro de la app y avisos push en el celular.
--
-- Cómo funciona:
--   1. Disparadores (triggers) crean una fila en `notifications` cuando
--      alguien te sigue, te escribe, le da me gusta o comenta tu publicación,
--      o te invita a Escuchar juntos.
--   2. Un "Database Webhook" de Supabase (se crea en el panel, ver README)
--      llama a la función `send-push` con cada fila nueva, y esa función le
--      pide a Firebase que muestre el aviso en tus celulares.

-- Celulares de cada persona (un "código" de Firebase por celular).
create table if not exists public.push_tokens (
  token text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  platform text not null default 'android',
  updated_at timestamptz not null default now()
);
create index if not exists push_tokens_user_idx on public.push_tokens (user_id);
alter table public.push_tokens enable row level security;
drop policy if exists "mis celulares" on public.push_tokens;
create policy "mis celulares" on public.push_tokens
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Qué avisos quiere recibir cada persona (todo encendido por defecto).
alter table public.profiles
  add column if not exists push_prefs jsonb not null default
    '{"follow": true, "message": true, "like": true, "comment": true, "listen": true}';

-- Chats silenciados: no llegan avisos de ese chat.
alter table public.conversation_members
  add column if not exists muted boolean not null default false;

-- La actividad: una fila por aviso.
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  actor_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('follow', 'message', 'like', 'comment', 'listen')),
  post_id uuid references public.posts (id) on delete cascade,
  conversation_id uuid references public.conversations (id) on delete cascade,
  body text,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index if not exists notifications_user_idx
  on public.notifications (user_id, created_at desc);
alter table public.notifications enable row level security;
drop policy if exists "mi actividad" on public.notifications;
create policy "mi actividad" on public.notifications
  for select to authenticated using (user_id = auth.uid());
drop policy if exists "marcar actividad leída" on public.notifications;
create policy "marcar actividad leída" on public.notifications
  for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ───────────── Disparadores ─────────────
-- `security definer`: crean avisos para otra persona aunque los permisos
-- normales no lo dejen.

create or replace function public.notify_follow() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into notifications (user_id, actor_id, kind)
  values (new.following_id, new.follower_id, 'follow');
  return new;
end $$;
drop trigger if exists on_follow_notify on public.follows;
create trigger on_follow_notify after insert on public.follows
  for each row execute function public.notify_follow();

create or replace function public.notify_like() returns trigger
language plpgsql security definer set search_path = public as $$
declare owner uuid;
begin
  select author_id into owner from posts where id = new.post_id;
  if owner is not null and owner <> new.user_id then
    -- Quitar y volver a dar me gusta no repite el aviso.
    delete from notifications
      where user_id = owner and actor_id = new.user_id
        and kind = 'like' and post_id = new.post_id;
    insert into notifications (user_id, actor_id, kind, post_id)
    values (owner, new.user_id, 'like', new.post_id);
  end if;
  return new;
end $$;
drop trigger if exists on_like_notify on public.post_likes;
create trigger on_like_notify after insert on public.post_likes
  for each row execute function public.notify_like();

create or replace function public.notify_comment() returns trigger
language plpgsql security definer set search_path = public as $$
declare owner uuid;
begin
  select author_id into owner from posts where id = new.post_id;
  if owner is not null and owner <> new.author_id then
    insert into notifications (user_id, actor_id, kind, post_id, body)
    values (owner, new.author_id, 'comment', new.post_id, left(new.body, 120));
  end if;
  return new;
end $$;
drop trigger if exists on_comment_notify on public.post_comments;
create trigger on_comment_notify after insert on public.post_comments
  for each row execute function public.notify_comment();

create or replace function public.notify_message() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  preview text := case new.kind
    when 'text' then left(new.body, 120)
    when 'image' then '📷 Foto'
    when 'voice' then '🎤 Nota de voz'
    when 'file' then '📎 ' || coalesce(new.file_name, 'Archivo')
    when 'track' then '🎵 Canción'
    when 'post' then 'Te envió una publicación'
    else null end;
begin
  insert into notifications (user_id, actor_id, kind, conversation_id, body)
  select m.user_id, new.sender_id,
         case when new.kind = 'listen' then 'listen' else 'message' end,
         new.conversation_id, preview
  from conversation_members m
  where m.conversation_id = new.conversation_id
    and m.user_id <> new.sender_id
    and not m.muted;
  return new;
end $$;
drop trigger if exists on_message_notify on public.messages;
create trigger on_message_notify after insert on public.messages
  for each row execute function public.notify_message();

-- Los avisos de chat solo sirven para el push: a los 7 días se borran
-- (la Actividad muestra seguidores, me gusta y comentarios).
create or replace function public.cleanup_notifications() returns void
language sql security definer set search_path = public as $$
  delete from notifications
  where (kind in ('message', 'listen') and created_at < now() - interval '7 days')
     or created_at < now() - interval '90 days';
$$;
grant execute on function public.cleanup_notifications() to authenticated;
