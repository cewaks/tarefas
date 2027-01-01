-- Cole TUDO isto no Supabase: SQL Editor > New query > Run

create table households(
  id uuid primary key default gen_random_uuid(),
  code text unique not null default substr(md5(random()::text||clock_timestamp()::text),1,8),
  created_at timestamptz default now());

create table members(
  user_id uuid primary key references auth.users on delete cascade,
  household uuid not null references households on delete cascade,
  slot text not null check (slot in ('eu','ela')),
  name text not null default '',
  unique(household,slot));

create table items(
  household uuid not null references households on delete cascade,
  id text not null,
  kind text not null check (kind in ('task','rot','note')),
  owner uuid not null references auth.users,
  priv boolean not null default false,
  deleted boolean not null default false,
  data jsonb not null default '{}',
  updated_at timestamptz not null default now(),
  created_at timestamptz default now(),
  primary key(household,id));

create function my_household() returns uuid language sql stable security definer set search_path=public as
$$ select household from members where user_id=auth.uid() $$;

alter table households enable row level security;
alter table members enable row level security;
alter table items enable row level security;

create policy hh_sel on households for select using (id=my_household());
create policy mem_sel on members for select using (household=my_household());
-- cada pessoa muda só o próprio cadastro e não consegue se passar para outra casa
create policy mem_upd on members for update using (user_id=auth.uid())
  with check (user_id=auth.uid() and household=my_household());
-- tarefas privadas só aparecem para quem criou
create policy it_sel on items for select using (household=my_household() and (not priv or owner=auth.uid()));
create policy it_ins on items for insert with check (household=my_household() and owner=auth.uid());
create policy it_upd on items for update using (household=my_household() and (not priv or owner=auth.uid()))
  with check (household=my_household() and (not priv or owner=auth.uid()));

create function create_household(nick text) returns text language plpgsql security definer set search_path=public as $$
declare h uuid; c text;
begin
  if auth.uid() is null then raise exception 'Faça login'; end if;
  if exists(select 1 from members where user_id=auth.uid()) then raise exception 'Você já tem uma casa'; end if;
  insert into households default values returning id, code into h, c;
  insert into members(user_id,household,slot,name) values(auth.uid(),h,'eu',nick);
  return c;
end $$;

create function join_household(invite text, nick text) returns void language plpgsql security definer set search_path=public as $$
declare h uuid;
begin
  if auth.uid() is null then raise exception 'Faça login'; end if;
  if exists(select 1 from members where user_id=auth.uid()) then raise exception 'Você já tem uma casa'; end if;
  select id into h from households where code=lower(trim(invite));
  if h is null then raise exception 'Código inválido'; end if;
  if exists(select 1 from members where household=h and slot='ela') then raise exception 'Esta casa já tem duas pessoas'; end if;
  insert into members(user_id,household,slot,name) values(auth.uid(),h,'ela',nick);
end $$;

alter publication supabase_realtime add table public.items;

-- Lembretes (dez/2026). Se a sua base já existia antes disso, rode só estas duas linhas:
-- alter table items drop constraint items_kind_check;
-- alter table items add constraint items_kind_check check (kind in ('task','rot','note'));

-- Regra de acesso (dez/2026). Se a sua base já existia antes disso, rode só estas duas linhas:
-- alter policy mem_upd on members using (user_id=auth.uid())
--   with check (user_id=auth.uid() and household=my_household());

-- Hora de criação (jan/2027). Se a sua base já existia antes disso, rode só estas duas linhas
-- (em duas etapas, para os itens antigos ficarem sem hora em vez de ganharem a hora de agora):
-- alter table items add column created_at timestamptz;
-- alter table items alter column created_at set default now();
