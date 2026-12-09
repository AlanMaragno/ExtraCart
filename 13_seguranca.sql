-- ══════════════════════════════════════════════════════════════════
-- 13 · Segurança: quem ativou a verificação em duas etapas só vê dados
--      depois de digitar o código (sessão de nível aal2).
--      Quem ainda não ativou continua entrando só com a senha.
-- ══════════════════════════════════════════════════════════════════
create or replace function public.mfa_ok() returns boolean
language sql stable security definer set search_path = public, auth as $$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
      or not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified');
$$;

create or replace function public.is_membro() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis where id = auth.uid() and ativo) and public.mfa_ok();
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis where id = auth.uid() and ativo and papel = 'admin') and public.mfa_ok();
$$;

-- apagar mensagem do chat também exige o código
drop policy if exists chat_apagar on public.mensagens;
create policy chat_apagar on public.mensagens for delete to authenticated using (autor_id = auth.uid() and public.is_membro());

revoke execute on function public.mfa_ok() from anon;

-- conferência: tabelas do sistema sem proteção por linha (deve voltar vazio)
select c.relname as tabela_sem_rls
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity;
