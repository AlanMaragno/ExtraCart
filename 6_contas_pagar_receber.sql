-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — ETAPA 4: CONTAS A PAGAR E A RECEBER (somente administrador)
-- ════════════════════════════════════════════════════════════════
create table if not exists public.lancamentos (
  id             uuid primary key default gen_random_uuid(),
  tipo           text not null check (tipo in ('receber','pagar')),
  descricao      text not null,
  contraparte    text,
  cliente_id     uuid references public.clientes(id) on delete set null,
  categoria      text,
  valor          numeric(12,2) not null,
  vencimento     date not null,
  pago           boolean not null default false,
  data_pagamento date,
  forma          text,
  observacoes    text,
  contrato_id    uuid references public.contratos(id) on delete set null,
  recebimento_id uuid references public.recebimentos(id) on delete set null,
  grupo          uuid,
  parcela        text,
  created_at     timestamptz not null default now()
);
create index if not exists lancamentos_venc_idx on public.lancamentos (vencimento);

alter table public.lancamentos enable row level security;
revoke all on public.lancamentos from anon;
grant select, insert, update, delete on public.lancamentos to authenticated;
drop policy if exists admin_lancamentos on public.lancamentos;
create policy admin_lancamentos on public.lancamentos for all to authenticated using (public.is_admin()) with check (public.is_admin());
