create table public.booking_addresses (booking_id uuid not null, address text not null, street_number text, postal_code text, instructions text, created_at timestamp with time zone default now() not null);
create table public.booking_events (id uuid default gen_random_uuid() not null, booking_id uuid not null, actor_id uuid, event_type text not null, created_at timestamp with time zone default now() not null);
create table public.booking_messages (id uuid default gen_random_uuid() not null, booking_id uuid not null, sender_id uuid not null, body text not null, created_at timestamp with time zone default now() not null);
create table public.booking_pins (booking_id uuid not null, pin_hash text not null, pin_plain text not null, failed_attempts integer default 0 not null, created_at timestamp with time zone default now() not null);
create table public.bookings (id uuid default gen_random_uuid() not null, client_id uuid not null, worker_id uuid not null, service_id text not null, starts_at timestamp with time zone not null, ends_at timestamp with time zone not null, status text default 'requested'::text not null, city text not null, hourly_rate_cents integer not null, platform_fee_cents integer default 0 not null, arrival_at timestamp with time zone, finished_at timestamp with time zone, created_at timestamp with time zone default now() not null, updated_at timestamp with time zone default now() not null);
create table public.favorite_workers (client_id uuid not null, worker_id uuid not null);
create table public.platform_plans (id text not null, name text not null, fee_percent numeric(5,2) default 0 not null, fee_per_hour_cents integer default 0 not null, monthly_cents integer, enabled boolean default false not null);
create table public.profiles (id uuid not null, role text default 'client'::text not null, full_name text default ''::text not null, phone text, city text, postal_code text, created_at timestamp with time zone default now() not null, updated_at timestamp with time zone default now() not null);
create table public.reviews (id uuid default gen_random_uuid() not null, booking_id uuid not null, author_id uuid not null, rating smallint not null, body text, created_at timestamp with time zone default now() not null);
create table public.services (id text not null, label text not null, active boolean default true not null);
create table public.worker_availability (id uuid default gen_random_uuid() not null, worker_id uuid not null, starts_at timestamp with time zone not null, ends_at timestamp with time zone not null, created_at timestamp with time zone default now() not null);
create table public.worker_profiles (user_id uuid not null, display_name text default ''::text not null, bio text default ''::text not null, photo_url text, hourly_rate_cents integer default 1500 not null, city text, service_area text, approved boolean default false not null, available boolean default false not null, created_at timestamp with time zone default now() not null, updated_at timestamp with time zone default now() not null);
create table public.worker_services (worker_id uuid not null, service_id text not null);
create table public.worker_verifications (user_id uuid not null, review_status text default 'pending'::text not null, review_notes text, document_storage_path text, employment_category text, reviewed_at timestamp with time zone, created_at timestamp with time zone default now() not null);
CREATE OR REPLACE FUNCTION public.become_worker()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null then raise exception 'Login required'; end if;
 update public.profiles set role='worker' where id=auth.uid() and role in ('client','worker');
 if not found then raise exception 'Not eligible'; end if;
 insert into public.worker_profiles(user_id) values(auth.uid()) on conflict do nothing;
 insert into public.worker_verifications(user_id,employment_category) values(auth.uid(),'unverified') on conflict do nothing;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.cancel_booking(p_booking uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.bookings%rowtype;
begin
 select * into b from public.bookings where id=p_booking for update;
 if not found or auth.uid() not in (b.client_id,b.worker_id) then raise exception 'Not authorized'; end if;
 if b.status not in ('requested','confirmed') then raise exception 'Cancellation unavailable'; end if;
 update public.bookings set status='cancelled' where id=p_booking;
 insert into public.booking_events(booking_id,actor_id,event_type) values(p_booking,auth.uid(),'cancelled');
end;
$function$
;
CREATE OR REPLACE FUNCTION public.complete_booking(p_booking uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.bookings%rowtype;
begin
 select * into b from public.bookings where id=p_booking for update;
 if not found or b.client_id is distinct from auth.uid() or b.status<>'ongoing' then raise exception 'Not authorized'; end if;
 update public.bookings set status='completed',finished_at=now() where id=p_booking;
 insert into public.booking_events(booking_id,actor_id,event_type) values(p_booking,auth.uid(),'completed');
end;
$function$
;
CREATE OR REPLACE FUNCTION public.confirm_arrival(p_booking uuid, p_pin text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.bookings%rowtype; p public.booking_pins%rowtype;
begin
 select * into b from public.bookings where id=p_booking for update;
 if not found or b.worker_id is distinct from auth.uid() or b.status<>'confirmed' then raise exception 'Invalid arrival'; end if;
 select * into p from public.booking_pins where booking_id=p_booking for update;
 if p.failed_attempts>=5 then return 'locked'; end if;
 if p.pin_hash<>extensions.crypt(coalesce(p_pin,''),p.pin_hash) then
  update public.booking_pins set failed_attempts=failed_attempts+1 where booking_id=p_booking;
  return 'incorrect_pin';
 end if;
 update public.bookings set status='ongoing',arrival_at=now() where id=p_booking;
 insert into public.booking_events(booking_id,actor_id,event_type) values(p_booking,auth.uid(),'arrival_confirmed');
 return 'started';
end;
$function$
;
CREATE OR REPLACE FUNCTION public.create_new_user_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 insert into public.profiles(id, role, full_name)
 values (new.id,'client',coalesce(new.raw_user_meta_data->>'full_name',''));
 return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.request_booking(p_worker uuid, p_service text, p_start timestamp with time zone, p_end timestamp with time zone, p_city text, p_address text, p_number text, p_postal text, p_instructions text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid; v_rate integer; v_pin text; v_hours numeric;
begin
 if auth.uid() is null then raise exception 'Login required'; end if;
 if p_start <= now() or p_end <= p_start or p_end>p_start+interval '12 hours' then raise exception 'Invalid booking time'; end if;
 if length(trim(coalesce(p_city,'')))<2 or length(trim(coalesce(p_address,'')))<3 then raise exception 'Address required'; end if;
 if length(coalesce(p_instructions,''))>1000 then raise exception 'Instructions too long'; end if;
 select hourly_rate_cents into v_rate from public.worker_profiles
 where user_id=p_worker and approved=true and available=true for update;
 if v_rate is null then raise exception 'Worker unavailable or unapproved'; end if;
 if not exists (select 1 from public.worker_services where worker_id=p_worker and service_id=p_service) then
  raise exception 'Service not offered'; end if;
 if not exists (select 1 from public.worker_availability where worker_id=p_worker and starts_at<=p_start and ends_at>=p_end) then
  raise exception 'Time unavailable'; end if;
 if exists (select 1 from public.bookings where worker_id=p_worker and status in ('requested','confirmed','ongoing','done')
 and starts_at<p_end and ends_at>p_start) then raise exception 'Scheduling conflict'; end if;
 v_hours:=extract(epoch from (p_end-p_start))/3600;
 insert into public.bookings(client_id,worker_id,service_id,starts_at,ends_at,city,hourly_rate_cents,platform_fee_cents)
 values(auth.uid(),p_worker,p_service,p_start,p_end,trim(p_city),v_rate,round(v_hours*40)::integer)
 returning id into v_id;
 insert into public.booking_addresses(booking_id,address,street_number,postal_code,instructions)
 values(v_id,trim(p_address),p_number,p_postal,p_instructions);
 v_pin:=lpad((floor(random()*10000)::integer)::text,4,'0');
 insert into public.booking_pins(booking_id,pin_hash,pin_plain) values(v_id,extensions.crypt(v_pin,extensions.gen_salt('bf')),v_pin);
 insert into public.booking_events(booking_id,actor_id,event_type) values(v_id,auth.uid(),'requested');
 return v_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.respond_to_booking(p_booking uuid, p_accept boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.bookings%rowtype;
begin
 select * into b from public.bookings where id=p_booking for update;
 if not found or b.worker_id is distinct from auth.uid() then raise exception 'Not authorized'; end if;
 if b.status<>'requested' then raise exception 'Booking already handled'; end if;
 if p_accept and exists (select 1 from public.bookings where worker_id=b.worker_id and id<>b.id
  and status in ('confirmed','ongoing','done') and starts_at<b.ends_at and ends_at>b.starts_at)
 then raise exception 'Scheduling conflict'; end if;
 update public.bookings set status=(case when p_accept then 'confirmed' else 'declined' end) where id=p_booking;
 insert into public.booking_events(booking_id,actor_id,event_type)
 values(p_booking,auth.uid(),case when p_accept then 'accepted' else 'declined' end);
 return case when p_accept then 'confirmed' else 'declined' end;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.touch_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 new.updated_at = now(); return new;
end;
$function$
;
alter table booking_addresses add constraint booking_addresses_pkey PRIMARY KEY (booking_id);
alter table booking_events add constraint booking_events_pkey PRIMARY KEY (id);
alter table booking_messages add constraint booking_messages_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 3000)));
alter table booking_messages add constraint booking_messages_pkey PRIMARY KEY (id);
alter table booking_pins add constraint booking_pins_pkey PRIMARY KEY (booking_id);
alter table bookings add constraint bookings_check CHECK ((ends_at > starts_at));
alter table bookings add constraint bookings_check1 CHECK ((client_id <> worker_id));
alter table bookings add constraint bookings_hourly_rate_cents_check CHECK ((hourly_rate_cents > 0));
alter table bookings add constraint bookings_pkey PRIMARY KEY (id);
alter table bookings add constraint bookings_platform_fee_cents_check CHECK ((platform_fee_cents >= 0));
alter table bookings add constraint bookings_status_check CHECK ((status = ANY (ARRAY['requested'::text, 'confirmed'::text, 'ongoing'::text, 'done'::text, 'completed'::text, 'cancelled'::text, 'disputed'::text, 'declined'::text])));
alter table favorite_workers add constraint favorite_workers_pkey PRIMARY KEY (client_id, worker_id);
alter table platform_plans add constraint platform_plans_pkey PRIMARY KEY (id);
alter table profiles add constraint profiles_pkey PRIMARY KEY (id);
alter table profiles add constraint profiles_role_check CHECK ((role = ANY (ARRAY['client'::text, 'worker'::text, 'admin'::text])));
alter table reviews add constraint reviews_booking_id_key UNIQUE (booking_id);
alter table reviews add constraint reviews_pkey PRIMARY KEY (id);
alter table reviews add constraint reviews_rating_check CHECK (((rating >= 1) AND (rating <= 5)));
alter table services add constraint services_pkey PRIMARY KEY (id);
alter table worker_availability add constraint worker_availability_check CHECK ((ends_at > starts_at));
alter table worker_availability add constraint worker_availability_pkey PRIMARY KEY (id);
alter table worker_profiles add constraint worker_profiles_hourly_rate_cents_check CHECK (((hourly_rate_cents >= 100) AND (hourly_rate_cents <= 100000)));
alter table worker_profiles add constraint worker_profiles_pkey PRIMARY KEY (user_id);
alter table worker_services add constraint worker_services_pkey PRIMARY KEY (worker_id, service_id);
alter table worker_verifications add constraint worker_verifications_employment_category_check CHECK ((employment_category = ANY (ARRAY['professional'::text, 'occasional'::text, 'unverified'::text])));
alter table worker_verifications add constraint worker_verifications_pkey PRIMARY KEY (user_id);
alter table worker_verifications add constraint worker_verifications_review_status_check CHECK ((review_status = ANY (ARRAY['pending'::text, 'review'::text, 'approved'::text, 'rejected'::text])));
alter table booking_addresses add constraint booking_addresses_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES bookings(id) ON DELETE CASCADE;
alter table booking_events add constraint booking_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES profiles(id);
alter table booking_events add constraint booking_events_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES bookings(id) ON DELETE CASCADE;
alter table booking_messages add constraint booking_messages_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES bookings(id) ON DELETE CASCADE;
alter table booking_messages add constraint booking_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES profiles(id);
alter table booking_pins add constraint booking_pins_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES bookings(id) ON DELETE CASCADE;
alter table bookings add constraint bookings_client_id_fkey FOREIGN KEY (client_id) REFERENCES profiles(id);
alter table bookings add constraint bookings_service_id_fkey FOREIGN KEY (service_id) REFERENCES services(id);
alter table bookings add constraint bookings_worker_id_fkey FOREIGN KEY (worker_id) REFERENCES worker_profiles(user_id);
alter table favorite_workers add constraint favorite_workers_client_id_fkey FOREIGN KEY (client_id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table favorite_workers add constraint favorite_workers_worker_id_fkey FOREIGN KEY (worker_id) REFERENCES worker_profiles(user_id) ON DELETE CASCADE;
alter table profiles add constraint profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table reviews add constraint reviews_author_id_fkey FOREIGN KEY (author_id) REFERENCES profiles(id);
alter table reviews add constraint reviews_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES bookings(id);
alter table worker_availability add constraint worker_availability_worker_id_fkey FOREIGN KEY (worker_id) REFERENCES worker_profiles(user_id) ON DELETE CASCADE;
alter table worker_profiles add constraint worker_profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table worker_services add constraint worker_services_service_id_fkey FOREIGN KEY (service_id) REFERENCES services(id);
alter table worker_services add constraint worker_services_worker_id_fkey FOREIGN KEY (worker_id) REFERENCES worker_profiles(user_id) ON DELETE CASCADE;
alter table worker_verifications add constraint worker_verifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES worker_profiles(user_id) ON DELETE CASCADE;
CREATE INDEX idx_favorites_worker ON public.favorite_workers USING btree (worker_id);
CREATE INDEX idx_bookings_client_time ON public.bookings USING btree (client_id, starts_at);
CREATE INDEX idx_booking_messages_sender ON public.booking_messages USING btree (sender_id);
CREATE INDEX idx_worker_availability_worker_time ON public.worker_availability USING btree (worker_id, starts_at);
CREATE INDEX idx_booking_events_booking ON public.booking_events USING btree (booking_id);
CREATE INDEX idx_booking_events_actor ON public.booking_events USING btree (actor_id);
CREATE INDEX idx_bookings_service ON public.bookings USING btree (service_id);
CREATE INDEX idx_reviews_author ON public.reviews USING btree (author_id);
CREATE INDEX idx_worker_services_service ON public.worker_services USING btree (service_id);
CREATE INDEX idx_booking_messages_booking_time ON public.booking_messages USING btree (booking_id, created_at);
CREATE INDEX idx_bookings_worker_time ON public.bookings USING btree (worker_id, starts_at);
alter table public.worker_verifications enable row level security;
alter table public.booking_pins enable row level security;
alter table public.services enable row level security;
alter table public.platform_plans enable row level security;
alter table public.profiles enable row level security;
alter table public.worker_profiles enable row level security;
alter table public.worker_services enable row level security;
alter table public.worker_availability enable row level security;
alter table public.bookings enable row level security;
alter table public.booking_addresses enable row level security;
alter table public.booking_messages enable row level security;
alter table public.favorite_workers enable row level security;
alter table public.reviews enable row level security;
alter table public.booking_events enable row level security;
create policy services_read on public.services as PERMISSIVE for SELECT to anon,authenticated using (active);
create policy plans_read on public.platform_plans as PERMISSIVE for SELECT to authenticated using (true);
create policy profile_own_read on public.profiles as PERMISSIVE for SELECT to authenticated using ((id = ( SELECT auth.uid() AS uid)));
create policy profile_own_update on public.profiles as PERMISSIVE for UPDATE to authenticated using ((id = ( SELECT auth.uid() AS uid))) with check ((id = ( SELECT auth.uid() AS uid)));
create policy worker_read on public.worker_profiles as PERMISSIVE for SELECT to authenticated using (((approved = true) OR (user_id = ( SELECT auth.uid() AS uid))));
create policy worker_own_update on public.worker_profiles as PERMISSIVE for UPDATE to authenticated using ((user_id = ( SELECT auth.uid() AS uid))) with check ((user_id = ( SELECT auth.uid() AS uid)));
create policy worker_services_read on public.worker_services as PERMISSIVE for SELECT to authenticated using (((worker_id = ( SELECT auth.uid() AS uid)) OR (EXISTS ( SELECT 1
   FROM worker_profiles wp
  WHERE ((wp.user_id = worker_services.worker_id) AND wp.approved)))));
create policy worker_services_insert on public.worker_services as PERMISSIVE for INSERT to authenticated with check ((worker_id = ( SELECT auth.uid() AS uid)));
create policy worker_services_delete on public.worker_services as PERMISSIVE for DELETE to authenticated using ((worker_id = ( SELECT auth.uid() AS uid)));
create policy availability_read on public.worker_availability as PERMISSIVE for SELECT to authenticated using (((worker_id = ( SELECT auth.uid() AS uid)) OR (EXISTS ( SELECT 1
   FROM worker_profiles wp
  WHERE ((wp.user_id = worker_availability.worker_id) AND wp.approved)))));
create policy availability_insert on public.worker_availability as PERMISSIVE for INSERT to authenticated with check ((worker_id = ( SELECT auth.uid() AS uid)));
create policy availability_delete on public.worker_availability as PERMISSIVE for DELETE to authenticated using ((worker_id = ( SELECT auth.uid() AS uid)));
create policy booking_participants on public.bookings as PERMISSIVE for SELECT to authenticated using (((client_id = ( SELECT auth.uid() AS uid)) OR (worker_id = ( SELECT auth.uid() AS uid))));
create policy booking_address_participants on public.booking_addresses as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = booking_addresses.booking_id) AND ((b.client_id = ( SELECT auth.uid() AS uid)) OR ((b.worker_id = ( SELECT auth.uid() AS uid)) AND (b.status = ANY (ARRAY['confirmed'::text, 'ongoing'::text, 'done'::text, 'completed'::text, 'disputed'::text]))))))));
create policy booking_pin_client on public.booking_pins as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = booking_pins.booking_id) AND (b.client_id = ( SELECT auth.uid() AS uid))))));
create policy messages_read on public.booking_messages as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = booking_messages.booking_id) AND ((b.client_id = ( SELECT auth.uid() AS uid)) OR (b.worker_id = ( SELECT auth.uid() AS uid)))))));
create policy messages_insert on public.booking_messages as PERMISSIVE for INSERT to authenticated with check (((sender_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = booking_messages.booking_id) AND ((b.client_id = ( SELECT auth.uid() AS uid)) OR (b.worker_id = ( SELECT auth.uid() AS uid))) AND (b.status = ANY (ARRAY['confirmed'::text, 'ongoing'::text, 'done'::text, 'completed'::text, 'disputed'::text])))))));
create policy favorites_read on public.favorite_workers as PERMISSIVE for SELECT to authenticated using ((client_id = ( SELECT auth.uid() AS uid)));
create policy favorites_insert on public.favorite_workers as PERMISSIVE for INSERT to authenticated with check ((client_id = ( SELECT auth.uid() AS uid)));
create policy favorites_delete on public.favorite_workers as PERMISSIVE for DELETE to authenticated using ((client_id = ( SELECT auth.uid() AS uid)));
create policy reviews_read on public.reviews as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = reviews.booking_id) AND ((b.client_id = ( SELECT auth.uid() AS uid)) OR (b.worker_id = ( SELECT auth.uid() AS uid)))))));
create policy reviews_insert on public.reviews as PERMISSIVE for INSERT to authenticated with check (((author_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = reviews.booking_id) AND (b.client_id = ( SELECT auth.uid() AS uid)) AND (b.status = 'completed'::text))))));
create policy events_read on public.booking_events as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = booking_events.booking_id) AND ((b.client_id = ( SELECT auth.uid() AS uid)) OR (b.worker_id = ( SELECT auth.uid() AS uid)))))));
CREATE TRIGGER auth_user_created_profile AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION create_new_user_profile();
CREATE TRIGGER profiles_updated BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION touch_updated_at();
CREATE TRIGGER worker_profiles_updated BEFORE UPDATE ON public.worker_profiles FOR EACH ROW EXECUTE FUNCTION touch_updated_at();
CREATE TRIGGER bookings_updated BEFORE UPDATE ON public.bookings FOR EACH ROW EXECUTE FUNCTION touch_updated_at();
revoke all on all tables in schema public from public, anon, authenticated, service_role;
revoke all on function public.become_worker from public, anon, authenticated, service_role;
revoke all on function public.cancel_booking from public, anon, authenticated, service_role;
revoke all on function public.complete_booking from public, anon, authenticated, service_role;
revoke all on function public.confirm_arrival from public, anon, authenticated, service_role;
revoke all on function public.create_new_user_profile from public, anon, authenticated, service_role;
revoke all on function public.request_booking from public, anon, authenticated, service_role;
revoke all on function public.respond_to_booking from public, anon, authenticated, service_role;
revoke all on function public.touch_updated_at from public, anon, authenticated, service_role;
grant SELECT on public.booking_addresses to authenticated;
grant TRIGGER,TRUNCATE,REFERENCES on public.booking_addresses to service_role;
grant SELECT on public.booking_events to authenticated;
grant TRUNCATE,REFERENCES,TRIGGER on public.booking_events to service_role;
grant SELECT,INSERT on public.booking_messages to authenticated;
grant REFERENCES,TRUNCATE,TRIGGER on public.booking_messages to service_role;
grant TRUNCATE,REFERENCES,TRIGGER on public.booking_pins to service_role;
grant SELECT on public.bookings to authenticated;
grant TRUNCATE,REFERENCES,TRIGGER on public.bookings to service_role;
grant DELETE,INSERT,SELECT on public.favorite_workers to authenticated;
grant TRUNCATE,TRIGGER,REFERENCES on public.favorite_workers to service_role;
grant SELECT on public.platform_plans to authenticated;
grant TRUNCATE,TRIGGER,REFERENCES on public.platform_plans to service_role;
grant SELECT on public.profiles to authenticated;
grant TRIGGER,REFERENCES,TRUNCATE on public.profiles to service_role;
grant INSERT,SELECT on public.reviews to authenticated;
grant REFERENCES,TRUNCATE,TRIGGER on public.reviews to service_role;
grant SELECT on public.services to anon;
grant SELECT on public.services to authenticated;
grant REFERENCES,TRUNCATE,TRIGGER on public.services to service_role;
grant INSERT,SELECT,DELETE on public.worker_availability to authenticated;
grant TRIGGER,REFERENCES,TRUNCATE on public.worker_availability to service_role;
grant SELECT on public.worker_profiles to authenticated;
grant TRIGGER,REFERENCES,TRUNCATE on public.worker_profiles to service_role;
grant INSERT,SELECT,DELETE on public.worker_services to authenticated;
grant TRIGGER,REFERENCES,TRUNCATE on public.worker_services to service_role;
grant TRUNCATE,TRIGGER,REFERENCES on public.worker_verifications to service_role;
grant UPDATE (available) on public.worker_profiles to authenticated;
grant UPDATE (bio) on public.worker_profiles to authenticated;
grant SELECT (booking_id) on public.booking_pins to authenticated;
grant UPDATE (city) on public.profiles to authenticated;
grant UPDATE (city) on public.worker_profiles to authenticated;
grant UPDATE (display_name) on public.worker_profiles to authenticated;
grant UPDATE (full_name) on public.profiles to authenticated;
grant UPDATE (hourly_rate_cents) on public.worker_profiles to authenticated;
grant UPDATE (phone) on public.profiles to authenticated;
grant UPDATE (photo_url) on public.worker_profiles to authenticated;
grant SELECT (pin_plain) on public.booking_pins to authenticated;
grant UPDATE (postal_code) on public.profiles to authenticated;
grant UPDATE (service_area) on public.worker_profiles to authenticated;
grant execute on function become_worker() to authenticated;
grant execute on function cancel_booking(uuid) to authenticated;
grant execute on function complete_booking(uuid) to authenticated;
grant execute on function confirm_arrival(uuid,text) to authenticated;
grant execute on function request_booking(uuid,text,timestamp with time zone,timestamp with time zone,text,text,text,text,text) to authenticated;
grant execute on function respond_to_booking(uuid,boolean) to authenticated;