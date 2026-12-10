-- FOFO: repair private voice-room Broadcast authorization.
-- Existing room/seat records are preserved. This only replaces the two
-- Realtime policies that authorize reading and sending voice signaling.
begin;

drop policy if exists "FOFO voice members can read" on realtime.messages;
drop policy if exists "fofo voice signaling members" on realtime.messages;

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
      from public.rooms as r
      where r.id = substring(realtime.topic() from 12)::uuid
        and (
          r.owner_id = (select auth.uid())
          or exists (
            select 1
            from public.room_seats as s
            where s.seat_room_id = r.id
              and s.user_id = (select auth.uid())
          )
        )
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
      from public.rooms as r
      where r.id = substring(realtime.topic() from 12)::uuid
        and (
          r.owner_id = (select auth.uid())
          or exists (
            select 1
            from public.room_seats as s
            where s.seat_room_id = r.id
              and s.user_id = (select auth.uid())
          )
        )
    )
    else false
  end
);

commit;
