-- Lançamentos condicionados (ex.: honorários pagos na finalização do processo)
alter table public.lancamentos add column if not exists suspenso boolean not null default false;
