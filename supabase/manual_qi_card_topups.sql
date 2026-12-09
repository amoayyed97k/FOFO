-- Run once in Supabase SQL Editor for secure manual Qi Card top-ups.
alter table public.topup_requests add column if not exists receipt_path text;

insert into storage.buckets (id, name, public)
values ('payment-receipts', 'payment-receipts', false)
on conflict (id) do nothing;

drop policy if exists "receipt upload own folder" on storage.objects;
create policy "receipt upload own folder" on storage.objects
for insert to authenticated
with check (
  bucket_id = 'payment-receipts'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "receipt read owner or admin" on storage.objects;
create policy "receipt read owner or admin" on storage.objects
for select to authenticated
using (
  bucket_id = 'payment-receipts'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_admin()
  )
);

create or replace function public.approve_topup_request(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.topup_requests%rowtype;
begin
  if not public.is_admin() then
    raise exception 'Not authorized';
  end if;

  select * into r
  from public.topup_requests
  where id = p_request_id
  for update;

  if not found then raise exception 'Request not found'; end if;
  if r.status <> 'pending' then raise exception 'Request is not pending'; end if;
  if r.receipt_path is null or r.receipt_path = '' then
    raise exception 'Payment receipt is required';
  end if;

  perform public.apply_wallet_delta(
    r.user_id, r.amount_coins, 'Qi Card manual top-up',
    'fofo-topup:' || r.id::text
  );

  update public.topup_requests
  set status = 'approved'
  where id = r.id;
end;
$$;

create or replace function public.reject_topup_request(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then raise exception 'Not authorized'; end if;
  update public.topup_requests
  set status = 'rejected'
  where id = p_request_id and status = 'pending';
  if not found then raise exception 'Request not found or already processed'; end if;
end;
$$;

revoke all on function public.approve_topup_request(uuid) from public, anon;
revoke all on function public.reject_topup_request(uuid) from public, anon;
grant execute on function public.approve_topup_request(uuid) to authenticated;
grant execute on function public.reject_topup_request(uuid) to authenticated;


-- Allow the owner to attach a receipt after creating the request, without
-- allowing the owner to change amount, user, payment reference or status.
drop policy if exists "topups attach own receipt" on public.topup_requests;
create policy "topups attach own receipt" on public.topup_requests
for update to authenticated
using (user_id = auth.uid() and status = 'pending')
with check (user_id = auth.uid() and status = 'pending');

create or replace function public.guard_topup_request_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    if new.id is distinct from old.id
      or new.user_id is distinct from old.user_id
      or new.amount_coins is distinct from old.amount_coins
      or new.payment_reference is distinct from old.payment_reference
      or new.status is distinct from old.status
      or new.created_at is distinct from old.created_at then
      raise exception 'Only receipt attachment is allowed';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists guard_topup_request_update_trigger on public.topup_requests;
create trigger guard_topup_request_update_trigger
before update on public.topup_requests
for each row execute function public.guard_topup_request_update();
