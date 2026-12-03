-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — ETAPA 5: PROCESSOS JUDICIAIS E PASTAS DO ONEDRIVE
-- ════════════════════════════════════════════════════════════════
alter table public.clientes add column if not exists pasta_onedrive text;

create table if not exists public.processos_judiciais (
  id              uuid primary key default gen_random_uuid(),
  cliente_id      uuid references public.clientes(id) on delete set null,
  cliente         text not null,
  numero_cnj      text,
  classe          text,
  tribunal        text,
  vara            text,
  polo            text,
  parte_contraria text,
  fase            text,
  prazo           date,
  prazo_descricao text,
  responsavel     text,
  link            text,
  pasta_onedrive  text,
  observacoes     text,
  situacao        text not null default 'Ativo' check (situacao in ('Ativo','Suspenso','Finalizado')),
  importado       boolean not null default false,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index if not exists judiciais_cliente_idx on public.processos_judiciais (cliente_id);
alter table public.andamentos  add column if not exists judicial_id uuid references public.processos_judiciais(id) on delete cascade;
alter table public.orientacoes add column if not exists judicial_id uuid references public.processos_judiciais(id) on delete cascade;

alter table public.processos_judiciais enable row level security;
revoke all on public.processos_judiciais from anon;
grant select, insert, update, delete on public.processos_judiciais to authenticated;
drop policy if exists equipe_judiciais on public.processos_judiciais;
create policy equipe_judiciais on public.processos_judiciais for all to authenticated using (public.is_membro()) with check (public.is_membro());
