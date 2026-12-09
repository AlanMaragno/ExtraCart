-- ══════════════════════════════════════════════════════════════════
-- 14 · CRM de propostas: acompanhamento de envio, retorno e fechamento
-- ══════════════════════════════════════════════════════════════════
alter table public.propostas add column if not exists enviada_em    date;
alter table public.propostas add column if not exists retorno_em    date;
alter table public.propostas add column if not exists fechada_em    date;
alter table public.propostas add column if not exists valor_fechado numeric(12,2);
alter table public.propostas add column if not exists motivo_perda  text;
alter table public.propostas add column if not exists telefone      text;
alter table public.propostas add column if not exists crm_obs       text;
alter table public.propostas add column if not exists origem        text not null default 'sistema';

-- nova etapa "em negociação" e propostas lançadas à mão (feitas fora do sistema)
alter table public.propostas drop constraint if exists propostas_status_check;
alter table public.propostas add constraint propostas_status_check
  check (status in ('gerar','gerando','gerada','erro','enviada','negociacao','aceita','recusada'));
alter table public.propostas alter column objeto drop not null;
alter table public.propostas alter column honorarios_iniciais drop not null;

create index if not exists propostas_status_idx on public.propostas (status, retorno_em);
