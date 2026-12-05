-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — ÍNDICE DAS PASTAS DO ONEDRIVE (para procurar e vincular)
-- ════════════════════════════════════════════════════════════════
create table if not exists public.pastas_onedrive (
  id         uuid primary key default gen_random_uuid(),
  grupo      text,
  nome       text not null,
  url        text not null unique,
  created_at timestamptz not null default now()
);
alter table public.pastas_onedrive enable row level security;
revoke all on public.pastas_onedrive from anon;
grant select, insert, update, delete on public.pastas_onedrive to authenticated;
drop policy if exists equipe_pastas on public.pastas_onedrive;
create policy equipe_pastas on public.pastas_onedrive for all to authenticated using (public.is_membro()) with check (public.is_membro());
