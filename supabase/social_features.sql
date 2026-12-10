-- FOFO social platform expansion. No real-money settlement is enabled by this migration.
create table if not exists public.room_seats (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms(id) on delete cascade,
  seat_no smallint not null check(seat_no between 1 and 12),
  user_id uuid references public.profiles(id) on delete set null,
  is_muted boolean not null default false,
  updated_at timestamptz not null default now(),
  unique(room_id,seat_no),
  unique(room_id,user_id)
);
create table if not exists public.room_members (
  room_id uuid not null references public.rooms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'listener' check(role in ('host','moderator','listener')),
  joined_at timestamptz not null default now(),
  primary key(room_id,user_id)
);
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now()
);
create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key(conversation_id,user_id)
);
create table if not exists public.direct_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check(char_length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);
create table if not exists public.gift_events (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id),
  receiver_id uuid not null references public.profiles(id),
  gift_id uuid not null references public.gifts(id),
  room_id uuid references public.rooms(id) on delete set null,
  quantity integer not null default 1 check(quantity between 1 and 100),
  coins_spent bigint not null check(coins_spent>0),
  created_at timestamptz not null default now()
);
create table if not exists public.vip_memberships (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  tier text not null check(tier in ('vip1','vip2','vip3')),
  starts_at timestamptz not null default now(),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
alter table public.profiles add column if not exists is_banned boolean not null default false;
alter table public.profiles add column if not exists bio text;
alter table public.profiles add column if not exists last_seen_at timestamptz;
create index if not exists room_members_room_idx on public.room_members(room_id);
create index if not exists direct_messages_conversation_idx on public.direct_messages(conversation_id,created_at desc);
create index if not exists gift_events_receiver_idx on public.gift_events(receiver_id,created_at desc);
create index if not exists profiles_display_name_idx on public.profiles using gin(to_tsvector('simple',display_name));
alter table public.room_seats enable row level security;
alter table public.room_members enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.direct_messages enable row level security;
alter table public.gift_events enable row level security;
alter table public.vip_memberships enable row level security;
drop policy if exists "room seats read" on public.room_seats;
create policy "room seats read" on public.room_seats for select to authenticated using(true);
drop policy if exists "room members read" on public.room_members;
create policy "room members read" on public.room_members for select to authenticated using(true);
drop policy if exists "conversation members read own" on public.conversation_members;
create policy "conversation members read own" on public.conversation_members for select to authenticated using(user_id=auth.uid());
drop policy if exists "conversation create self" on public.conversations;
create policy "conversation create self" on public.conversations for insert to authenticated with check(true);
drop policy if exists "conversation members insert self" on public.conversation_members;
create policy "conversation members insert self" on public.conversation_members for insert to authenticated with check(user_id=auth.uid());
drop policy if exists "messages read participants" on public.direct_messages;
create policy "messages read participants" on public.direct_messages for select to authenticated using(exists(select 1 from public.conversation_members m where m.conversation_id=direct_messages.conversation_id and m.user_id=auth.uid()));
drop policy if exists "messages send participants" on public.direct_messages;
create policy "messages send participants" on public.direct_messages for insert to authenticated with check(sender_id=auth.uid() and exists(select 1 from public.conversation_members m where m.conversation_id=direct_messages.conversation_id and m.user_id=auth.uid()));
drop policy if exists "gift events read involved" on public.gift_events;
create policy "gift events read involved" on public.gift_events for select to authenticated using(sender_id=auth.uid() or receiver_id=auth.uid() or public.is_admin());
drop policy if exists "vip read own or admin" on public.vip_memberships;
create policy "vip read own or admin" on public.vip_memberships for select to authenticated using(user_id=auth.uid() or public.is_admin());

-- All seat allocation is serialized at the database level; this is seat state only, not live audio.
create or replace function public.take_room_seat(p_room_id uuid,p_seat_no smallint)
returns void language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if p_seat_no<1 or p_seat_no>12 then raise exception 'Invalid seat'; end if;
 insert into public.room_members(room_id,user_id,role) values(p_room_id,auth.uid(),'listener')
 on conflict(room_id,user_id) do nothing;
 insert into public.room_seats(room_id,seat_no,user_id) values(p_room_id,p_seat_no,auth.uid())
 on conflict(room_id,seat_no) do update set user_id=excluded.user_id,updated_at=now()
 where public.room_seats.user_id is null or public.room_seats.user_id=auth.uid();
 if not found then raise exception 'Seat is already occupied'; end if;
end $$;
revoke all on function public.take_room_seat(uuid,smallint) from public,anon;
grant execute on function public.take_room_seat(uuid,smallint) to authenticated;

create or replace function public.leave_room_seat(p_room_id uuid)
returns void language sql security definer set search_path=public as $$
 update public.room_seats set user_id=null,is_muted=false,updated_at=now()
 where room_id=p_room_id and user_id=auth.uid();
$$;
revoke all on function public.leave_room_seat(uuid) from public,anon;
grant execute on function public.leave_room_seat(uuid) to authenticated;

create or replace function public.send_virtual_gift(p_receiver_id uuid,p_gift_id uuid,p_quantity integer default 1,p_room_id uuid default null)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_price bigint; v_event uuid; v_total bigint; v_sender uuid:=auth.uid();
begin
 if v_sender is null then raise exception 'Authentication required'; end if;
 if p_receiver_id=v_sender then raise exception 'Cannot gift yourself'; end if;
 if p_quantity<1 or p_quantity>100 then raise exception 'Invalid quantity'; end if;
 select coin_price into v_price from public.gifts where id=p_gift_id and is_active=true;
 if v_price is null then raise exception 'Gift unavailable'; end if;
 v_total:=v_price*p_quantity;
 perform public.apply_wallet_delta(v_sender,-v_total,'virtual_gift_sent',gen_random_uuid()::text);
 insert into public.gift_events(sender_id,receiver_id,gift_id,room_id,quantity,coins_spent)
 values(v_sender,p_receiver_id,p_gift_id,p_room_id,p_quantity,v_total) returning id into v_event;
 return v_event;
end $$;
revoke all on function public.send_virtual_gift(uuid,uuid,integer,uuid) from public,anon;
grant execute on function public.send_virtual_gift(uuid,uuid,integer,uuid) to authenticated;

-- Only an existing super admin can promote/demote accounts or ban/unban users.
create or replace function public.admin_set_user_role(p_user_id uuid,p_role public.app_role)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='super_admin') then
   raise exception 'Super admin only';
 end if;
 update public.profiles set role=p_role where id=p_user_id;
 if not found then raise exception 'User not found'; end if;
