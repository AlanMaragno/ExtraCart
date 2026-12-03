-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — ETAPA 7: SALDO EM CONTA (somente administrador)
-- Cada linha é um saldo informado (conferido no banco) numa data.
-- O sistema parte do último saldo informado e soma/subtrai as baixas posteriores.
-- ════════════════════════════════════════════════════════════════
create table if not exists public.saldo_conta (
  id         uuid primary key default gen_random_uuid(),
  data       date not null,
  valor      numeric(12,2) not null,
  observacao text,
  created_at timestamptz not null default now()
);
alter table public.saldo_conta enable row level security;
revoke all on public.saldo_conta from anon;
grant select, insert, update, delete on public.saldo_conta to authenticated;
drop policy if exists admin_saldo on public.saldo_conta;
create policy admin_saldo on public.saldo_conta for all to authenticated using (public.is_admin()) with check (public.is_admin());
