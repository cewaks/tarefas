-- Integração com o Claude (MCP). Cole no Supabase: SQL Editor > New query > Run
-- Cada pessoa tem no máximo um token. Só o hash fica guardado.

create table api_tokens(
  user_id uuid primary key references auth.users on delete cascade,
  hash text unique not null,
  created_at timestamptz default now());
alter table api_tokens enable row level security; -- sem políticas: só a Edge Function (service role) lê

-- Gera (ou troca) o token de quem está logado e devolve o token em texto uma única vez
create function create_api_token() returns text language plpgsql security definer set search_path=public,extensions as $$
declare tok text;
begin
  if auth.uid() is null then raise exception 'Faça login'; end if;
  if not exists(select 1 from members where user_id=auth.uid()) then raise exception 'Crie ou entre em uma casa primeiro'; end if;
  tok := 'tf_' || encode(gen_random_bytes(24),'hex');
  insert into api_tokens(user_id,hash) values(auth.uid(),encode(digest(tok,'sha256'),'hex'))
    on conflict(user_id) do update set hash=excluded.hash, created_at=now();
  return tok;
end $$;

create function revoke_api_token() returns void language sql security definer set search_path=public as
$$ delete from api_tokens where user_id=auth.uid() $$;
