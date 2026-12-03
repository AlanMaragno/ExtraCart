-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — ETAPA 2: CONTROLE DE PRAZOS E ORIENTAÇÕES
-- ════════════════════════════════════════════════════════════════

do $$
declare t text;
begin
  select format_type(a.atttypid, a.atttypmod) into t
  from pg_attribute a where a.attrelid = 'public.processos'::regclass and a.attname = 'id';

  -- Controle de prazos (antiga planilha: Tabelionato, RI, Prefeituras, Órgãos, Escritório)
  execute format($f$
    create table if not exists public.prazos (
      id                  uuid primary key default gen_random_uuid(),
      area                text not null check (area in ('Tabelionato de Notas','Registro de Imóveis','Prefeituras','Órgãos Diversos','Escritório - Cliente')),
      cliente             text not null,
      servico             text,
      orgao               text,
      numero_protocolo    text,
      situacao_protocolo  text,
      data_protocolo      date,
      etapa               text,
      status              text,
      prioridade          text,
      prazo               date,
      prazo_obs           text,
      observacoes         text,
      link                text,
      responsavel         text,
      ultima_movimentacao date,
      finalizado          boolean not null default false,
      data_finalizacao    date,
      processo_id         %1$s references public.processos(id) on delete set null,
      importado           boolean not null default false,
      created_at          timestamptz not null default now(),
      updated_at          timestamptz not null default now()
    )$f$, t);

  -- Orientações passadas ao cliente (em processos ou em registros de prazo)
  execute format($f$
    create table if not exists public.orientacoes (
      id          uuid primary key default gen_random_uuid(),
      processo_id %1$s references public.processos(id) on delete cascade,
      prazo_id    uuid references public.prazos(id) on delete cascade,
      data        date not null default current_date,
      meio        text,
      texto       text not null,
      autor       text,
      created_at  timestamptz not null default now()
    )$f$, t);
end $$;

alter table public.andamentos add column if not exists prazo_id uuid references public.prazos(id) on delete set null;

create index if not exists prazos_area_idx on public.prazos (area, finalizado);
create index if not exists orientacoes_proc_idx on public.orientacoes (processo_id, data desc);
create index if not exists orientacoes_prazo_idx on public.orientacoes (prazo_id, data desc);

alter table public.prazos      enable row level security;
alter table public.orientacoes enable row level security;
revoke all on public.prazos, public.orientacoes from anon;
grant select, insert, update, delete on public.prazos, public.orientacoes to authenticated;

drop policy if exists equipe_prazos on public.prazos;
drop policy if exists equipe_orientacoes on public.orientacoes;
create policy equipe_prazos      on public.prazos      for all to authenticated using (public.is_membro()) with check (public.is_membro());
create policy equipe_orientacoes on public.orientacoes for all to authenticated using (public.is_membro()) with check (public.is_membro());
