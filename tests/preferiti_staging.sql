begin;
do $$
declare c uuid:=gen_random_uuid(); w uuid:=gen_random_uuid();
begin
insert into auth.users(id) values(c),(w);
insert into public.worker_profiles(user_id,approved) values(w,true);
set local role authenticated;
perform set_config('request.jwt.claim.sub',c::text,true);
insert into public.favorite_workers(client_id,worker_id) values(c,w) on conflict(client_id,worker_id) do nothing;
insert into public.favorite_workers(client_id,worker_id) values(c,w) on conflict(client_id,worker_id) do nothing;
if (select count(*) from public.favorite_workers where client_id=c and worker_id=w)<>1 then raise exception 'Favorite missing or duplicated'; end if;
delete from public.favorite_workers where client_id=c and worker_id=w;
if exists(select from public.favorite_workers where client_id=c and worker_id=w) then raise exception 'Favorite still saved'; end if;
end $$;
rollback;