-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — AGENDA DE ATENDIMENTOS, BOLETOS/GUIAS E PROPOSTAS
-- ════════════════════════════════════════════════════════════════
do $$
declare t text;
begin
  select format_type(a.atttypid, a.atttypmod) into t
  from pg_attribute a where a.attrelid = 'public.processos'::regclass and a.attname = 'id';

  -- Atendimentos / consultas
  execute format($f$
    create table if not exists public.atendimentos (
      id              uuid primary key default gen_random_uuid(),
      data            date not null,
      hora            time,
      duracao_min     integer default 60,
      cliente         text not null,
      cliente_id      uuid references public.clientes(id) on delete set null,
      telefone        text,
      tipo            text not null default 'Consulta',
      modalidade      text default 'Presencial',
      assunto         text,
      responsavel_id  uuid references auth.users(id) on delete set null,
      responsavel_nome text,
      status          text not null default 'agendado' check (status in ('agendado','realizado','cancelado','faltou')),
      anotacoes       text,
      processo_id     %1$s references public.processos(id) on delete set null,
      judicial_id     uuid references public.processos_judiciais(id) on delete set null,
      gcal_id         text,
      criado_por_nome text,
      created_at      timestamptz not null default now(),
      updated_at      timestamptz not null default now()
    )$f$, t);

  -- Boletos de depósito judicial / guias a emitir e enviar ao cliente
  execute format($f$
    create table if not exists public.boletos (
      id              uuid primary key default gen_random_uuid(),
      descricao       text not null,
      valor           numeric(12,2),
      data_emitir     date not null,
      vencimento      date,
      parcela         text,
      grupo           uuid,
      status          text not null default 'a_emitir' check (status in ('a_emitir','emitido','enviado','pago','cancelado')),
      emitido_em      timestamptz,
      enviado_em      timestamptz,
      link            text,
      observacoes     text,
      cliente         text,
      processo_id     %1$s references public.processos(id) on delete cascade,
      judicial_id     uuid references public.processos_judiciais(id) on delete cascade,
      notificado      boolean not null default false,
      created_at      timestamptz not null default now(),
      updated_at      timestamptz not null default now()
    )$f$, t);
end $$;

-- Propostas de honorários (o arquivo é gerado no OneDrive pela rotina automática)
create table if not exists public.propostas (
  id                 uuid primary key default gen_random_uuid(),
  numero             integer,
  cliente            text not null,
  cliente_id         uuid references public.clientes(id) on delete set null,
  tratamento         text,
  genero             text default 'o',
  area               text default 'imobiliária',
  servico            text not null,
  objeto             text,
  imovel             text,
  itens              text,
  exclusoes          text,
  honorarios_iniciais numeric(12,2),
  honorarios_exito   numeric(12,2),
  condicao_exito     text,
  forma_pagamento    text,
  validade_dias      integer default 10,
  status             text not null default 'gerar' check (status in ('gerar','gerando','gerada','erro','enviada','aceita','recusada')),
  erro               text,
  arquivo_nome       text,
  link_docx          text,
  link_pdf           text,
  atendimento_id     uuid references public.atendimentos(id) on delete set null,
  criado_por_nome    text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create index if not exists atendimentos_data_idx on public.atendimentos (data);
create index if not exists boletos_data_idx on public.boletos (data_emitir, status);

alter table public.atendimentos enable row level security;
alter table public.boletos enable row level security;
alter table public.propostas enable row level security;
revoke all on public.atendimentos, public.boletos, public.propostas from anon;
grant select, insert, update, delete on public.atendimentos, public.boletos, public.propostas to authenticated;
drop policy if exists equipe_atendimentos on public.atendimentos;
drop policy if exists equipe_boletos on public.boletos;
drop policy if exists equipe_propostas on public.propostas;
create policy equipe_atendimentos on public.atendimentos for all to authenticated using (public.is_membro()) with check (public.is_membro());
create policy equipe_boletos on public.boletos for all to authenticated using (public.is_membro()) with check (public.is_membro());
create policy equipe_propostas on public.propostas for all to authenticated using (public.is_membro()) with check (public.is_membro());
alter table public.propostas add column if not exists genero text default 'o';
alter table public.propostas add column if not exists area text default 'imobiliária';
