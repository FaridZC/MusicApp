-- Music App: ajustes para la sección Social (paso 4).
-- Ejecútalo en Supabase > SQL Editor después de 20261206000000_init.sql.

-- "Canción del momento" del perfil.
alter table public.profiles
  add column favorite_track_id uuid references public.tracks (id) on delete set null;

-- Abre (o crea) el chat 1 a 1 con otra persona y devuelve su id.
create function public.open_direct_conversation(other uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  conv uuid;
begin
  if me is null then raise exception 'not authenticated'; end if;
  if other = me then raise exception 'cannot message yourself'; end if;

  select m1.conversation_id into conv
  from public.conversation_members m1
  join public.conversation_members m2
    on m2.conversation_id = m1.conversation_id and m2.user_id = other
  where m1.user_id = me
    and (select count(*) from public.conversation_members m3
         where m3.conversation_id = m1.conversation_id) = 2
  limit 1;

  if conv is null then
    insert into public.conversations default values returning id into conv;
    insert into public.conversation_members (conversation_id, user_id)
    values (conv, me), (conv, other);
  end if;
  return conv;
end;
$$;

grant execute on function public.open_direct_conversation(uuid) to authenticated;

-- Fecha del último mensaje, para ordenar la lista de chats.
alter table public.conversations add column last_message_at timestamptz not null default now();

create function public.touch_conversation() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.conversations set last_message_at = new.created_at
  where id = new.conversation_id;
  return new;
end;
$$;

create trigger on_message_sent
  after insert on public.messages
  for each row execute function public.touch_conversation();
