-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — PRAZO EXTRAJUDICIAL CONCLUÍDO
-- Mesmo botão do judicial: no Controle de prazos (tabela prazos) e no
-- prazo final do procedimento (tabela processos).
-- ════════════════════════════════════════════════════════════════
alter table public.prazos    add column if not exists prazo_concluido_em  timestamptz;
alter table public.prazos    add column if not exists prazo_concluido_por text;
alter table public.processos add column if not exists prazo_concluido_em  timestamptz;
alter table public.processos add column if not exists prazo_concluido_por text;
