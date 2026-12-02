create or replace function public.handle_new_connectly_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  safe_display_name text;
begin
  safe_display_name := nullif(btrim(coalesce(new.raw_user_meta_data ->> 'display_name', '')), '');
  if safe_display_name is null then
    safe_display_name := nullif(split_part(coalesce(new.email, ''), '@', 1), '');
  end if;
  if safe_display_name is null or char_length(safe_display_name) < 2 then
    safe_display_name := 'Connectly member';
  end if;
  insert into public.profiles (id, display_name)
  values (new.id, left(safe_display_name, 40))
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.handle_new_connectly_user() from public, anon, authenticated;
