-- ══════════════════════════════════════════════════════════════════
-- 18 · Conferência diária de prazos: quem conferiu os prazos judiciais
--      e extrajudiciais de cada dia, e a que horas. Basta uma pessoa
--      por dia; se outra também conferir, fica registrado em nome dela.
-- ══════════════════════════════════════════════════════════════════
create table if not exists public.conferencias_prazos (
  id           uuid primary key default gen_random_uuid(),
  dia          date not null,
  pessoa_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  pessoa_nome  text,
  conferido_em timestamptz not null default now(),
  constraint conferencias_prazos_unica unique (dia, pessoa_id)
);

create index if not exists conferencias_prazos_dia_idx on public.conferencias_prazos (dia desc);

alter table public.conferencias_prazos enable row level security;
revoke all on public.conferencias_prazos from anon;
grant select, insert, delete on public.conferencias_prazos to authenticated;
drop policy if exists equipe_conferencias_ver on public.conferencias_prazos;
create policy equipe_conferencias_ver on public.conferencias_prazos for select to authenticated using (public.is_membro());
drop policy if exists equipe_conferencias_registrar on public.conferencias_prazos;
create policy equipe_conferencias_registrar on public.conferencias_prazos for insert to authenticated with check (public.is_membro() and pessoa_id = auth.uid());
drop policy if exists equipe_conferencias_desfazer on public.conferencias_prazos;
create policy equipe_conferencias_desfazer on public.conferencias_prazos for delete to authenticated using (public.is_membro() and pessoa_id = auth.uid() and dia = (now() at time zone 'America/Sao_Paulo')::date);