end $$;
revoke all on function public.admin_set_user_role(uuid,public.app_role) from public,anon;
grant execute on function public.admin_set_user_role(uuid,public.app_role) to authenticated;

create or replace function public.admin_set_user_ban(p_user_id uuid,p_banned boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='super_admin') then
   raise exception 'Super admin only';
 end if;
 update public.profiles set is_banned=p_banned where id=p_user_id;
 if not found then raise exception 'User not found'; end if;
end $$;
revoke all on function public.admin_set_user_ban(uuid,boolean) from public,anon;
grant execute on function public.admin_set_user_ban(uuid,boolean) to authenticated;

-- DM conversation creation must be done through a trusted RPC, not arbitrary membership writes.
drop policy if exists "conversation create self" on public.conversations;
drop policy if exists "conversation members insert self" on public.conversation_members;
create or replace function public.start_direct_conversation(p_other_user uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_id uuid;
begin
 if auth.uid() is null or p_other_user=auth.uid() then raise exception 'Invalid participant'; end if;
 if not exists(select 1 from public.profiles where id=p_other_user and is_banned=false) then raise exception 'User unavailable'; end if;
 select c.id into v_id from public.conversations c
 where (select count(*) from public.conversation_members m where m.conversation_id=c.id and m.user_id in (auth.uid(),p_other_user))=2
 and (select count(*) from public.conversation_members m where m.conversation_id=c.id)=2
 limit 1;
 if v_id is not null then return v_id; end if;
 insert into public.conversations default values returning id into v_id;
 insert into public.conversation_members(conversation_id,user_id) values(v_id,auth.uid()),(v_id,p_other_user);
 return v_id;
end $$;
revoke all on function public.start_direct_conversation(uuid) from public,anon;
grant execute on function public.start_direct_conversation(uuid) to authenticated;

-- Admins can moderate accounts; only super admins can assign roles.
create or replace function public.admin_set_user_ban(p_user_id uuid,p_banned boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role in ('admin','super_admin')) then
   raise exception 'Admin only';
 end if;
 update public.profiles set is_banned=p_banned where id=p_user_id;
 if not found then raise exception 'User not found'; end if;
end $$;
revoke all on function public.admin_set_user_ban(uuid,boolean) from public,anon;
grant execute on function public.admin_set_user_ban(uuid,boolean) to authenticated;

drop policy if exists "admins manage gifts" on public.gifts;
create policy "admins manage gifts" on public.gifts for all to authenticated
using(public.is_admin()) with check(public.is_admin());

create or replace function public.reject_banned_user_messages()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if exists(select 1 from public.profiles where id=new.sender_id and is_banned=true) then
   raise exception 'Account is suspended';
 end if;
 return new;
end $$;
drop trigger if exists reject_banned_dm_trigger on public.direct_messages;
create trigger reject_banned_dm_trigger before insert on public.direct_messages
for each row execute procedure public.reject_banned_user_messages();

create or replace function public.set_room_seat_mute(p_room_id uuid,p_user_id uuid,p_muted boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not exists(select 1 from public.room_members
   where room_id=p_room_id and user_id=auth.uid() and role in ('host','moderator')) then
   raise exception 'Room host or moderator only';
 end if;
 update public.room_seats set is_muted=p_muted,updated_at=now()
 where room_id=p_room_id and user_id=p_user_id;
 if not found then raise exception 'User is not on a seat'; end if;
end $$;
revoke all on function public.set_room_seat_mute(uuid,uuid,boolean) from public,anon;
grant execute on function public.set_room_seat_mute(uuid,uuid,boolean) to authenticated;

create or replace function public.leave_room(p_room_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
 update public.room_seats set user_id=null,is_muted=false,updated_at=now()
 where room_id=p_room_id and user_id=auth.uid();
 delete from public.room_members where room_id=p_room_id and user_id=auth.uid() and role<>'host';
end $$;
revoke all on function public.leave_room(uuid) from public,anon;
grant execute on function public.leave_room(uuid) to authenticated;

-- Prevent users from editing protected moderation fields on their own profiles.
create or replace function public.protect_profile_moderation_fields()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if (new.is_banned is distinct from old.is_banned)
    and not exists(select 1 from public.profiles p where p.id=auth.uid() and p.role in ('admin','super_admin')) then
   raise exception 'Only an administrator may change ban status';
 end if;
 return new;
end $$;
drop trigger if exists protect_profile_moderation_fields_trigger on public.profiles;
create trigger protect_profile_moderation_fields_trigger before update on public.profiles
for each row execute procedure public.protect_profile_moderation_fields();

-- Virtual creator earnings are separate from spendable coins and are not cash or withdrawable funds.
alter table public.wallets add column if not exists diamond_balance bigint not null default 0 check(diamond_balance>=0);
create table if not exists public.creator_earnings (
 id uuid primary key default gen_random_uuid(),
 creator_id uuid not null references public.profiles(id) on delete cascade,
 sender_id uuid not null references public.profiles(id),
 gift_event_id uuid not null unique references public.gift_events(id) on delete cascade,
 diamonds_earned bigint not null check(diamonds_earned>0),
 created_at timestamptz not null default now()
);
alter table public.creator_earnings enable row level security;
drop policy if exists "creator earnings read own or admin" on public.creator_earnings;
create policy "creator earnings read own or admin" on public.creator_earnings
 for select to authenticated using(creator_id=auth.uid() or public.is_admin());

create or replace function public.send_virtual_gift(p_receiver_id uuid,p_gift_id uuid,p_quantity integer default 1,p_room_id uuid default null)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_price bigint; v_event uuid; v_total bigint; v_diamonds bigint; v_sender uuid:=auth.uid();
begin
 if v_sender is null then raise exception 'Authentication required'; end if;
 if v_sender=p_receiver_id then raise exception 'Cannot gift yourself'; end if;
 if exists(select 1 from public.profiles where id=v_sender and is_banned=true)
   or exists(select 1 from public.profiles where id=p_receiver_id and is_banned=true) then
   raise exception 'Account unavailable';
 end if;
 if p_quantity<1 or p_quantity>100 then raise exception 'Invalid quantity'; end if;
 select coin_price into v_price from public.gifts where id=p_gift_id and is_active=true;
 if v_price is null then raise exception 'Gift unavailable'; end if;
 v_total:=v_price*p_quantity;
 v_diamonds:=greatest(1,(v_total*50)/100);
 perform public.apply_wallet_delta(v_sender,-v_total,'virtual_gift_sent',gen_random_uuid()::text);
 insert into public.gift_events(sender_id,receiver_id,gift_id,room_id,quantity,coins_spent)
 values(v_sender,p_receiver_id,p_gift_id,p_room_id,p_quantity,v_total) returning id into v_event;
 update public.wallets set diamond_balance=diamond_balance+v_diamonds,updated_at=now()
 where user_id=p_receiver_id;
 if not found then raise exception 'Recipient wallet not found'; end if;
 insert into public.creator_earnings(creator_id,sender_id,gift_event_id,diamonds_earned)
 values(p_receiver_id,v_sender,v_event,v_diamonds);
 return v_event;
end $$;
revoke all on function public.send_virtual_gift(uuid,uuid,integer,uuid) from public,anon;
grant execute on function public.send_virtual_gift(uuid,uuid,integer,uuid) to authenticated;

-- Hosts may manage moderator roles for their own rooms; only room hosts can appoint moderators.
create or replace function public.set_room_moderator(p_room_id uuid,p_user_id uuid,p_make_moderator boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not exists(select 1 from public.room_members where room_id=p_room_id and user_id=auth.uid() and role='host') then
   raise exception 'Room host only';
 end if;
 if not exists(select 1 from public.room_members where room_id=p_room_id and user_id=p_user_id) then
   raise exception 'User is not a room member';
 end if;
 update public.room_members set role=case when p_make_moderator then 'moderator' else 'listener' end
 where room_id=p_room_id and user_id=p_user_id and role<>'host';
end $$;
revoke all on function public.set_room_moderator(uuid,uuid,boolean) from public,anon;
grant execute on function public.set_room_moderator(uuid,uuid,boolean) to authenticated;

-- Configurable virtual gift creator share; the initial 50% is a demo setting, not a cash payout rate.
create table if not exists public.gift_economy_settings (
 id smallint primary key default 1 check(id=1),
 creator_share_percent smallint not null default 50 check(creator_share_percent between 0 and 100),
 updated_at timestamptz not null default now()
);
insert into public.gift_economy_settings(id,creator_share_percent) values(1,50)
on conflict(id) do nothing;
alter table public.gift_economy_settings enable row level security;
drop policy if exists "gift economy setting read" on public.gift_economy_settings;
create policy "gift economy setting read" on public.gift_economy_settings for select to authenticated using(true);
drop policy if exists "admins update gift economy setting" on public.gift_economy_settings;
create policy "admins update gift economy setting" on public.gift_economy_settings for update to authenticated using(public.is_admin()) with check(public.is_admin());

create table if not exists public.vip_plans (
 id uuid primary key default gen_random_uuid(),
 tier text not null unique check(tier in ('vip1','vip2','vip3')),
 coin_price bigint not null check(coin_price>0),
 duration_days integer not null check(duration_days between 1 and 365),
 is_active boolean not null default true,
 created_at timestamptz not null default now()
);
alter table public.vip_plans enable row level security;
drop policy if exists "vip plans read" on public.vip_plans;
create policy "vip plans read" on public.vip_plans for select to authenticated using(is_active or public.is_admin());
drop policy if exists "admins manage vip plans" on public.vip_plans;
create policy "admins manage vip plans" on public.vip_plans for all to authenticated using(public.is_admin()) with check(public.is_admin());

create or replace function public.purchase_vip_plan(p_plan_id uuid)
returns timestamptz language plpgsql security definer set search_path=public as $$
declare v_plan public.vip_plans%rowtype; v_expiry timestamptz; v_start timestamptz;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if exists(select 1 from public.profiles where id=auth.uid() and is_banned=true) then raise exception 'Account suspended'; end if;
 select * into v_plan from public.vip_plans where id=p_plan_id and is_active=true;
 if not found then raise exception 'VIP plan unavailable'; end if;
 perform public.apply_wallet_delta(auth.uid(),-v_plan.coin_price,'vip_purchase',gen_random_uuid()::text);
 select greatest(coalesce(expires_at,now()),now()) into v_start from public.vip_memberships where user_id=auth.uid();
 if v_start is null then v_start:=now(); end if;
 v_expiry:=v_start+make_interval(days=>v_plan.duration_days);
 insert into public.vip_memberships(user_id,tier,starts_at,expires_at)
 values(auth.uid(),v_plan.tier,v_start,v_expiry)
 on conflict(user_id) do update set tier=excluded.tier,starts_at=excluded.starts_at,expires_at=excluded.expires_at;
 return v_expiry;
end $$;
revoke all on function public.purchase_vip_plan(uuid) from public,anon;
grant execute on function public.purchase_vip_plan(uuid) to authenticated;

-- Use the administrator-configured creator share instead of a hard-coded rate.
create or replace function public.send_virtual_gift(p_receiver_id uuid,p_gift_id uuid,p_quantity integer default 1,p_room_id uuid default null)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_price bigint; v_event uuid; v_total bigint; v_diamonds bigint; v_share integer; v_sender uuid:=auth.uid();
begin
 if v_sender is null then raise exception 'Authentication required'; end if;
 if v_sender=p_receiver_id then raise exception 'Cannot gift yourself'; end if;
 if exists(select 1 from public.profiles where id=v_sender and is_banned=true)
   or exists(select 1 from public.profiles where id=p_receiver_id and is_banned=true) then
   raise exception 'Account unavailable';
 end if;
 if p_quantity<1 or p_quantity>100 then raise exception 'Invalid quantity'; end if;
 select coin_price into v_price from public.gifts where id=p_gift_id and is_active=true;
 if v_price is null then raise exception 'Gift unavailable'; end if;
 select creator_share_percent into v_share from public.gift_economy_settings where id=1;
 v_total:=v_price*p_quantity;
 v_diamonds:=(v_total*v_share)/100;
 perform public.apply_wallet_delta(v_sender,-v_total,'virtual_gift_sent',gen_random_uuid()::text);
 insert into public.gift_events(sender_id,receiver_id,gift_id,room_id,quantity,coins_spent)
 values(v_sender,p_receiver_id,p_gift_id,p_room_id,p_quantity,v_total) returning id into v_event;
 if v_diamonds>0 then
  update public.wallets set diamond_balance=diamond_balance+v_diamonds,updated_at=now()
  where user_id=p_receiver_id;
  if not found then raise exception 'Recipient wallet not found'; end if;
  insert into public.creator_earnings(creator_id,sender_id,gift_event_id,diamonds_earned)
  values(p_receiver_id,v_sender,v_event,v_diamonds);
 end if;
 return v_event;
end $$;
revoke all on function public.send_virtual_gift(uuid,uuid,integer,uuid) from public,anon;
grant execute on function public.send_virtual_gift(uuid,uuid,integer,uuid) to authenticated;


-- WebRTC signaling is private to current room members. Voice media itself is peer-to-peer.
drop policy if exists "fofo voice signaling members" on realtime.messages;
create policy "fofo voice signaling members" on realtime.messages
for all to authenticated
using (
  extension = 'broadcast'
  and exists (
    select 1 from public.room_members rm
    where rm.room_id = substring(realtime.topic() from 12)::uuid
      and rm.user_id = auth.uid()
  )
)
with check (
  extension = 'broadcast'
  and exists (
    select 1 from public.room_members rm
    where rm.room_id = substring(realtime.topic() from 12)::uuid
      and rm.user_id = auth.uid()
  )
);

-- Server-verified Google Play coin purchases. Client apps cannot credit wallets directly.
create table if not exists public.store_purchase_receipts (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 platform text not null check(platform in ('google_play')),
 product_id text not null,
 purchase_token text not null unique,
 order_id text,
 coins_credited bigint not null check(coins_credited>0),
 verified_at timestamptz not null default now()
);
alter table public.store_purchase_receipts enable row level security;
drop policy if exists "purchase receipts read own or admin" on public.store_purchase_receipts;
create policy "purchase receipts read own or admin" on public.store_purchase_receipts
for select to authenticated using(user_id=auth.uid() or public.is_admin());
revoke insert,update,delete on public.store_purchase_receipts from anon,authenticated;

create or replace function public.credit_verified_iap_purchase(
 p_user_id uuid,p_product_id text,p_purchase_token text,p_order_id text,p_coins bigint
) returns boolean language plpgsql security definer set search_path=public as $$
begin
 if p_coins<=0 or p_coins>100000000 then raise exception 'Invalid coin amount'; end if;
 if exists(select 1 from public.store_purchase_receipts where purchase_token=p_purchase_token) then return false; end if;
 perform public.apply_wallet_delta(p_user_id,p_coins,'google_play_purchase',p_purchase_token);
 insert into public.store_purchase_receipts(user_id,platform,product_id,purchase_token,order_id,coins_credited)
 values(p_user_id,'google_play',p_product_id,p_purchase_token,p_order_id,p_coins);
 return true;
end $$;
revoke all on function public.credit_verified_iap_purchase(uuid,text,text,text,bigint) from public,anon,authenticated;
grant execute on function public.credit_verified_iap_purchase(uuid,text,text,text,bigint) to service_role;
