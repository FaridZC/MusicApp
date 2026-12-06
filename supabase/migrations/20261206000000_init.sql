-- Music App: esquema inicial.
-- Pégalo en Supabase > SQL Editor y ejecútalo una vez (ver README).

-- ───────────── Perfiles ─────────────
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text unique not null check (char_length(username) between 3 and 30),
  display_name text,
  avatar_url text,
  bio text,
  created_at timestamptz not null default now()
);

-- Crea el perfil automáticamente al registrarse.
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, username)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data ->> 'username', ''),
             'user_' || substr(new.id::text, 1, 8))
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ───────────── Canciones ─────────────
-- Una fila por canción, venga de la fuente que venga (youtube, apple, ...).
create table public.tracks (
  id uuid primary key default gen_random_uuid(),
  source text not null,
  source_id text not null,
  title text not null,
  artist text not null,
  artwork_url text,
  duration_seconds int,
  genre text,
  created_at timestamptz not null default now(),
  unique (source, source_id)
);

-- ───────────── Música: biblioteca ─────────────
create table public.favorites (
  user_id uuid not null references public.profiles (id) on delete cascade,
  track_id uuid not null references public.tracks (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, track_id)
);

create table public.playlists (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles (id) on delete cascade,
  name text not null,
  cover_url text,
  is_public boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.playlist_tracks (
  playlist_id uuid not null references public.playlists (id) on delete cascade,
  track_id uuid not null references public.tracks (id) on delete cascade,
  position int not null,
  added_at timestamptz not null default now(),
  primary key (playlist_id, track_id)
);

create table public.followed_artists (
  user_id uuid not null references public.profiles (id) on delete cascade,
  source text not null,
  artist_id text not null,
  artist_name text not null,
  primary key (user_id, source, artist_id)
);

-- Historial: alimenta "Escuchado recientemente" y las sugerencias del feed.
create table public.listening_history (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  track_id uuid not null references public.tracks (id) on delete cascade,
  played_at timestamptz not null default now()
);
create index on public.listening_history (user_id, played_at desc);

-- ───────────── Social ─────────────
create table public.follows (
  follower_id uuid not null references public.profiles (id) on delete cascade,
  following_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);

create table public.stories (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles (id) on delete cascade,
  media_url text,
  background_color text,
  text text,
  track_id uuid references public.tracks (id),
  track_start_seconds int not null default 0,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '24 hours'
);

create table public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles (id) on delete cascade,
  track_id uuid references public.tracks (id),
  media_url text,
  caption text,
  created_at timestamptz not null default now()
);
create index on public.posts (author_id, created_at desc);

create table public.post_likes (
  post_id uuid not null references public.posts (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table public.post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now()
);

-- ───────────── Mensajes ─────────────
create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now()
);

create table public.conversation_members (
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  primary key (conversation_id, user_id)
);

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  sender_id uuid not null references public.profiles (id) on delete cascade,
  body text,
  track_id uuid references public.tracks (id),
  created_at timestamptz not null default now(),
  check (body is not null or track_id is not null)
);
create index on public.messages (conversation_id, created_at);

create function public.is_conversation_member(conv uuid) returns boolean
language sql security definer stable set search_path = '' as $$
  select exists (
    select 1 from public.conversation_members
    where conversation_id = conv and user_id = auth.uid()
  );
$$;

-- ───────────── Seguridad (RLS) ─────────────
alter table public.profiles enable row level security;
alter table public.tracks enable row level security;
alter table public.favorites enable row level security;
alter table public.playlists enable row level security;
alter table public.playlist_tracks enable row level security;
alter table public.followed_artists enable row level security;
alter table public.listening_history enable row level security;
alter table public.follows enable row level security;
alter table public.stories enable row level security;
alter table public.posts enable row level security;
alter table public.post_likes enable row level security;
alter table public.post_comments enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;

create policy "perfiles visibles" on public.profiles
  for select to authenticated using (true);
create policy "editar mi perfil" on public.profiles
  for update to authenticated using (id = auth.uid());

create policy "canciones visibles" on public.tracks
  for select to authenticated using (true);
create policy "agregar canciones" on public.tracks
  for insert to authenticated with check (true);

create policy "mis favoritos" on public.favorites
  for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "mis artistas" on public.followed_artists
  for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "mi historial" on public.listening_history
  for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy "ver listas" on public.playlists
  for select to authenticated using (is_public or owner_id = auth.uid());
create policy "mis listas" on public.playlists
  for all to authenticated using (owner_id = auth.uid()) with check (owner_id = auth.uid());

create policy "ver canciones de listas" on public.playlist_tracks
  for select to authenticated using (exists (
    select 1 from public.playlists p
    where p.id = playlist_id and (p.is_public or p.owner_id = auth.uid())));
create policy "editar canciones de mis listas" on public.playlist_tracks
  for all to authenticated
  using (exists (select 1 from public.playlists p where p.id = playlist_id and p.owner_id = auth.uid()))
  with check (exists (select 1 from public.playlists p where p.id = playlist_id and p.owner_id = auth.uid()));

create policy "ver seguidores" on public.follows
  for select to authenticated using (true);
create policy "seguir" on public.follows
  for insert to authenticated with check (follower_id = auth.uid());
create policy "dejar de seguir" on public.follows
  for delete to authenticated using (follower_id = auth.uid());

create policy "ver historias vigentes" on public.stories
  for select to authenticated using (expires_at > now() or author_id = auth.uid());
create policy "mis historias" on public.stories
  for insert to authenticated with check (author_id = auth.uid());
create policy "borrar mis historias" on public.stories
  for delete to authenticated using (author_id = auth.uid());

create policy "ver publicaciones" on public.posts
  for select to authenticated using (true);
create policy "publicar" on public.posts
  for insert to authenticated with check (author_id = auth.uid());
create policy "borrar mis publicaciones" on public.posts
  for delete to authenticated using (author_id = auth.uid());

create policy "ver me gusta" on public.post_likes
  for select to authenticated using (true);
create policy "dar me gusta" on public.post_likes
  for insert to authenticated with check (user_id = auth.uid());
create policy "quitar me gusta" on public.post_likes
  for delete to authenticated using (user_id = auth.uid());

create policy "ver comentarios" on public.post_comments
  for select to authenticated using (true);
create policy "comentar" on public.post_comments
  for insert to authenticated with check (author_id = auth.uid());
create policy "borrar mis comentarios" on public.post_comments
  for delete to authenticated using (author_id = auth.uid());

create policy "ver mis conversaciones" on public.conversations
  for select to authenticated using (public.is_conversation_member(id));
create policy "crear conversación" on public.conversations
  for insert to authenticated with check (true);

create policy "ver miembros" on public.conversation_members
  for select to authenticated using (public.is_conversation_member(conversation_id));
create policy "agregar miembros" on public.conversation_members
  for insert to authenticated with check (
    user_id = auth.uid() or public.is_conversation_member(conversation_id));

create policy "leer mensajes" on public.messages
  for select to authenticated using (public.is_conversation_member(conversation_id));
create policy "enviar mensajes" on public.messages
  for insert to authenticated with check (
    sender_id = auth.uid() and public.is_conversation_member(conversation_id));

-- Mensajes en tiempo real.
alter publication supabase_realtime add table public.messages;

-- ───────────── Archivos (fotos de historias, publicaciones y avatares) ─────────────
insert into storage.buckets (id, name, public) values ('media', 'media', true)
  on conflict (id) do nothing;

create policy "subir a mi carpeta" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "borrar de mi carpeta" on storage.objects
  for delete to authenticated
  using (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text);
