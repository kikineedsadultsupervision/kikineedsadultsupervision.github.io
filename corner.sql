-- the naughty corner: cookie jar schema. paste the whole thing into supabase > sql editor > run. once.
-- tables: profiles (who), cookies (rooms), jar (who is in which room), crumbs (messages), nibbles (attempt log)

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text unique not null check (username ~ '^[a-z0-9_]{3,16}$'),
  created_at timestamptz not null default now()
);

create table public.cookies (
  id uuid primary key default gen_random_uuid(),
  flavour text unique not null check (char_length(flavour) between 3 and 60),
  baked_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.jar (
  cookie_id uuid references public.cookies (id) on delete cascade,
  user_id uuid references public.profiles (id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (cookie_id, user_id)
);

create table public.crumbs (
  id bigint generated always as identity primary key,
  cookie_id uuid not null references public.cookies (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index crumbs_by_cookie on public.crumbs (cookie_id, created_at desc);

-- every wrong guess and every new bake gets written down. the monster keeps receipts
create table public.nibbles (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('miss', 'bake')),
  at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.cookies enable row level security;
alter table public.jar enable row level security;
alter table public.crumbs enable row level security;
alter table public.nibbles enable row level security; -- no policies on purpose. nobody reads this from outside

-- helpers. security definer so the policies don't eat their own tails
create or replace function public.in_jar(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from jar where cookie_id = c and user_id = auth.uid());
$$;

create or replace function public.shares_jar(other uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select other = auth.uid() or exists (
    select 1 from jar a join jar b on a.cookie_id = b.cookie_id
    where a.user_id = auth.uid() and b.user_id = other
  );
$$;

create or replace function public.norm_flavour(f text) returns text
language sql immutable as $$
  select lower(regexp_replace(trim(coalesce(f, '')), '\s+', ' ', 'g'));
$$;

-- the rules. this is the actual lock. the star is just a door
create policy "see yourself and jar mates" on public.profiles for select to authenticated using (shares_jar(id));
create policy "see your own cookies" on public.cookies for select to authenticated using (in_jar(id));
create policy "see who shares your jar" on public.jar for select to authenticated using (in_jar(cookie_id));
create policy "leave a jar" on public.jar for delete to authenticated using (user_id = auth.uid());
create policy "read crumbs in your jars" on public.crumbs for select to authenticated using (in_jar(cookie_id));
create policy "drop crumbs in your jars" on public.crumbs for insert to authenticated with check (user_id = auth.uid() and in_jar(cookie_id));
-- no insert policy on cookies or jar. the only way in is through the monster's functions below

-- new account -> profile. the username rides in on the signup metadata
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, username) values (new.id, lower(new.raw_user_meta_data ->> 'username'));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- taste: right flavour gets you in the jar. wrong flavour gets logged. 5 wrong in 10 min and the monster stops talking
create or replace function public.taste_cookie(p_flavour text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  f text := norm_flavour(p_flavour);
  me uuid := auth.uid();
  c uuid;
begin
  if me is null then raise exception 'not logged in'; end if;
  if (select count(*) from nibbles where user_id = me and kind = 'miss' and at > now() - interval '10 minutes') >= 5 then
    raise exception 'tummy full';
  end if;
  select id into c from cookies where cookies.flavour = f;
  if c is null then
    insert into nibbles (user_id, kind) values (me, 'miss');
    return null;
  end if;
  insert into jar (cookie_id, user_id) values (c, me) on conflict do nothing;
  return c;
end $$;

-- bake: new room. three words minimum so nobody guesses it. if it already exists you just join,
-- which is the same thing taste would have done, so bake can't be used to sniff out flavours for free
create or replace function public.bake_cookie(p_flavour text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  f text := norm_flavour(p_flavour);
  me uuid := auth.uid();
  c uuid;
begin
  if me is null then raise exception 'not logged in'; end if;
  if coalesce(array_length(string_to_array(f, ' '), 1), 0) < 3 or char_length(f) > 60 then
    raise exception 'too boring';
  end if;
  if (select count(*) from nibbles where user_id = me and kind = 'miss' and at > now() - interval '10 minutes') >= 5 then
    raise exception 'tummy full';
  end if;
  select id into c from cookies where cookies.flavour = f;
  if c is null then
    if (select count(*) from nibbles where user_id = me and kind = 'bake' and at > now() - interval '1 day') >= 5 then
      raise exception 'oven tired';
    end if;
    insert into cookies (flavour, baked_by) values (f, me) returning id into c;
    insert into nibbles (user_id, kind) values (me, 'bake');
  end if;
  insert into jar (cookie_id, user_id) values (c, me) on conflict do nothing;
  return c;
end $$;

revoke execute on function public.taste_cookie(text), public.bake_cookie(text) from public, anon;
grant execute on function public.taste_cookie(text), public.bake_cookie(text) to authenticated;

-- live crumbs. realtime still checks the rules above, so outsiders hear nothing
alter publication supabase_realtime add table public.crumbs;
