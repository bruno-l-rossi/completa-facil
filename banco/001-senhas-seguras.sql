-- Completa Fácil: senhas guardadas com bcrypt e conferidas só no servidor.
-- Rodar 1 vez no SQL Editor do Supabase, antes de publicar o index.html novo.
-- Rodar de novo é seguro: senha já convertida não muda. Ninguém perde a conta.

begin;

create extension if not exists pgcrypto with schema extensions;

-- 1. O navegador deixa de ler e gravar a tabela de contas.
--    Sobra só o que a tela de Matches usa: id e nome de usuário.
revoke all on table public.usuarios from public, anon, authenticated;
revoke all (senha_hash) on table public.usuarios from public, anon, authenticated;
grant select (id, username) on table public.usuarios to anon, authenticated;

-- 2. Converte as senhas atuais (base64 do btoa) em bcrypt.
update public.usuarios
   set senha_hash = extensions.crypt(
         convert_from(decode(senha_hash, 'base64'), 'LATIN1'),
         extensions.gen_salt('bf', 10))
 where senha_hash !~ '^\$2[abxy]\$';

-- 3. Login: devolve a conta só se a senha bater.
create or replace function public.entrar(p_usuario text, p_senha text)
returns table (id uuid, username text)
language sql stable security definer set search_path = ''
as $$
  select u.id, u.username
    from public.usuarios u
   where u.username = p_usuario
     and u.senha_hash = extensions.crypt(p_senha, u.senha_hash);
$$;

-- 4. Cadastro, com as mesmas regras da tela.
create or replace function public.criar_conta(p_usuario text, p_senha text)
returns table (id uuid, username text)
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_column
begin
  if p_usuario is null or p_usuario !~ '^[a-z0-9-]{3,20}$' then
    raise exception 'usuario_invalido';
  end if;
  if p_senha is null or length(p_senha) < 6 or octet_length(p_senha) > 72 then
    raise exception 'senha_invalida';
  end if;
  return query
    insert into public.usuarios (username, senha_hash)
    values (p_usuario, extensions.crypt(p_senha, extensions.gen_salt('bf', 10)))
    returning usuarios.id, usuarios.username;
exception when unique_violation then
  raise exception 'usuario_em_uso';
end;
$$;

revoke all on function public.entrar(text, text) from public;
revoke all on function public.criar_conta(text, text) from public;
grant execute on function public.entrar(text, text) to anon, authenticated;
grant execute on function public.criar_conta(text, text) to anon, authenticated;

commit;

notify pgrst, 'reload schema';
