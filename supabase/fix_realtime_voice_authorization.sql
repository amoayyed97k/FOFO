-- FOFO: repair private voice-room Broadcast authorization.
-- The voice client calls join_voice_room(), which records membership in
-- public.room_members (not room_seats). Existing rooms and seats are untouched.
begin;

drop policy if exists "FOFO voice members can read" on realtime.messages;
drop policy if exists "fofo voice signaling members" on realtime.messages;
drop policy if exists "FOFO voice members can send signaling" on realtime.messages;

create policy "FOFO voice members can read"
on realtime.messages
for select
to authenticated
using (
  extension = 'broadcast'
  and case
    when realtime.topic() ~ '^fofo-voice-[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
    then exists (
      select 1
      from public.room_members as rm
      where rm.room_id = substring(realtime.topic() from 12)::uuid
        and rm.user_id = (select auth.uid())
    )
    else false
  end
);

create policy "FOFO voice members can send signaling"
on realtime.messages
for insert
to authenticated
with check (
  extension = 'broadcast'
  and case
    when realtime.topic() ~ '^fofo-voice-[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
    then exists (
      select 1
      from public.room_members as rm
      where rm.room_id = substring(realtime.topic() from 12)::uuid
        and rm.user_id = (select auth.uid())
    )
    else false
  end
);

commit;
