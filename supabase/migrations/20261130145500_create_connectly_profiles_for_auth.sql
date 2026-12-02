create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text,
  display_name text not null default 'Connectly member',
  bio text not null default '',
  avatar_path text,
  is_onboarded boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_username_format check (username is null or username ~ '^[a-z0-9_]{3,20}$'),
  constraint profiles_display_name_length check (char_length(display_name) between 2 and 40),
  constraint profiles_bio_length check (char_length(bio) <= 160)
);

create unique index if not exists profiles_username_lower_unique
  on public.profiles (lower(username)) where username is not null;
create index if not exists profiles_created_at_idx on public.profiles (created_at desc);

alter table public.profiles enable row level security;
drop policy if exists "Authenticated users can view profiles" on public.profiles;
create policy "Authenticated users can view profiles" on public.profiles
  for select to authenticated using (true);
drop policy if exists "Users can update their own profile" on public.profiles;
create policy "Users can update their own profile" on public.profiles
  for update to authenticated using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);
grant select, update on public.profiles to authenticated;
revoke all on public.profiles from anon;

create or replace function public.set_profile_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at = now(); return new; end;
$$;
drop trigger if exists set_profiles_updated_at on public.profiles;
create trigger set_profiles_updated_at before update on public.profiles
  for each row execute function public.set_profile_updated_at();

create or replace function public.handle_new_connectly_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare safe_display_name text;
begin
  safe_display_name := nullif(btrim(coalesce(new.raw_user_meta_data ->> 'display_name', '')), '');
  if safe_display_name is null then safe_display_name := nullif(split_part(coalesce(new.email, ''), '@', 1), ''); end if;
  if safe_display_name is null then safe_display_name := 'Connectly member'; end if;
  insert into public.profiles (id, display_name)
  values (new.id, left(safe_display_name, 40)) on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.handle_new_connectly_user() from public, anon, authenticated;
drop trigger if exists on_auth_user_created_connectly on auth.users;
create trigger on_auth_user_created_connectly after insert on auth.users
  for each row execute function public.handle_new_connectly_user();
