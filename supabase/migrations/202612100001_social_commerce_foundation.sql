-- FOFO social-commerce foundation: gifts, VIP memberships, and room participation.
-- Apply after the existing supabase/schema.sql. This migration does not alter existing balances.
create extension if not exists pgcrypto;

create table if not exists public.vip_plans (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  coin_price bigint not null check (coin_price > 0),
  duration_days integer not null check (duration_days > 0),
  benefits jsonb not null default '[]'::jsonb,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.user_vip (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  plan_id uuid not null references public.vip_plans(id),
  starts_at timestamptz not null default now(),
  expires_at timestamptz not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.gift_transactions (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id),
  recipient_id uuid not null references public.profiles(id),
  gift_id uuid not null references public.gifts(id),
  quantity integer not null default 1 check (quantity between 1 and 100),
  total_coins bigint not null check (total_coins > 0),
  created_at timestamptz not null default now(),
  check (sender_id <> recipient_id)
);

create table if not exists public.room_members (
  room_id uuid not null references public.rooms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

alter table public.vip_plans enable row level security;
alter table public.user_vip enable row level security;
alter table public.gift_transactions enable row level security;
alter table public.room_members enable row level security;

drop policy if exists "active vip plans readable" on public.vip_plans;
create policy "active vip plans readable" on public.vip_plans
  for select to authenticated using (is_active or public.is_admin());

drop policy if exists "vip membership own or admin" on public.user_vip;
create policy "vip membership own or admin" on public.user_vip
  for select to authenticated using (user_id = auth.uid() or public.is_admin());

drop policy if exists "gift history sender recipient or admin" on public.gift_transactions;
create policy "gift history sender recipient or admin" on public.gift_transactions
  for select to authenticated using (
    sender_id = auth.uid() or recipient_id = auth.uid() or public.is_admin()
  );

drop policy if exists "room membership visible to members or admin" on public.room_members;
create policy "room membership visible to members or admin" on public.room_members
  for select to authenticated using (user_id = auth.uid() or public.is_admin());

create or replace function public.send_gift(
  p_recipient_id uuid,
  p_gift_id uuid,
  p_quantity integer default 1
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_sender uuid := auth.uid();
  v_price bigint;
  v_total bigint;
  v_tx uuid := gen_random_uuid();
begin
  if v_sender is null then raise exception 'Authentication required'; end if;
  if p_recipient_id is null or p_recipient_id = v_sender then
    raise exception 'Invalid gift recipient';
  end if;
  if p_quantity is null or p_quantity < 1 or p_quantity > 100 then
    raise exception 'Quantity must be between 1 and 100';
  end if;

  select coin_price into v_price from public.gifts
    where id = p_gift_id and is_active = true;
  if not found then raise exception 'Gift is unavailable'; end if;
  v_total := v_price * p_quantity;

  perform 1 from public.wallets where user_id = v_sender for update;
  update public.wallets
    set coin_balance = coin_balance - v_total, updated_at = now()
    where user_id = v_sender and coin_balance >= v_total;
  if not found then raise exception 'Insufficient wallet balance'; end if;

  insert into public.gift_transactions(id, sender_id, recipient_id, gift_id, quantity, total_coins)
    values (v_tx, v_sender, p_recipient_id, p_gift_id, p_quantity, v_total);
  insert into public.wallet_ledger(user_id, amount, reason, reference_id)
    values (v_sender, -v_total, 'gift_sent', 'gift:' || v_tx::text);
  return v_tx;
end;
$$;

create or replace function public.purchase_vip(p_plan_id uuid) returns timestamptz
language plpgsql security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_price bigint;
  v_days integer;
  v_expiry timestamptz;
  v_ref uuid := gen_random_uuid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  select coin_price, duration_days into v_price, v_days
    from public.vip_plans where id = p_plan_id and is_active = true;
  if not found then raise exception 'VIP plan is unavailable'; end if;

  perform 1 from public.wallets where user_id = v_user for update;
  update public.wallets
    set coin_balance = coin_balance - v_price, updated_at = now()
    where user_id = v_user and coin_balance >= v_price;
  if not found then raise exception 'Insufficient wallet balance'; end if;

  select greatest(coalesce(expires_at, now()), now()) + make_interval(days => v_days)
    into v_expiry
    from public.user_vip where user_id = v_user;
  if v_expiry is null then v_expiry := now() + make_interval(days => v_days); end if;

  insert into public.user_vip(user_id, plan_id, starts_at, expires_at, updated_at)
    values (v_user, p_plan_id, now(), v_expiry, now())
    on conflict (user_id) do update set
      plan_id = excluded.plan_id,
      expires_at = excluded.expires_at,
      updated_at = now();

  insert into public.wallet_ledger(user_id, amount, reason, reference_id)
    values (v_user, -v_price, 'vip_purchase', 'vip:' || v_ref::text);
  return v_expiry;
end;
$$;

revoke all on function public.send_gift(uuid, uuid, integer) from public, anon;
revoke all on function public.purchase_vip(uuid) from public, anon;
grant execute on function public.send_gift(uuid, uuid, integer) to authenticated;
grant execute on function public.purchase_vip(uuid) to authenticated;

-- Seed a starter catalog only when no VIP plans exist; admins can later manage the catalog.
insert into public.vip_plans(name, coin_price, duration_days, benefits)
select 'VIP شهر واحد', 1000, 30, '["شارة VIP","إطار ملف شخصي مميز"]'::jsonb
where not exists (select 1 from public.vip_plans);
