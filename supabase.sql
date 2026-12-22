-- Bolao da familia: cole tudo no SQL Editor do Supabase e clique em Run.
-- ANTES: troque os dois textos TROQUE-... la no final.
create table if not exists bolao (id text primary key, data jsonb not null default '{}');
create table if not exists bolao_chaves (nome text primary key, hash text not null);
alter table bolao enable row level security;
alter table bolao_chaves enable row level security;
revoke all on bolao, bolao_chaves from anon, authenticated;

create or replace function bolao_ok(n text, s text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from bolao_chaves
    where nome = n and hash = encode(sha256(convert_to(coalesce(s,''),'utf8')),'hex'))
$$;
revoke execute on function bolao_ok(text,text) from public, anon, authenticated;

-- Familia: ler tudo (com o codigo)
create or replace function bolao_ler(codigo text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not bolao_ok('familia', codigo) then perform pg_sleep(0.5); raise exception 'codigo'; end if;
  return coalesce((select jsonb_object_agg(id, data) from bolao), '{}');
end $$;

-- Familia: gravar so os numeros de um participante, e so enquanto os palpites estao abertos
create or replace function bolao_palpite(codigo text, pid text, nums int[]) returns void
language plpgsql security definer set search_path = public as $$
declare cfg jsonb;
begin
  if not bolao_ok('familia', codigo) then perform pg_sleep(0.5); raise exception 'codigo'; end if;
  select data into cfg from bolao where id = 'config' for share;
  if coalesce((cfg->>'fechado')::boolean, false) then raise exception 'fechado'; end if;
  if pid = 'config' or nums is null or coalesce(cardinality(nums),0) > coalesce((cfg->>'max')::int, 6)
     or exists (select 1 from unnest(nums) x where x is null or x not between 1 and 60)
     or (select count(distinct x) from unnest(nums) x) <> cardinality(nums)
  then raise exception 'numeros'; end if;
  update bolao set data = data || jsonb_build_object('nums', to_jsonb(nums)) where id = pid;
  if not found then raise exception 'participante'; end if;
end $$;

-- Organizadora: criar, alterar ou remover (patch nulo remove; pid nulo so testa a senha)
create or replace function bolao_admin(senha text, pid text default null, patch jsonb default null) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not bolao_ok('admin', senha) then perform pg_sleep(0.5); raise exception 'senha'; end if;
  if pid is null then return true; end if;
  if patch is null then delete from bolao where id = pid and id <> 'config';
  else insert into bolao values (pid, patch) on conflict (id) do update set data = bolao.data || excluded.data; end if;
  return true;
end $$;
grant execute on function bolao_ler(text), bolao_palpite(text,text,int[]), bolao_admin(text,text,jsonb) to anon;

-- Suas senhas. Rode de novo este trecho para trocar.
insert into bolao_chaves values
  ('familia', encode(sha256(convert_to('TROQUE-CODIGO-DA-FAMILIA','utf8')),'hex')),
  ('admin',   encode(sha256(convert_to('TROQUE-SENHA-DA-ORGANIZADORA','utf8')),'hex'))
on conflict (nome) do update set hash = excluded.hash;
