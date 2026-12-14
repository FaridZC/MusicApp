-- "Escuchando ahora" en el perfil: la canción que suena ahora mismo.
-- Es una sola fila por persona (su perfil) que se sobrescribe al cambiar de
-- canción: ocupa unos pocos bytes. Se ve solo si se actualizó hace poco.
alter table public.profiles
  add column if not exists now_playing jsonb,
  add column if not exists now_playing_at timestamptz;
