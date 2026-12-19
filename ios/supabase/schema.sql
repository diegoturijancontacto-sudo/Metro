-- Ejecuta este archivo en Supabase SQL Editor.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  nombre text not null,
  fecha_nacimiento date not null check (fecha_nacimiento <= current_date),
  genero text not null,
  estado_civil text not null,
  ciudad text not null,
  ocupacion text not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  station_id text not null,
  tipo text not null check (tipo in ('Bloqueo', 'Cierre inesperado', 'Malas condiciones', 'Otro')),
  descripcion text check (char_length(descripcion) <= 500),
  created_at timestamptz not null default now()
);
create index if not exists reports_created_at_idx on public.reports (created_at desc);
create index if not exists reports_station_id_idx on public.reports (station_id);

alter table public.profiles enable row level security;
alter table public.reports enable row level security;
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own" on public.profiles for select to authenticated using (auth.uid() = id);
drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles for insert to authenticated with check (auth.uid() = id);
drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

-- Los reportes son públicos y anónimos para lectura. user_id nunca se incluye en el SELECT de la app.
drop policy if exists "reports_read_anonymous" on public.reports;
create policy "reports_read_anonymous" on public.reports for select to authenticated using (true);
drop policy if exists "reports_insert_own" on public.reports;
create policy "reports_insert_own" on public.reports for insert to authenticated with check (auth.uid() = user_id);

grant select, insert, update on public.profiles to authenticated;
revoke select on public.reports from authenticated;
grant select (id, station_id, tipo, descripcion, created_at) on public.reports to authenticated;
grant insert on public.reports to authenticated;
