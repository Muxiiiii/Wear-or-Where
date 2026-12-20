-- =============================================================================
-- Wear or Where? — initial schema (M0 draft)
-- -----------------------------------------------------------------------------
-- Status : DRAFT for review. Not applied to any remote project yet.
-- Target : Supabase Postgres (15+). Apply to the *dev* project first via
--          `supabase db push` only after the Product Owner approves.
-- Design : docs/architecture/data-model.md, docs/architecture/security.md
--
-- Principles
--   * Every user-owned table has user_id + Row Level Security (RLS).
--   * The browser only ever uses the anon key + the signed-in user's JWT.
--   * Rewards, room unlocks, AI usage and AI cache are written only by
--     SECURITY DEFINER functions/triggers or by server code (service_role).
--   * No personal data in this file. No seed data with real values.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 0. Helpers
-- -----------------------------------------------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- 1. profiles — one row per user
-- -----------------------------------------------------------------------------

create table public.profiles (
  user_id           uuid primary key references auth.users (id) on delete cascade,
  locale            text not null default 'zh' check (locale in ('zh', 'en')),
  temp_unit         text not null default 'C'  check (temp_unit in ('C', 'F')),
  -- Location is stored coarsely (2 decimals ≈ 1 km). No location history.
  home_city_name    text check (char_length(home_city_name) <= 120),
  home_lat          numeric(4, 2) check (home_lat between -90 and 90),
  home_lon          numeric(5, 2) check (home_lon between -180 and 180),
  -- Personal "feels like" correction learned from too_cold / too_hot feedback.
  comfort_offset_c  numeric(3, 1) not null default 0 check (comfort_offset_c between -10 and 10),
  -- Free-form preferences owned by the recommendation spec (G老师).
  preferences       jsonb not null default '{}'::jsonb,
  -- Per-user AI toggles. The server-side AI_MODE env var is still the master switch.
  ai_settings       jsonb not null default '{"enabled": false}'::jsonb,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- -----------------------------------------------------------------------------
-- 2. garments — the digital wardrobe (clothes, shoes, bags, jewelry, ...)
-- -----------------------------------------------------------------------------

create table public.garments (
  -- The app generates this id in the browser BEFORE submitting, so a retried
  -- or double-clicked save reuses the same id (idempotency key).
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid not null default auth.uid() references auth.users (id) on delete cascade,
  category            text not null check (category in (
                        'top', 'bottom', 'dress', 'outerwear', 'shoes', 'bag',
                        'jewelry', 'scarf', 'hat', 'accessory', 'other')),
  subcategory         text check (char_length(subcategory) <= 60),
  name                text check (char_length(name) <= 120),
  colors              text[] not null default '{}',
  warmth              smallint check (warmth between 1 and 5),
  temp_min_c          numeric(4, 1),
  temp_max_c          numeric(4, 1),
  tags                jsonb not null default '{}'::jsonb,
  source              text not null check (source in ('flat', 'hanging', 'product', 'manual')),
  -- Storage object paths inside the private "wardrobe" bucket:
  --   <user_id>/<garment_id>/original.webp | cutout.webp | thumb.webp
  image_original_path text,
  image_cutout_path   text,
  image_thumb_path    text,
  -- SHA-256 (hex) of the original file bytes, computed in the browser
  -- before re-encoding. Used as an exact fingerprint (see section 4).
  content_hash        text check (content_hash ~ '^[0-9a-f]{64}$'),
  -- Perceptual hash, used only to *warn* about likely duplicates.
  phash               text check (char_length(phash) <= 64),
  -- Set at creation only, when the user answered "this is ANOTHER new item"
  -- (not "restore the old one") to a match with an archived/deleted item.
  -- Not updatable afterwards (no column grant + identity trigger).
  confirmed_distinct_item boolean not null default false,
  attributes_source   text not null default 'manual'
                        check (attributes_source in ('manual', 'ai_suggested_confirmed')),
  -- Soft delete ("移出衣橱"). Default way to remove an item: restorable,
  -- and restoring never earns another reward. Permanent delete = DELETE row.
  archived_at         timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint garments_temp_range check (temp_min_c is null or temp_max_c is null or temp_min_c <= temp_max_c),
  constraint garments_photo_needs_hash check (
    (image_original_path is null and source = 'manual') or content_hash is not null
  ),
  -- Lets child tables use a composite FK so a row can never point at
  -- another user's garment.
  constraint garments_id_user_unique unique (id, user_id)
);

create index garments_user_active_idx on public.garments (user_id, category) where archived_at is null;
create index garments_user_hash_idx   on public.garments (user_id, content_hash) where content_hash is not null;

create trigger garments_set_updated_at
  before update on public.garments
  for each row execute function public.set_updated_at();

-- Stable item identity: id, user_id and created_at never change after
-- creation, for ANY role (column grants already stop clients; this also
-- protects against server code or manual SQL mistakes). Reward ledger and
-- fingerprints reference garments.id without a foreign key, so an id change
-- would silently break the link — hence the hard stop.
create or replace function public.garments_identity_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id is distinct from old.id
     or new.user_id is distinct from old.user_id
     or new.created_at is distinct from old.created_at
     or new.confirmed_distinct_item is distinct from old.confirmed_distinct_item then
    raise exception 'garment identity (id, user_id, created_at, confirmed_distinct_item) cannot be changed'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger garments_identity_immutable
  before update on public.garments
  for each row execute function public.garments_identity_immutable();

-- -----------------------------------------------------------------------------
-- 3. outfits / outfit_items / feedback
-- -----------------------------------------------------------------------------

create table public.outfits (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  worn_on          date,
  occasion         text check (char_length(occasion) <= 40),
  -- Copy of the weather used for the recommendation (no coordinates).
  weather_snapshot jsonb,
  source           text not null default 'rule_engine'
                     check (source in ('rule_engine', 'manual', 'ai_enhanced')),
  is_favorite      boolean not null default false,
  created_at       timestamptz not null default now(),
  constraint outfits_id_user_unique unique (id, user_id)
);

create index outfits_user_date_idx on public.outfits (user_id, worn_on desc);

create table public.outfit_items (
  outfit_id   uuid not null,
  garment_id  uuid not null,
  user_id     uuid not null default auth.uid(),
  slot        text not null check (slot in (
                'top', 'bottom', 'dress', 'outerwear', 'shoes', 'bag',
                'jewelry', 'scarf', 'hat', 'accessory', 'other')),
  position    smallint not null default 0,
  primary key (outfit_id, garment_id),
  foreign key (outfit_id, user_id)  references public.outfits  (id, user_id) on delete cascade,
  foreign key (garment_id, user_id) references public.garments (id, user_id) on delete cascade
);

create index outfit_items_garment_idx on public.outfit_items (garment_id);

create table public.feedback (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid(),
  outfit_id   uuid not null,
  kind        text not null check (kind in ('like', 'dislike', 'too_cold', 'too_hot', 'wore_it')),
  note        text check (char_length(note) <= 500),
  created_at  timestamptz not null default now(),
  foreign key (outfit_id, user_id) references public.outfits (id, user_id) on delete cascade
);

create index feedback_user_created_idx on public.feedback (user_id, created_at desc);

-- -----------------------------------------------------------------------------
-- 4. Rewards
--
--    Item identity  : every real item is its own garments row with a stable id
--                     (two identical shirts = two rows = two ids).
--    Reward unit    : one ledger row per garment id, written ONCE, when the row
--                     is first inserted. Edits, archive and restore never write
--                     another row. Deleting never removes points.
--    Eligibility    : a new item earns 1 point, unless one of its exact
--                     fingerprints matches an item that is archived or was
--                     permanently deleted. Then the app asks the user:
--                       "restore the old item"  -> no new row, 0 points;
--                       "this is another new item" -> new row created with
--                       confirmed_distinct_item = true -> 1 point.
--                     A re-entry saved WITHOUT that confirmation earns 0.
--                     Matching an ACTIVE item is allowed (identical twins):
--                     the app only asks the user to confirm.
--    Conversion     : 1 eligible new item = 1 point; 10 points = 1 star;
--                     5 stars = 1 room credit (see reward_rules()).
--                     Unlocking a room never spends stars; each credit
--                     (milestone) can be used once.
-- -----------------------------------------------------------------------------

-- Single place for the conversion numbers. Change = one small migration.
create or replace function public.reward_rules()
returns table (points_per_star int, stars_per_room int)
language sql
immutable
set search_path = ''
as $$
  select 10, 5;
$$;

-- Fingerprints are one-way hashes kept even after an item is deleted, so a
-- deleted item can be recognised when it is entered again. No photos, no text.
-- garment_id has no FK on purpose: the row must survive permanent deletion.
create table public.garment_fingerprints (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  garment_id  uuid not null,
  kind        text not null check (kind in ('photo_sha256', 'photo_phash', 'attrs_sha256')),
  value       text not null check (char_length(value) between 8 and 128),
  created_at  timestamptz not null default now(),
  constraint garment_fingerprints_unique unique (user_id, garment_id, kind, value)
);

create index garment_fingerprints_lookup_idx on public.garment_fingerprints (user_id, kind, value);

-- Normalized "category | subcategory | name | colors" hash for exact matching.
-- Returns null when the item has no name: unnamed items are too generic to
-- match reliably, so they are never treated as re-entries.
create or replace function public.garment_attrs_hash(
  p_category    text,
  p_subcategory text,
  p_name        text,
  p_colors      text[]
)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when nullif(btrim(coalesce(p_name, '')), '') is null then null
    else encode(pg_catalog.sha256(convert_to(
      lower(btrim(p_category)) || '|' ||
      lower(coalesce(btrim(p_subcategory), '')) || '|' ||
      lower(regexp_replace(btrim(p_name), '\s+', ' ', 'g')) || '|' ||
      coalesce((select string_agg(lower(btrim(c)), ',' order by lower(btrim(c)))
                from unnest(p_colors) as c), ''),
      'UTF8')), 'hex')
  end;
$$;

-- Records the current fingerprints of a garment (idempotent).
create or replace function public.record_garment_fingerprints(g public.garments)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.garment_fingerprints (user_id, garment_id, kind, value)
  select g.user_id, g.id, f.kind, f.value
  from (values
    ('photo_sha256', g.content_hash),
    ('photo_phash',  g.phash),
    ('attrs_sha256', public.garment_attrs_hash(g.category, g.subcategory, g.name, g.colors))
  ) as f(kind, value)
  where f.value is not null
  on conflict (user_id, garment_id, kind, value) do nothing;
$$;

create table public.reward_ledger (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  -- No FK on purpose: the ledger row (and the "already rewarded" fact)
  -- must survive permanent deletion of the garment.
  garment_id  uuid not null,
  points      smallint not null check (points in (0, 1)),
  reason      text not null check (reason in (
                'new_item',                  -- no match with a removed item
                'confirmed_new_item',        -- matched a removed item; user confirmed "another new item"
                're_entry_of_removed_item')),-- matched a removed item; not confirmed => 0 points
  created_at  timestamptz not null default now(),
  -- THE guarantee: at most one reward decision per item, ever.
  constraint reward_ledger_once_per_item unique (user_id, garment_id)
);

-- Decides and records the reward for a newly inserted garment.
-- Runs as table owner: the client has no write access to the ledger or
-- fingerprints. Retried/duplicate submits reuse the same client-generated
-- garment id, so they either fail on the primary key or hit ON CONFLICT here.
create or replace function public.award_new_garment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_attrs   text := public.garment_attrs_hash(new.category, new.subcategory, new.name, new.colors);
  v_reentry boolean;
begin
  -- Exact match against fingerprints of items that are archived or deleted.
  select exists (
    select 1
    from public.garment_fingerprints f
    where f.user_id = new.user_id
      and f.garment_id <> new.id
      and ((f.kind = 'photo_sha256' and f.value = new.content_hash)
        or (f.kind = 'attrs_sha256' and f.value = v_attrs))
      and not exists (
        select 1 from public.garments g
        where g.id = f.garment_id and g.archived_at is null
      )
  ) into v_reentry;

  insert into public.reward_ledger (user_id, garment_id, points, reason)
  values (
    new.user_id, new.id,
    case when v_reentry and not new.confirmed_distinct_item then 0 else 1 end,
    case
      when not v_reentry               then 'new_item'
      when new.confirmed_distinct_item then 'confirmed_new_item'
      else 're_entry_of_removed_item'
    end
  )
  on conflict (user_id, garment_id) do nothing;

  perform public.record_garment_fingerprints(new);
  return new;
end;
$$;

create trigger garments_award_new
  after insert on public.garments
  for each row execute function public.award_new_garment();

-- Edits (new photo, new name/colors/category) add fingerprints but never points.
create or replace function public.track_garment_edit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.record_garment_fingerprints(new);
  return new;
end;
$$;

create trigger garments_track_edit
  after update of content_hash, phash, category, subcategory, name, colors on public.garments
  for each row execute function public.track_garment_edit();

-- -----------------------------------------------------------------------------
-- 5. rooms — the 2.5D home. Layout JSON is renderer-agnostic.
--    milestone 0 = starter room (free). milestone n = unlocked by the n-th
--    room credit. Each milestone can be claimed once (unique constraint).
-- -----------------------------------------------------------------------------

create table public.rooms (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  milestone   smallint not null check (milestone >= 0),
  room_type   text not null check (room_type ~ '^[a-z0-9_]{1,40}$'),
  name        text check (char_length(name) <= 60),
  layout      jsonb not null default '{"version": 1, "items": []}'::jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint rooms_milestone_once unique (user_id, milestone)
);

create trigger rooms_set_updated_at
  before update on public.rooms
  for each row execute function public.set_updated_at();

-- Claim the next room milestone, if a credit is available.
-- Unlocking does NOT spend stars (cumulative model).
create or replace function public.claim_room(p_room_type text)
returns public.rooms
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user    uuid := auth.uid();
  v_credits int;
  v_claimed int;
  v_room    public.rooms;
begin
  if v_user is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;

  -- Serialize concurrent claims for this user.
  perform pg_advisory_xact_lock(hashtextextended(v_user::text, 0));

  select coalesce(sum(l.points)::int, 0) / r.points_per_star / r.stars_per_room
    into v_credits
  from public.reward_rules() r
  left join public.reward_ledger l on l.user_id = v_user
  group by r.points_per_star, r.stars_per_room;

  select coalesce(max(milestone), 0) into v_claimed
  from public.rooms where user_id = v_user and milestone > 0;

  if v_claimed >= v_credits then
    raise exception 'no room credit available' using errcode = 'P0001';
  end if;

  insert into public.rooms (user_id, milestone, room_type)
  values (v_user, v_claimed + 1, p_room_type)
  returning * into v_room;

  return v_room;
end;
$$;

-- -----------------------------------------------------------------------------
-- 5b. reward_summary — points, stars, room credits and progress for the
--     "next star / next room" UI. One row per user (driven by profiles), so a
--     new user sees zeros. security_invoker = the caller's RLS applies.
-- -----------------------------------------------------------------------------

create view public.reward_summary
with (security_invoker = true)
as
select
  p.user_id,
  pts.item_points,
  pts.item_points / r.points_per_star                                   as stars,
  r.points_per_star - pts.item_points % r.points_per_star               as points_to_next_star,
  pts.item_points / r.points_per_star / r.stars_per_room                as room_credits,
  rm.rooms_claimed,
  pts.item_points / r.points_per_star / r.stars_per_room - rm.rooms_claimed
                                                                        as room_credits_available,
  r.stars_per_room - (pts.item_points / r.points_per_star) % r.stars_per_room
                                                                        as stars_to_next_room_credit
from public.profiles p
cross join public.reward_rules() r
cross join lateral (
  select coalesce(sum(l.points), 0)::int as item_points
  from public.reward_ledger l where l.user_id = p.user_id
) pts
cross join lateral (
  select count(*)::int as rooms_claimed
  from public.rooms x where x.user_id = p.user_id and x.milestone > 0
) rm;

-- -----------------------------------------------------------------------------
-- 6. weather_cache — shared, contains no personal data. Server-only.
-- -----------------------------------------------------------------------------

create table public.weather_cache (
  cache_key   text primary key,          -- e.g. 'open-meteo:v1:40.7:-74.0:2026-12-20T05'
  payload     jsonb not null,
  fetched_at  timestamptz not null default now(),
  expires_at  timestamptz not null
);

create index weather_cache_expires_idx on public.weather_cache (expires_at);

-- -----------------------------------------------------------------------------
-- 7. AI service layer — usage log (budget) and result cache. Server-only writes.
-- -----------------------------------------------------------------------------

create table public.ai_usage (
  id                  bigint generated always as identity primary key,
  user_id             uuid not null references auth.users (id) on delete cascade,
  provider            text not null check (provider in ('off', 'gemini', 'openai')),
  model               text,
  task                text not null check (task ~ '^[a-z0-9_]{1,40}$'),
  status              text not null check (status in (
                        'reserved', 'ok', 'cache_hit', 'error', 'fallback',
                        'blocked_budget', 'blocked_limit', 'blocked_privacy')),
  input_tokens        int not null default 0 check (input_tokens >= 0),
  output_tokens       int not null default 0 check (output_tokens >= 0),
  estimated_cost_usd  numeric(10, 6) not null default 0 check (estimated_cost_usd >= 0),
  created_at          timestamptz not null default now()
);

create index ai_usage_user_month_idx on public.ai_usage (user_id, created_at);

create table public.ai_results (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references auth.users (id) on delete cascade,
  task            text not null check (task ~ '^[a-z0-9_]{1,40}$'),
  input_hash      text not null check (input_hash ~ '^[0-9a-f]{64}$'),
  schema_version  int  not null,
  provider        text not null,
  model           text,
  prompt_version  text,
  output          jsonb not null,
  created_at      timestamptz not null default now(),
  constraint ai_results_cache_key unique (user_id, task, input_hash, schema_version)
);

-- -----------------------------------------------------------------------------
-- 8. New-user bootstrap: profile + free starter room
-- -----------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (user_id) values (new.id)
  on conflict (user_id) do nothing;

  insert into public.rooms (user_id, milestone, room_type)
  values (new.id, 0, 'starter_closet')
  on conflict (user_id, milestone) do nothing;

  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- =============================================================================
-- 9. Row Level Security
-- =============================================================================

alter table public.profiles      enable row level security;
alter table public.garments      enable row level security;
alter table public.outfits       enable row level security;
alter table public.outfit_items  enable row level security;
alter table public.feedback      enable row level security;
alter table public.reward_ledger enable row level security;
alter table public.garment_fingerprints enable row level security;
alter table public.rooms         enable row level security;
alter table public.weather_cache enable row level security;
alter table public.ai_usage      enable row level security;
alter table public.ai_results    enable row level security;

-- Start from zero. Supabase's default privileges grant every new table and
-- function in `public` to anon, authenticated and service_role, and every
-- function in `public` is callable as an RPC through the Data API. So:
--   * anon gets nothing anywhere;
--   * NO role can execute our functions unless granted explicitly below
--     (trigger functions do not need EXECUTE to fire; SECURITY DEFINER
--     helpers called by them run as the owner);
--   * future functions/tables created by the migration role are not
--     auto-exposed either: each new RPC or table must be granted on purpose.
revoke all on all tables    in schema public from anon;
revoke all on all functions in schema public from public, anon, authenticated, service_role;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated, service_role;
alter default privileges in schema public revoke all on tables from anon;

-- Signed-in user: table privileges (RLS below still filters rows).
revoke all on all tables in schema public from authenticated;
grant select, update                 on public.profiles      to authenticated;
grant select, insert, delete         on public.garments      to authenticated;
-- Column-level UPDATE: everything except id, user_id and created_at
-- (stable item identity; see also garments_identity_immutable trigger).
grant update (category, subcategory, name, colors, warmth, temp_min_c, temp_max_c,
              tags, source, image_original_path, image_cutout_path, image_thumb_path,
              content_hash, phash, attributes_source, archived_at)
                                     on public.garments      to authenticated;
grant select, insert, update, delete on public.outfits       to authenticated;
grant select, insert, update, delete on public.outfit_items  to authenticated;
grant select, insert, delete         on public.feedback      to authenticated;
grant select                         on public.reward_ledger to authenticated;
grant select                         on public.reward_summary to authenticated;
grant select                         on public.garment_fingerprints to authenticated;
grant select                         on public.rooms         to authenticated;
grant update (name, layout)          on public.rooms         to authenticated;
grant select                         on public.ai_usage      to authenticated;
grant select                         on public.ai_results    to authenticated;
-- weather_cache: no grants. Server code uses service_role.

-- The ONLY functions a signed-in client may call:
grant execute on function public.claim_room(text)  to authenticated;  -- RPC: unlock next room
grant execute on function public.reward_rules()    to authenticated;  -- read-only constants, used by reward_summary
-- Everything else (record_garment_fingerprints, garment_attrs_hash,
-- award_new_garment, track_garment_edit, handle_new_user, set_updated_at)
-- is internal and not callable by any client role.

-- profiles
create policy profiles_select_own on public.profiles
  for select to authenticated using (user_id = (select auth.uid()));
create policy profiles_update_own on public.profiles
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- garments
create policy garments_select_own on public.garments
  for select to authenticated using (user_id = (select auth.uid()));
create policy garments_insert_own on public.garments
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy garments_update_own on public.garments
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy garments_delete_own on public.garments
  for delete to authenticated using (user_id = (select auth.uid()));

-- outfits
create policy outfits_select_own on public.outfits
  for select to authenticated using (user_id = (select auth.uid()));
create policy outfits_insert_own on public.outfits
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy outfits_update_own on public.outfits
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy outfits_delete_own on public.outfits
  for delete to authenticated using (user_id = (select auth.uid()));

-- outfit_items
create policy outfit_items_select_own on public.outfit_items
  for select to authenticated using (user_id = (select auth.uid()));
create policy outfit_items_insert_own on public.outfit_items
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy outfit_items_update_own on public.outfit_items
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy outfit_items_delete_own on public.outfit_items
  for delete to authenticated using (user_id = (select auth.uid()));

-- feedback
create policy feedback_select_own on public.feedback
  for select to authenticated using (user_id = (select auth.uid()));
create policy feedback_insert_own on public.feedback
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy feedback_delete_own on public.feedback
  for delete to authenticated using (user_id = (select auth.uid()));

-- reward_ledger: read-only for the owner; written only by the trigger.
create policy reward_ledger_select_own on public.reward_ledger
  for select to authenticated using (user_id = (select auth.uid()));

-- garment_fingerprints: read-only for the owner (used for duplicate hints).
create policy garment_fingerprints_select_own on public.garment_fingerprints
  for select to authenticated using (user_id = (select auth.uid()));

-- rooms: read + rename/re-arrange own rooms; created only via claim_room().
create policy rooms_select_own on public.rooms
  for select to authenticated using (user_id = (select auth.uid()));
create policy rooms_update_own on public.rooms
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- AI tables: owner can read (settings page shows usage); server writes.
create policy ai_usage_select_own on public.ai_usage
  for select to authenticated using (user_id = (select auth.uid()));
create policy ai_results_select_own on public.ai_results
  for select to authenticated using (user_id = (select auth.uid()));

-- weather_cache: RLS on, no policies => only service_role (bypasses RLS).

-- =============================================================================
-- 10. Storage — private bucket for garment photos
--     Path convention: <user_id>/<garment_id>/<variant>.webp
--     Read access only via short-lived signed URLs created for the owner.
-- =============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('wardrobe', 'wardrobe', false, 5242880, array['image/webp', 'image/jpeg', 'image/png'])
on conflict (id) do nothing;

create policy wardrobe_select_own on storage.objects
  for select to authenticated
  using (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy wardrobe_insert_own on storage.objects
  for insert to authenticated
  with check (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy wardrobe_update_own on storage.objects
  for update to authenticated
  using (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy wardrobe_delete_own on storage.objects
  for delete to authenticated
  using (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text);
