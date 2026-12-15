-- ════════════════════════════════════════════════════════════════
-- CONTROLE EXTRAJUDICIAL — 15: DESPESAS LANÇADAS NO PROCESSO
-- A equipe lança despesas a ressarcir no card do processo.
-- Cada pessoa vê as que lançou; o administrador vê todas.
-- Pode ser executado de novo sem duplicar nada.
-- ════════════════════════════════════════════════════════════════

alter table public.despesas alter column contrato_id drop not null;
alter table public.despesas add column if not exists processo_id uuid references public.processos(id) on delete set null;
alter table public.despesas add column if not exists judicial_id uuid references public.processos_judiciais(id) on delete set null;
alter table public.despesas add column if not exists created_by uuid default auth.uid() references auth.users(id) on delete set null;

-- despesas antigas: herdam o processo do contrato
update public.despesas d set processo_id = c.processo_id
  from public.contratos c
 where d.contrato_id = c.id and d.processo_id is null and c.processo_id is not null;

create index if not exists despesas_processo_idx on public.despesas (processo_id);
create index if not exists despesas_judicial_idx on public.despesas (judicial_id);

-- ao lançar no processo, liga ao contrato do cliente (se existir)
create or replace function public.despesa_vincula_contrato() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    new.contrato_id := null;
    new.reembolsado := false;
    new.data_reembolso := null;
    new.created_by := auth.uid();
  end if;
  if new.contrato_id is null and new.processo_id is not null then
    select id into new.contrato_id from public.contratos
     where processo_id = new.processo_id order by created_at desc limit 1;
  end if;
  if new.processo_id is null and new.contrato_id is not null then
    select processo_id into new.processo_id from public.contratos where id = new.contrato_id;
  end if;
  return new;
end $$;

drop trigger if exists trg_despesa_contrato on public.despesas;
create trigger trg_despesa_contrato before insert on public.despesas
  for each row execute function public.despesa_vincula_contrato();

-- contrato criado depois: puxa as despesas já lançadas no processo
create or replace function public.contrato_vincula_despesas() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.processo_id is not null then
    update public.despesas set contrato_id = new.id
     where processo_id = new.processo_id and contrato_id is null;
  end if;
  return new;
end $$;

drop trigger if exists trg_contrato_despesas on public.contratos;
create trigger trg_contrato_despesas after insert or update of processo_id on public.contratos
  for each row execute function public.contrato_vincula_despesas();

-- regras de acesso
drop policy if exists admin_despesas on public.despesas;
drop policy if exists despesas_admin on public.despesas;
drop policy if exists despesas_membro_ler on public.despesas;
drop policy if exists despesas_membro_incluir on public.despesas;
drop policy if exists despesas_membro_excluir on public.despesas;

create policy despesas_admin on public.despesas for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy despesas_membro_ler on public.despesas for select to authenticated
  using (public.is_membro() and created_by = auth.uid());
create policy despesas_membro_incluir on public.despesas for insert to authenticated
  with check (public.is_membro() and created_by = auth.uid() and reembolsado = false
              and (processo_id is not null or judicial_id is not null));
create policy despesas_membro_excluir on public.despesas for delete to authenticated
  using (public.is_membro() and created_by = auth.uid() and reembolsado = false);

grant select, insert, delete on public.despesas to authenticated;

select column_name from information_schema.columns
 where table_schema = 'public' and table_name = 'despesas' and column_name in ('processo_id','judicial_id','created_by')
 order by column_name;
