-- Migración gradual para una base que ya tiene profiles.edad.
-- Ejecuta primero este paso: agrega el campo nullable sin inventar fechas de nacimiento.
alter table public.profiles
  add column if not exists fecha_nacimiento date;

-- Después de publicar la app nueva, solicita fecha de nacimiento a cada usuario existente.
-- El frontend actualizado escribe profiles.fecha_nacimiento y deja edad sin usar.
-- Revisa cuántos perfiles faltan antes de hacer NOT NULL:
-- select count(*) as perfiles_pendientes from public.profiles where fecha_nacimiento is null;

-- Cuando perfiles_pendientes sea 0, ejecuta estos dos comandos:
-- alter table public.profiles alter column fecha_nacimiento set not null;
-- alter table public.profiles drop column edad;

alter table public.profiles
  drop constraint if exists profiles_fecha_nacimiento_check;
alter table public.profiles
  add constraint profiles_fecha_nacimiento_check check (fecha_nacimiento <= current_date) not valid;
alter table public.profiles
  validate constraint profiles_fecha_nacimiento_check;
