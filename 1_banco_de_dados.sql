-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — ETAPA 1: SEGURANÇA, ANDAMENTOS E FINANCEIRO
-- Executar UMA vez no Supabase: SQL Editor → New query → colar → Run
-- Pode ser executado novamente sem duplicar nada.
-- ════════════════════════════════════════════════════════════════

-- 1. PERFIS (quem pode acessar o sistema e com qual papel)
create table if not exists public.perfis (
  id         uuid primary key references auth.users(id) on delete cascade,
  nome       text not null,
  email      text not null unique,
  papel      text not null default 'colaborador' check (papel in ('admin','colaborador')),
  ativo      boolean not null default true,
  created_at timestamptz not null default now()
);

create or replace function public.is_membro() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis where id = auth.uid() and ativo);
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis where id = auth.uid() and ativo and papel = 'admin');
$$;

-- 2. NOVOS CAMPOS NO PROCESSO
alter table public.processos add column if not exists pasta_onedrive text;
alter table public.processos add column if not exists matricula text;

-- 3. ANDAMENTOS (anotações manuais e e-mails recebidos)
do $$
declare t text;
begin
  select format_type(a.atttypid, a.atttypmod) into t
  from pg_attribute a
  where a.attrelid = 'public.processos'::regclass and a.attname = 'id';

  execute format($f$
    create table if not exists public.andamentos (
      id            uuid primary key default gen_random_uuid(),
      processo_id   %1$s references public.processos(id) on delete cascade,
      data          timestamptz not null default now(),
      origem        text not null default 'manual' check (origem in ('manual','email','sistema')),
      titulo        text,
      texto         text,
      remetente     text,
      gmail_id      text unique,
      gmail_link    text,
      conferido     boolean not null default false,
      conferido_por text,
      conferido_em  timestamptz,
      autor         text,
      created_at    timestamptz not null default now()
    )$f$, t);

  execute format($f$
    create table if not exists public.contratos (
      id              uuid primary key default gen_random_uuid(),
      processo_id     %1$s references public.processos(id) on delete set null,
      cliente         text not null,
      descricao       text,
      data_contrato   date,
      valor_total     numeric(12,2) not null default 0,
      forma_pagamento text,
      observacoes     text,
      created_at      timestamptz not null default now()
    )$f$, t);
end $$;

create index if not exists andamentos_processo_idx on public.andamentos (processo_id, data desc);
create index if not exists andamentos_pendentes_idx on public.andamentos (conferido) where conferido = false;

-- 4. FINANCEIRO (somente administrador)
create table if not exists public.recebimentos (
  id          uuid primary key default gen_random_uuid(),
  contrato_id uuid not null references public.contratos(id) on delete cascade,
  data        date not null default current_date,
  valor       numeric(12,2) not null,
  forma       text,
  observacao  text,
  created_at  timestamptz not null default now()
);

create table if not exists public.despesas (
  id             uuid primary key default gen_random_uuid(),
  contrato_id    uuid not null references public.contratos(id) on delete cascade,
  data           date not null default current_date,
  descricao      text not null,
  valor          numeric(12,2) not null,
  reembolsavel   boolean not null default true,
  reembolsado    boolean not null default false,
  data_reembolso date,
  created_at     timestamptz not null default now()
);

-- 5. REMOVE QUALQUER REGRA DE ACESSO ANTIGA (inclusive acesso público)
do $$
declare r record;
begin
  for r in
    select policyname, tablename from pg_policies
    where schemaname = 'public'
      and tablename in ('usuarios','processos','etapas','andamentos','perfis','contratos','recebimentos','despesas')
  loop
    execute format('drop policy if exists %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

-- 6. LIGA A PROTEÇÃO EM TODAS AS TABELAS
alter table public.usuarios     enable row level security;
alter table public.processos    enable row level security;
alter table public.etapas       enable row level security;
alter table public.andamentos   enable row level security;
alter table public.perfis       enable row level security;
alter table public.contratos    enable row level security;
alter table public.recebimentos enable row level security;
alter table public.despesas     enable row level security;

-- Visitante sem login não acessa nada
revoke all on public.usuarios, public.processos, public.etapas, public.andamentos,
              public.perfis, public.contratos, public.recebimentos, public.despesas from anon;

-- Tabela antiga de senhas: ninguém acessa pelo site (pode ser apagada depois)
revoke all on public.usuarios from authenticated;

grant select, insert, update, delete on public.processos, public.etapas, public.andamentos,
      public.contratos, public.recebimentos, public.despesas to authenticated;
grant select on public.perfis to authenticated;

-- 7. REGRAS: equipe acessa processos; só o administrador acessa o financeiro
create policy equipe_processos  on public.processos  for all to authenticated using (public.is_membro()) with check (public.is_membro());
create policy equipe_etapas     on public.etapas     for all to authenticated using (public.is_membro()) with check (public.is_membro());
create policy equipe_andamentos on public.andamentos for all to authenticated using (public.is_membro()) with check (public.is_membro());
create policy equipe_perfis     on public.perfis     for select to authenticated using (public.is_membro());

create policy admin_contratos    on public.contratos    for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy admin_recebimentos on public.recebimentos for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy admin_despesas     on public.despesas     for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Pronto. Agora execute o arquivo 2_usuarios.sql (depois de criar os logins).
