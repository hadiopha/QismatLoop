-- QismatLoop production starter schema.
-- This schema supports FREE-ENTRY contests only. No payment or paid chance-based draw tables.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Member',
  created_at timestamptz not null default now()
);
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  insert into public.profiles(id,display_name)
  values(new.id,coalesce(nullif(new.raw_user_meta_data->>'name',''),split_part(coalesce(new.email,''),'@',1),'Member'))
  on conflict(id) do nothing;
  return new;
end; $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table if not exists public.contests (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  prize_description text not null,
  closes_at timestamptz,
  status text not null default 'open' check(status in ('open','closed')),
  created_at timestamptz not null default now()
);
create table if not exists public.entries (
  id uuid primary key default gen_random_uuid(),
  contest_id uuid not null references public.contests(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(contest_id,user_id)
);
create table if not exists public.winners (
  id uuid primary key default gen_random_uuid(),
  contest_id uuid not null references public.contests(id),
  entry_id uuid not null references public.entries(id),
  drawn_at timestamptz not null default now(),
  audit_nonce text not null,
  unique(contest_id)
);
create table if not exists public.winner_proofs (
  id uuid primary key default gen_random_uuid(),
  winner_id uuid not null references public.winners(id) on delete cascade,
  photo_url text not null,
  created_at timestamptz not null default now()
);
create table if not exists public.site_settings (
  key text primary key,
  value text not null,
  updated_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.admins where user_id=auth.uid()); $$;

alter table public.profiles enable row level security;
alter table public.admins enable row level security;
alter table public.contests enable row level security;
alter table public.entries enable row level security;
alter table public.winners enable row level security;
alter table public.winner_proofs enable row level security;
alter table public.site_settings enable row level security;

create policy "profiles read own or admin" on public.profiles for select using (id=auth.uid() or public.is_admin());
create policy "profile insert self" on public.profiles for insert with check (id=auth.uid());
create policy "profile update self" on public.profiles for update using (id=auth.uid()) with check (id=auth.uid());
create policy "admins only readable by self" on public.admins for select using (user_id=auth.uid());
create policy "public read contests" on public.contests for select using (true);
create policy "admins manage contests" on public.contests for all using (public.is_admin()) with check (public.is_admin());
create policy "user read own entries; admin all" on public.entries for select using (user_id=auth.uid() or public.is_admin());
create policy "user enters as self" on public.entries for insert with check (user_id=auth.uid());
create policy "public read winners" on public.winners for select using (true);
create policy "admin reads proof" on public.winner_proofs for select using (public.is_admin());
create policy "admin adds proof" on public.winner_proofs for insert with check (public.is_admin());
create policy "public read settings" on public.site_settings for select using (true);
create policy "admin manages settings" on public.site_settings for all using (public.is_admin()) with check (public.is_admin());

create or replace view public.winners_public with (security_invoker=on) as
select w.id, w.drawn_at, p.display_name, c.title as contest_title,
       c.prize_description, (select wp.photo_url from public.winner_proofs wp where wp.winner_id=w.id order by wp.created_at desc limit 1) as photo_url
from public.winners w
join public.entries e on e.id=w.entry_id
join public.profiles p on p.id=e.user_id
join public.contests c on c.id=w.contest_id;

create or replace function public.enter_free_contest(p_contest_id uuid)
returns uuid language plpgsql security definer set search_path=public
as $$
declare new_id uuid;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not exists(select 1 from public.contests where id=p_contest_id and status='open' and (closes_at is null or closes_at>now())) then
    raise exception 'Contest is not open';
  end if;
  insert into public.entries(contest_id,user_id) values(p_contest_id,auth.uid())
  returning id into new_id;
  return new_id;
end; $$;
revoke all on function public.enter_free_contest(uuid) from public;
grant execute on function public.enter_free_contest(uuid) to authenticated;

-- Winner selection occurs server-side, only by an authorized admin, once per contest.
-- The audit nonce is stored with the immutable winner record. The UI animation is presentation only.
create or replace function public.admin_draw_winner(p_contest_id uuid)
returns uuid language plpgsql security definer set search_path=public
as $$
declare total_count bigint; chosen_entry uuid; new_winner uuid; nonce text;
begin
  if not public.is_admin() then raise exception 'Admin access required'; end if;
  if exists(select 1 from public.winners where contest_id=p_contest_id) then raise exception 'Winner already drawn'; end if;
  select count(*) into total_count from public.entries where contest_id=p_contest_id;
  if total_count<1 then raise exception 'No eligible entries'; end if;
  -- Random offset is generated on the database server, not by the browser.
  select id into chosen_entry from public.entries where contest_id=p_contest_id
  order by encode(gen_random_bytes(16),'hex') limit 1;
  nonce:=encode(gen_random_bytes(32),'hex');
  insert into public.winners(contest_id,entry_id,audit_nonce) values(p_contest_id,chosen_entry,nonce) returning id into new_winner;
  update public.contests set status='closed' where id=p_contest_id;
  return new_winner;
end; $$;
revoke all on function public.admin_draw_winner(uuid) from public;
grant execute on function public.admin_draw_winner(uuid) to authenticated;

-- Add the first administrator manually after creating their Auth user:
-- insert into public.admins(user_id) values ('AUTH-USER-UUID-HERE');
-- Create a public storage bucket named winner-proofs, with uploads restricted to admins.
