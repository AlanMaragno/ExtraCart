-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — PRAZO JUDICIAL CONCLUÍDO
-- Registra quando e por quem o prazo do processo judicial foi cumprido.
-- Prazo concluído sai dos vencidos, do painel de prazos e dos alertas.
-- ════════════════════════════════════════════════════════════════
alter table public.processos_judiciais add column if not exists prazo_concluido_em  timestamptz;
alter table public.processos_judiciais add column if not exists prazo_concluido_por text;
