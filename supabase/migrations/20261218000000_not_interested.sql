-- "No me interesa": canciones que la persona no quiere que se usen para
-- recomendarle. Al marcar una, la app además la borra de su historial.
create table if not exists public.not_interested (
  user_id uuid not null references public.profiles (id) on delete cascade,
  track_id uuid not null references public.tracks (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, track_id)
);

alter table public.not_interested enable row level security;

drop policy if exists "mis no me interesa" on public.not_interested;
create policy "mis no me interesa" on public.not_interested
  for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
