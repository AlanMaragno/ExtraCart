-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — ETAPA 6: QUADRO DE TAREFAS (CARDS ENTRE A EQUIPE)
-- ════════════════════════════════════════════════════════════════
do $$
declare t text;
begin
  select format_type(a.atttypid, a.atttypmod) into t
  from pg_attribute a where a.attrelid = 'public.processos'::regclass and a.attname = 'id';
  execute format($f$
    create table if not exists public.tarefas (
      id               uuid primary key default gen_random_uuid(),
      titulo           text not null,
      descricao        text,
      status           text not null default 'a_fazer' check (status in ('a_fazer','fazendo','aguardando','concluido')),
      prioridade       text not null default 'normal' check (prioridade in ('baixa','normal','alta','urgente')),
      prazo            date,
      responsavel_id   uuid references auth.users(id) on delete set null,
      responsavel_nome text,
      criado_por_id    uuid default auth.uid() references auth.users(id) on delete set null,
      criado_por_nome  text,
      processo_id      %1$s references public.processos(id) on delete set null,
      judicial_id      uuid references public.processos_judiciais(id) on delete set null,
      prazo_id         uuid references public.prazos(id) on delete set null,
      cliente_id       uuid references public.clientes(id) on delete set null,
      ordem            double precision not null default extract(epoch from now()),
      visto            boolean not null default false,
      notificado       boolean not null default false,
      concluido_em     timestamptz,
      created_at       timestamptz not null default now(),
      updated_at       timestamptz not null default now()
    )$f$, t);
end $$;

create table if not exists public.tarefa_comentarios (
  id         uuid primary key default gen_random_uuid(),
  tarefa_id  uuid not null references public.tarefas(id) on delete cascade,
  autor_id   uuid default auth.uid() references auth.users(id) on delete set null,
  autor_nome text,
  texto      text not null,
  created_at timestamptz not null default now()
);
create index if not exists tarefas_resp_idx on public.tarefas (responsavel_id, status);
create index if not exists tarefa_coment_idx on public.tarefa_comentarios (tarefa_id, created_at);

alter table public.tarefas enable row level security;
alter table public.tarefa_comentarios enable row level security;
revoke all on public.tarefas, public.tarefa_comentarios from anon;
grant select, insert, update, delete on public.tarefas, public.tarefa_comentarios to authenticated;
drop policy if exists equipe_tarefas on public.tarefas;
drop policy if exists equipe_tarefa_coment on public.tarefa_comentarios;
create policy equipe_tarefas on public.tarefas for all to authenticated using (public.is_membro()) with check (public.is_membro());
create policy equipe_tarefa_coment on public.tarefa_comentarios for all to authenticated using (public.is_membro()) with check (public.is_membro());

-- e-mail de cada pessoa (para o aviso de tarefa nova)
alter table public.perfis add column if not exists email_avisos text;
update public.perfis set email_avisos = email where email_avisos is null;
