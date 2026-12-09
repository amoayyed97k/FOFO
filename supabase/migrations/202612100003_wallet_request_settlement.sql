-- FOFO wallet request workflow: receipt storage metadata and admin-only settlement.
alter table public.topup_requests
  add column if not exists receipt_path text;

drop policy if exists "topups update own pending receipt" on public.topup_requests;
create policy "topups update own pending receipt"
  on public.topup_requests for update to authenticated
  using (user_id = auth.uid() and status = 'pending')
  with check (user_id = auth.uid() and status = 'pending');

-- Private bucket for proof-of-payment images.
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('payment-receipts', 'payment-receipts', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "users upload own payment receipts" on storage.objects;
create policy "users upload own payment receipts" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'payment-receipts'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "users read own payment receipts or admins" on storage.objects;
create policy "users read own payment receipts or admins" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'payment-receipts'
    and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin())
  );

create or replace function public.approve_topup_request(p_request_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare v_request public.topup_requests%rowtype;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Administrator permission required';
  end if;
  select * into v_request from public.topup_requests
    where id = p_request_id for update;
  if not found then raise exception 'Top-up request not found'; end if;
  if v_request.status <> 'pending' then raise exception 'Request already processed'; end if;
  if v_request.receipt_path is null or v_request.receipt_path = '' then
    raise exception 'Payment receipt is required before approval';
  end if;

  perform public.apply_wallet_delta(
    v_request.user_id, v_request.amount_coins,
    'topup_approved', 'topup:' || v_request.id::text
  );
  update public.topup_requests set status = 'approved' where id = p_request_id;
end;
$$;

create or replace function public.reject_topup_request(p_request_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Administrator permission required';
  end if;
  update public.topup_requests set status = 'rejected'
    where id = p_request_id and status = 'pending';
  if not found then raise exception 'Pending top-up request not found'; end if;
end;
$$;

create or replace function public.process_withdrawal_request(
  p_request_id uuid, p_action text
) returns void
language plpgsql security definer set search_path = public
as $$
declare v_request public.withdrawal_requests%rowtype;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Administrator permission required';
  end if;
  if p_action not in ('approve', 'reject') then
    raise exception 'Invalid withdrawal action';
  end if;
  select * into v_request from public.withdrawal_requests
    where id = p_request_id for update;
  if not found then raise exception 'Withdrawal request not found'; end if;
  if v_request.status <> 'pending' then raise exception 'Request already processed'; end if;

  if p_action = 'approve' then
    perform public.apply_wallet_delta(
      v_request.user_id, -v_request.amount_coins,
      'withdrawal_approved', 'withdrawal:' || v_request.id::text
    );
    update public.withdrawal_requests set status = 'approved' where id = p_request_id;
  else
    update public.withdrawal_requests set status = 'rejected' where id = p_request_id;
  end if;
end;
$$;

revoke all on function public.approve_topup_request(uuid) from public, anon;
revoke all on function public.reject_topup_request(uuid) from public, anon;
revoke all on function public.process_withdrawal_request(uuid, text) from public, anon;
grant execute on function public.approve_topup_request(uuid) to authenticated;
grant execute on function public.reject_topup_request(uuid) to authenticated;
grant execute on function public.process_withdrawal_request(uuid, text) to authenticated;
