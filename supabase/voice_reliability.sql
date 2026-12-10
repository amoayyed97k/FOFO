-- FOFO voice room membership and private signaling authorization.
create or replace function public.join_voice_room(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner uuid;
  v_active boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if exists(select 1 from public.profiles where id=auth.uid() and is_banned=true) then
    raise exception 'Account suspended';
  end if;
  select owner_id,is_active into v_owner,v_active
  from public.rooms where id=p_room_id;
  if not found or v_active is distinct from true then
    raise exception 'Room unavailable';
  end if;
  insert into public.room_members(room_id,user_id,role)
  values(p_room_id,auth.uid(),case when v_owner=auth.uid() then 'host' else 'listener' end)
  on conflict(room_id,user_id) do nothing;
end;
$$;
revoke all on function public.join_voice_room(uuid) from public,anon;
grant execute on function public.join_voice_room(uuid) to authenticated;

-- Validate the topic UUID before casting it; only current room members can signal.
drop policy if exists "fofo voice signaling members" on realtime.messages;
create policy "fofo voice signaling members" on realtime.messages
for all to authenticated
using (
  extension = 'broadcast'
  and realtime.topic() ~ '^fofo-voice-[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  and exists (
    select 1 from public.room_members rm
    where rm.room_id = substring(realtime.topic() from 12)::uuid
      and rm.user_id = auth.uid()
  )
)
with check (
  extension = 'broadcast'
  and realtime.topic() ~ '^fofo-voice-[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  and exists (
    select 1 from public.room_members rm
    where rm.room_id = substring(realtime.topic() from 12)::uuid
      and rm.user_id = auth.uid()
  )
);
