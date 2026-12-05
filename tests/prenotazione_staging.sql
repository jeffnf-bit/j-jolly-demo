begin;
do $test$
declare c uuid:=gen_random_uuid(); w uuid:=gen_random_uuid(); b uuid; pin text; t timestamptz:=now()+interval '2 days';
begin
insert into auth.users(id) values(c),(w);
insert into public.worker_profiles(user_id,approved,available) values(w,true,true);
insert into public.worker_services values(w,'cleaning');
insert into public.worker_availability(worker_id,starts_at,ends_at) values(w,t,t+interval '2 hours');
set local role authenticated;
perform set_config('request.jwt.claim.sub',c::text,true);
b:=public.request_booking(w,'cleaning',t,t+interval '1 hour','Test','Via Test','1','00000','');
select pin_plain into strict pin from public.booking_pins where booking_id=b;
begin
perform public.request_booking(w,'cleaning',t,t+interval '1 hour','Test','Via Test','1','00000','');
raise exception 'Duplicate accepted';
exception when others then if sqlerrm<>'Scheduling conflict' then raise; end if;
end;
perform set_config('request.jwt.claim.sub',w::text,true);
if exists(select from public.booking_addresses where booking_id=b) then raise exception 'Address visible before acceptance'; end if;
perform public.respond_to_booking(b,true);
if not exists(select from public.booking_addresses where booking_id=b) then raise exception 'Missing address'; end if;
insert into public.booking_messages(booking_id,sender_id,body) values(b,w,'Test');
if public.confirm_arrival(b,pin)<>'started' then raise exception 'PIN not accepted'; end if;
perform set_config('request.jwt.claim.sub',c::text,true);
perform public.complete_booking(b);
insert into public.reviews(booking_id,author_id,rating) values(b,c,5);
if not exists(select from public.bookings where id=b and status='completed') then raise exception 'Incomplete'; end if;
end $test$;
rollback;