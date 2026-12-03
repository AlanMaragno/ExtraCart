-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — LIBERAR ACESSO DOS USUÁRIOS
-- Antes: Supabase → Authentication → Users → Add user → Create new user
--        (e-mail + senha forte, marcar "Auto Confirm User"), um para cada pessoa.
-- Depois: confira os e-mails abaixo e execute no SQL Editor.
-- ════════════════════════════════════════════════════════════════

-- Alan — administrador (vê a aba Administrativo)
insert into public.perfis (id, nome, email, papel)
select id, 'Alan', email, 'admin' from auth.users
where lower(email) = 'alanmaragno.adv@gmail.com'
on conflict (id) do update set papel = 'admin', ativo = true;

-- Bia — colaboradora (CONFIRA O E-MAIL DELA ANTES DE EXECUTAR)
insert into public.perfis (id, nome, email, papel)
select id, 'Beatriz', email, 'colaborador' from auth.users
where lower(email) = 'beatriz@maragno.adv.br'
on conflict (id) do update set papel = 'colaborador', ativo = true;

-- Conferência: deve listar as duas pessoas
select nome, email, papel, ativo from public.perfis order by papel;

-- Para bloquear alguém no futuro:
-- update public.perfis set ativo = false where email = 'email@exemplo.com';
