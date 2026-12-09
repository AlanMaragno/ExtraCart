-- ══════════════════════════════════════════════════════════════════
-- 15 · Agenda fechada: períodos em que uma pessoa não atende
--      (viagem, férias, audiência fora etc.). Aparece colorido na
--      agenda semanal e na visão do mês, e o sistema avisa antes de
--      marcar atendimento para quem está com a agenda fechada.
-- ══════════════════════════════════════════════════════════════════
create table if not exists public.agenda_bloqueios (
  id              uuid primary key default gen_random_uuid(),
  pessoa_id       uuid not null references auth.users(id) on delete cascade,
  pessoa_nome     text,
  inicio          date not null,
  fim             date not null,
  motivo          text,
  criado_por_nome text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  constraint agenda_bloqueios_periodo check (fim >= inicio)
);

create index if not exists agenda_bloqueios_periodo_idx on public.agenda_bloqueios (inicio, fim);

alter table public.agenda_bloqueios enable row level security;
revoke all on public.agenda_bloqueios from anon;
grant select, insert, update, delete on public.agenda_bloqueios to authenticated;
drop policy if exists equipe_agenda_bloqueios on public.agenda_bloqueios;
create policy equipe_agenda_bloqueios on public.agenda_bloqueios for all to authenticated using (public.is_membro()) with check (public.is_membro());
