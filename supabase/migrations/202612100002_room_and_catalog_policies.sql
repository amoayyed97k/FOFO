-- FOFO follow-up: safe room participation and starter gift catalog.
-- Apply after 202612100001_social_commerce_foundation.sql.
insert into public.gifts(name, coin_price, is_active)
select seed.name, seed.coin_price, true
from (values
  ('وردة', 10::bigint),
  ('قلب', 25::bigint),
  ('نجمة', 50::bigint),
  ('تاج', 100::bigint)
) as seed(name, coin_price)
where not exists (select 1 from public.gifts);

drop policy if exists "admins manage vip plans" on public.vip_plans;
create policy "admins manage vip plans" on public.vip_plans
  for all to authenticated using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "admins manage gifts" on public.gifts;
create policy "admins manage gifts" on public.gifts
  for all to authenticated using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "room membership own or admin" on public.room_members;
create policy "room membership own or admin" on public.room_members
  for all to authenticated using (user_id = auth.uid() or public.is_admin())
  with check (user_id = auth.uid() or public.is_admin());

create or replace function public.join_room(p_room_id uuid) returns void
language plpgsql security definer set search_path = public
as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if not exists (select 1 from public.rooms where id = p_room_id and is_active = true) then
    raise exception 'Room is unavailable';
  end if;
  insert into public.room_members(room_id, user_id)
    values (p_room_id, v_user) on conflict (room_id, user_id) do nothing;
end;
$$;

create or replace function public.leave_room(p_room_id uuid) returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  delete from public.room_members where room_id = p_room_id and user_id = auth.uid();
end;
$$;

revoke all on function public.join_room(uuid) from public, anon;
revoke all on function public.leave_room(uuid) from public, anon;
grant execute on function public.join_room(uuid) to authenticated;
grant execute on function public.leave_room(uuid) to authenticated;
