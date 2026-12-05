-- =====================================================================
-- Bavard : base de données Supabase
-- À coller dans Supabase > SQL Editor > New query, puis "Run".
-- Utiliser un projet Supabase NEUF (ne pas mélanger avec Papote).
-- =====================================================================

-- ---------- Tables ----------
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique check (username ~ '^[a-z0-9_.]{3,24}$'),
  display_name text not null,
  last_seen timestamptz not null default now(),
  created_at timestamptz not null default now()
);

-- Numéro de téléphone : table à part, lisible seulement par son propriétaire.
create table public.phones (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  phone text not null unique
);

create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  is_group boolean not null default false,
  name text,
  created_by uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  last_read_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null default 'text' check (kind in ('text','image','audio')),
  body text check (char_length(body) <= 4000),
  media_path text,
  duration int,
  created_at timestamptz not null default now()
);

create index on public.messages (conversation_id, created_at desc);
create index on public.conversation_members (user_id);

-- ---------- Fonctions utilitaires ----------
create or replace function public.is_member(conv uuid)
returns boolean language sql security definer stable set search_path = public as $$
  select exists (select 1 from conversation_members
                 where conversation_id = conv and user_id = auth.uid());
$$;

create or replace function public.shares_conversation(other uuid)
returns boolean language sql security definer stable set search_path = public as $$
  select exists (select 1 from conversation_members a
                 join conversation_members b on a.conversation_id = b.conversation_id
                 where a.user_id = auth.uid() and b.user_id = other);
$$;

-- Profil créé automatiquement à l'inscription
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, username, display_name)
  values (new.id,
          lower(new.raw_user_meta_data->>'username'),
          coalesce(nullif(new.raw_user_meta_data->>'display_name',''),
                   new.raw_user_meta_data->>'username'));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- La conversation remonte en haut de la liste à chaque message
create or replace function public.bump_conversation()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update conversations set updated_at = new.created_at where id = new.conversation_id;
  update conversation_members set last_read_at = new.created_at
    where conversation_id = new.conversation_id and user_id = new.sender_id;
  return new;
end $$;
create trigger on_message_inserted after insert on public.messages
  for each row execute function public.bump_conversation();

-- ---------- Fonctions appelées par l'appli ----------
-- Chercher quelqu'un par pseudo ou par numéro
create or replace function public.find_user(q text)
returns table (id uuid, username text, display_name text)
language sql security definer stable set search_path = public as $$
  select p.id, p.username, p.display_name from profiles p
  left join phones ph on ph.user_id = p.id
  where p.id <> auth.uid()
    and (p.username = lower(trim(leading '@' from trim(q)))
         or ph.phone = regexp_replace(q, '[^0-9+]', '', 'g'))
  limit 1;
$$;

-- Ouvrir (ou retrouver) une discussion à deux
create or replace function public.start_direct(other uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare conv uuid;
begin
  select c.id into conv from conversations c
  join conversation_members a on a.conversation_id = c.id and a.user_id = auth.uid()
  join conversation_members b on b.conversation_id = c.id and b.user_id = other
  where not c.is_group limit 1;
  if conv is null then
    insert into conversations (is_group, created_by) values (false, auth.uid()) returning id into conv;
    insert into conversation_members (conversation_id, user_id) values (conv, auth.uid()), (conv, other);
  end if;
  return conv;
end $$;

-- Créer un groupe
create or replace function public.create_group(group_name text, member_ids uuid[])
returns uuid language plpgsql security definer set search_path = public as $$
declare conv uuid;
begin
  insert into conversations (is_group, name, created_by)
  values (true, left(trim(group_name), 60), auth.uid()) returning id into conv;
  insert into conversation_members (conversation_id, user_id)
  select conv, u from unnest(array_append(member_ids, auth.uid())) u
  on conflict do nothing;
  return conv;
end $$;

-- Ajouter quelqu'un à un groupe (tout membre peut le faire)
create or replace function public.add_member(conv uuid, new_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_member(conv) then raise exception 'not a member'; end if;
  if not (select is_group from conversations where id = conv) then raise exception 'not a group'; end if;
  insert into conversation_members (conversation_id, user_id) values (conv, new_user)
  on conflict do nothing;
  update conversations set updated_at = now() where id = conv;
end $$;

-- Marquer une discussion comme lue
create or replace function public.mark_read(conv uuid)
returns void language sql security definer set search_path = public as $$
  update conversation_members set last_read_at = now()
  where conversation_id = conv and user_id = auth.uid();
$$;

-- Liste des discussions avec dernier message et non-lus
create or replace function public.my_conversations()
returns table (id uuid, is_group boolean, name text, created_at timestamptz,
               last_kind text, last_body text, last_sender uuid, last_at timestamptz, unread int)
language sql security definer stable set search_path = public as $$
  select c.id, c.is_group, c.name, c.created_at, m.kind, m.body, m.sender_id, m.created_at,
         (select count(*)::int from messages x
          where x.conversation_id = c.id and x.sender_id <> auth.uid()
            and x.created_at > cm.last_read_at)
  from conversation_members cm
  join conversations c on c.id = cm.conversation_id
  left join lateral (select * from messages where conversation_id = c.id
                     order by created_at desc limit 1) m on true
  where cm.user_id = auth.uid()
  order by coalesce(m.created_at, c.created_at) desc;
$$;

-- ---------- Sécurité (RLS) ----------
alter table public.profiles enable row level security;
alter table public.phones enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;

create policy "profils visibles" on public.profiles for select to authenticated
  using (id = auth.uid() or public.shares_conversation(id));
create policy "modifier son profil" on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy "voir son numéro" on public.phones for select to authenticated using (user_id = auth.uid());
create policy "ajouter son numéro" on public.phones for insert to authenticated with check (user_id = auth.uid());
create policy "modifier son numéro" on public.phones for update to authenticated using (user_id = auth.uid());
create policy "supprimer son numéro" on public.phones for delete to authenticated using (user_id = auth.uid());

create policy "voir ses discussions" on public.conversations for select to authenticated
  using (public.is_member(id));
create policy "renommer un groupe" on public.conversations for update to authenticated
  using (public.is_member(id) and is_group);

create policy "voir les membres" on public.conversation_members for select to authenticated
  using (public.is_member(conversation_id));
create policy "quitter une discussion" on public.conversation_members for delete to authenticated
  using (user_id = auth.uid());

create policy "lire les messages" on public.messages for select to authenticated
  using (public.is_member(conversation_id));
create policy "envoyer un message" on public.messages for insert to authenticated
  with check (sender_id = auth.uid() and public.is_member(conversation_id));

-- ---------- Droits d'accès pour l'API ----------
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant execute on all functions in schema public to authenticated;

-- ---------- Temps réel ----------
alter publication supabase_realtime add table public.messages;
alter publication supabase_realtime add table public.conversation_members;

-- ---------- Stockage des photos et vocaux (bucket privé) ----------
insert into storage.buckets (id, name, public) values ('media', 'media', false)
on conflict (id) do nothing;

create policy "lire les médias de ses discussions" on storage.objects for select to authenticated
  using (bucket_id = 'media' and exists (
    select 1 from public.conversation_members
    where conversation_id::text = (storage.foldername(name))[1] and user_id = auth.uid()));

create policy "envoyer des médias dans ses discussions" on storage.objects for insert to authenticated
  with check (bucket_id = 'media' and exists (
    select 1 from public.conversation_members
    where conversation_id::text = (storage.foldername(name))[1] and user_id = auth.uid()));
