-- Bestie Quiz database (Supabase / Postgres)

create table if not exists public.sets (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users on delete cascade,
  owner_name text not null default '' check (char_length(owner_name) <= 30),
  title text not null default '' check (char_length(title) <= 80),
  description text not null default '' check (char_length(description) <= 300),
  thumb text not null default '' check (char_length(thumb) <= 250000),
  visibility text not null default 'private' check (visibility in ('private','unlisted','public')),
  answers text not null default '' check (char_length(answers) <= 1000),
  edits jsonb not null default '{}'::jsonb,
  shuffle boolean not null default true,
  q_count int not null default 0,
  plays int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists sets_vis_idx on public.sets (visibility, updated_at desc);
create index if not exists sets_owner_idx on public.sets (owner);
alter table public.sets enable row level security;

drop policy if exists sets_select on public.sets;
drop policy if exists sets_insert on public.sets;
drop policy if exists sets_update on public.sets;
drop policy if exists sets_delete on public.sets;
create policy sets_select on public.sets for select using (visibility in ('public','unlisted') or owner = auth.uid());
create policy sets_insert on public.sets for insert to authenticated with check (owner = auth.uid());
create policy sets_update on public.sets for update to authenticated using (owner = auth.uid()) with check (owner = auth.uid());
create policy sets_delete on public.sets for delete to authenticated using (owner = auth.uid());

create or replace function public.add_play(set_id uuid) returns void
language sql security definer set search_path = public as $$
  update public.sets set plays = plays + 1 where id = set_id and visibility in ('public','unlisted');
$$;

create table if not exists public.sessions (
  id uuid primary key default gen_random_uuid(),
  set_id uuid not null references public.sets on delete cascade,
  set_owner uuid not null,
  player uuid not null default auth.uid(),
  player_name text not null default '' check (char_length(player_name) <= 30),
  state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists sessions_owner_idx on public.sessions (set_owner, updated_at desc);
alter table public.sessions enable row level security;

drop policy if exists sess_select on public.sessions;
drop policy if exists sess_insert on public.sessions;
drop policy if exists sess_update on public.sessions;
drop policy if exists sess_delete on public.sessions;
create policy sess_select on public.sessions for select to authenticated using (player = auth.uid() or set_owner = auth.uid());
create policy sess_insert on public.sessions for insert to authenticated with check (
  player = auth.uid() and set_owner = (select s.owner from public.sets s where s.id = set_id and (s.visibility in ('public','unlisted') or s.owner = auth.uid())));
create policy sess_update on public.sessions for update to authenticated using (player = auth.uid()) with check (player = auth.uid());
create policy sess_delete on public.sessions for delete to authenticated using (player = auth.uid() or set_owner = auth.uid());

create table if not exists public.messages (
  id bigint generated always as identity primary key,
  session_id uuid not null references public.sessions on delete cascade,
  sender uuid not null default auth.uid(),
  name text not null default '' check (char_length(name) <= 30),
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists messages_session_idx on public.messages (session_id, id);
alter table public.messages enable row level security;

drop policy if exists msg_select on public.messages;
drop policy if exists msg_insert on public.messages;
create policy msg_select on public.messages for select to authenticated using (
  exists (select 1 from public.sessions x where x.id = session_id and (x.player = auth.uid() or x.set_owner = auth.uid())));
create policy msg_insert on public.messages for insert to authenticated with check (
  sender = auth.uid() and exists (select 1 from public.sessions x where x.id = session_id and (x.player = auth.uid() or x.set_owner = auth.uid())));

grant select on public.sets to anon, authenticated;
grant insert, update, delete on public.sets to authenticated;
grant select, insert, update, delete on public.sessions to authenticated;
grant select, insert on public.messages to authenticated;
grant execute on function public.add_play(uuid) to anon, authenticated;

do $$ begin
  begin alter publication supabase_realtime add table public.sessions; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.messages; exception when duplicate_object then null; end;
end $$;
alter table public.sessions replica identity full;
