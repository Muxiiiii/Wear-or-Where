-- =============================================================================
-- RLS + reward rules smoke test (plain SQL, no extensions needed)
-- -----------------------------------------------------------------------------
-- How to run (local Postgres, Supabase CLI or dev project): supabase/tests/README.md
-- Run ONLY against a local or *dev* database, never prod:
--   psql "$DEV_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_and_rewards_test.sql
-- Everything runs inside one transaction and is rolled back at the end.
-- Uses two fictional users (Alice / Bob). No real data.
-- Each check maps to a confirmed rule in docs/architecture/adr/0005-reward-ledger.md
-- =============================================================================

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'alice@example.test'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@example.test'),
  ('00000000-0000-0000-0000-00000000000c', 'carol@example.test');

-- ---------- function privileges (least privilege) ----------
-- Only claim_room (RPC) and reward_rules (read-only constants) may be executed
-- by a client role. Every other function in `public` is internal.
do $$
declare bad text;
begin
  select string_agg(p.proname || ' -> ' || r.rolname, ', ') into bad
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
  cross join (values ('anon'), ('authenticated'), ('service_role')) as r(rolname)
  where has_function_privilege(r.rolname, p.oid, 'execute')
    and not (r.rolname = 'authenticated' and p.proname in ('claim_room', 'reward_rules'));
  assert bad is null, 'unexpected EXECUTE grants: ' || coalesce(bad, '');

  -- anon cannot read any table or view in public
  select string_agg(c.relname, ', ') into bad
  from pg_class c join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
  where c.relkind in ('r', 'v') and has_table_privilege('anon', c.oid, 'select');
  assert bad is null, 'anon can read: ' || coalesce(bad, '');
end $$;

-- ---------- act as Alice ----------
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);

do $$
declare n int;
begin
  -- bootstrap trigger created profile + starter room
  select count(*) into n from public.profiles;             assert n = 1, 'alice sees own profile';
  select count(*) into n from public.rooms;                assert n = 1, 'alice has starter room';

  -- Every real item has its own id and earns 1 point, including two IDENTICAL
  -- items (the "is this another identical item?" confirmation happens in the UI;
  -- the database allows and rewards both).
  insert into public.garments (id, category, name, colors, source) values
    ('00000000-0000-0000-0000-0000000000e1', 'top', 'Fictional White Tee', array['white'], 'manual'),
    ('00000000-0000-0000-0000-0000000000e2', 'top', 'Fictional White Tee', array['white'], 'manual');
  select count(*) into n from public.garments;             assert n = 2, 'twins are two items';
  select item_points into n from public.reward_summary;    assert n = 2, 'twins both earn a point';

  -- Editing name / colors / category / photo never earns again
  update public.garments
     set name = 'Renamed Tee', colors = array['black'], category = 'outerwear',
         content_hash = repeat('c', 64)
   where id = '00000000-0000-0000-0000-0000000000e1';
  select item_points into n from public.reward_summary;    assert n = 2, 'edits do not earn points';

  -- The same save submitted twice (same client-generated id) is rewarded once
  insert into public.garments (id, category, name, source)
  values ('00000000-0000-0000-0000-0000000000e3', 'hat', 'Fictional Cap', 'manual');
  begin
    insert into public.garments (id, category, name, source)
    values ('00000000-0000-0000-0000-0000000000e3', 'hat', 'Fictional Cap', 'manual');
    assert false, 'duplicate submit must fail on primary key';
  exception when unique_violation then null;
  end;
  select item_points into n from public.reward_summary;    assert n = 3, 'double submit rewarded once';

  -- Archive (soft delete) then restore: nothing deducted, no new point
  update public.garments set archived_at = now() where id = '00000000-0000-0000-0000-0000000000e3';
  select item_points into n from public.reward_summary;    assert n = 3, 'archiving does not deduct';
  update public.garments set archived_at = null where id = '00000000-0000-0000-0000-0000000000e3';
  select item_points into n from public.reward_summary;    assert n = 3, 'restoring does not earn';

  -- Re-entering an ARCHIVED item as a new row earns 0 (the app should offer restore)
  update public.garments set archived_at = now() where id = '00000000-0000-0000-0000-0000000000e3';
  insert into public.garments (category, name, source) values ('hat', '  fictional   CAP ', 'manual');
  select item_points into n from public.reward_summary;    assert n = 3, 're-entry of archived item earns 0';

  -- User explicitly confirms "this is ANOTHER new item" (bought a second one): earns 1
  insert into public.garments (id, category, name, source, confirmed_distinct_item)
  values ('00000000-0000-0000-0000-0000000000e7', 'hat', 'Fictional Cap', 'manual', true);
  select item_points into n from public.reward_summary;    assert n = 4, 'confirmed new identical item earns 1';
  select count(*) into n from public.reward_ledger
   where garment_id = '00000000-0000-0000-0000-0000000000e7' and reason = 'confirmed_new_item';
  assert n = 1, 'ledger records the confirmation';
  -- ...and the confirmation cannot be added or removed afterwards
  begin
    update public.garments set confirmed_distinct_item = false
     where id = '00000000-0000-0000-0000-0000000000e7';
    assert false, 'confirmation flag must not be updatable';
  exception when insufficient_privilege then null;
  end;
  delete from public.garments where id = '00000000-0000-0000-0000-0000000000e7';
  select item_points into n from public.reward_summary;    assert n = 4, 'deleting the confirmed item keeps points';

  -- Permanent delete keeps points; re-adding the same photo earns 0
  insert into public.garments (id, category, source, image_original_path, content_hash)
  values ('00000000-0000-0000-0000-0000000000e4', 'shoes', 'flat',
          '00000000-0000-0000-0000-00000000000a/e4/original.webp', repeat('a', 64));
  select item_points into n from public.reward_summary;    assert n = 5, 'new photo item earns';
  delete from public.garments where id = '00000000-0000-0000-0000-0000000000e4';
  select item_points into n from public.reward_summary;    assert n = 5, 'permanent delete does not deduct';
  insert into public.garments (category, source, image_original_path, content_hash)
  values ('shoes', 'flat', '00000000-0000-0000-0000-00000000000a/e5/original.webp', repeat('a', 64));
  select item_points into n from public.reward_summary;    assert n = 5, 're-uploaded deleted photo earns 0';

  -- PERMANENTLY deleted item + user confirms "another new item" (same photo): earns 1,
  -- and a double submit of that confirmed save is still rewarded once
  insert into public.garments (id, category, source, image_original_path, content_hash, confirmed_distinct_item)
  values ('00000000-0000-0000-0000-0000000000e8', 'shoes', 'flat',
          '00000000-0000-0000-0000-00000000000a/e8/original.webp', repeat('a', 64), true);
  begin
    insert into public.garments (id, category, source, image_original_path, content_hash, confirmed_distinct_item)
    values ('00000000-0000-0000-0000-0000000000e8', 'shoes', 'flat',
            '00000000-0000-0000-0000-00000000000a/e8/original.webp', repeat('a', 64), true);
    assert false, 'confirmed double submit must fail on primary key';
  exception when unique_violation then null;
  end;
  select item_points into n from public.reward_summary;    assert n = 6, 'confirmed re-entry of deleted item earns 1, once';
  delete from public.garments where id = '00000000-0000-0000-0000-0000000000e8';

  -- A photo added later by an edit is still remembered after deletion
  delete from public.garments where id = '00000000-0000-0000-0000-0000000000e1';
  insert into public.garments (category, source, image_original_path, content_hash)
  values ('outerwear', 'flat', '00000000-0000-0000-0000-00000000000a/e6/original.webp', repeat('c', 64));
  select item_points into n from public.reward_summary;    assert n = 6, 'photo added by edit is remembered';

  -- Re-adding the same id after permanent delete never earns again
  insert into public.garments (id, category, name, source)
  values ('00000000-0000-0000-0000-0000000000e4', 'bag', 'Fictional Tote', 'manual');
  select item_points into n from public.reward_summary;    assert n = 6, 'same id is rewarded only once ever';

  -- Accepted gap: brand-new photo + brand-new name earns 1
  insert into public.garments (category, name, source) values ('shoes', 'Fictional Boots', 'manual');
  select item_points into n from public.reward_summary;    assert n = 7, 'genuinely new entry earns';

  -- Unnamed manual items are never treated as re-entries
  insert into public.garments (category, colors, source) values ('scarf', array['red'], 'manual');
  delete from public.garments where category = 'scarf';
  insert into public.garments (category, colors, source) values ('scarf', array['red'], 'manual');
  select item_points into n from public.reward_summary;    assert n = 9, 'unnamed items are not matched';

  -- Stable identity: id / user_id cannot be changed by the client
  begin
    update public.garments set id = gen_random_uuid() where id = '00000000-0000-0000-0000-0000000000e2';
    assert false, 'client must not change garment id';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.garments set user_id = '00000000-0000-0000-0000-00000000000b'
     where id = '00000000-0000-0000-0000-0000000000e2';
    assert false, 'client must not change garment owner';
  exception when insufficient_privilege then null;
  end;

  -- Editing keeps identity and the ledger / fingerprint links intact
  update public.garments set name = 'Edited Twin', colors = array['grey'], content_hash = repeat('d', 64)
   where id = '00000000-0000-0000-0000-0000000000e2';
  select count(*) into n from public.reward_ledger
   where garment_id = '00000000-0000-0000-0000-0000000000e2' and points = 1;
  assert n = 1, 'edited item keeps exactly one reward row';
  select count(*) into n from public.garment_fingerprints
   where garment_id = '00000000-0000-0000-0000-0000000000e2'
     and kind = 'attrs_sha256';
  assert n = 2, 'old and new attribute fingerprints both linked to the same id';
  select count(*) into n from public.garment_fingerprints
   where garment_id = '00000000-0000-0000-0000-0000000000e2'
     and kind = 'photo_sha256' and value = repeat('d', 64);
  assert n = 1, 'new photo fingerprint linked to the same id';

  -- Internal helper functions are not callable by the client
  begin
    perform public.record_garment_fingerprints(g) from public.garments g limit 1;
    assert false, 'record_garment_fingerprints must not be callable';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.garment_attrs_hash('top', null, 'x', array['red']);
    assert false, 'garment_attrs_hash must not be callable';
  exception when insufficient_privilege then null;
  end;

  -- Client cannot write the ledger or fingerprints directly
  begin
    insert into public.reward_ledger (user_id, garment_id, points, reason)
    values (auth.uid(), gen_random_uuid(), 1, 'new_item');
    assert false, 'ledger insert should fail';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.garment_fingerprints (user_id, garment_id, kind, value)
    values (auth.uid(), gen_random_uuid(), 'photo_sha256', repeat('f', 64));
    assert false, 'fingerprint insert should fail';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.reward_ledger set points = 1;
    assert false, 'ledger update should fail';
  exception when insufficient_privilege then null;
  end;

  -- No room credit yet
  begin
    perform public.claim_room('shoe_room');
    assert false, 'claim should fail without credit';
  exception when raise_exception then null;
  end;
end $$;

-- ---------- identity is immutable even for privileged roles ----------
reset role;
do $$
begin
  begin
    update public.garments set id = gen_random_uuid() where id = '00000000-0000-0000-0000-0000000000e2';
    assert false, 'even the owner role must not change garment id';
  exception when insufficient_privilege then null;
  end;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);

-- ---------- act as Bob ----------
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', true);

do $$
declare n int;
begin
  select count(*) into n from public.garments;             assert n = 0, 'bob cannot see alice garments';
  select count(*) into n from public.reward_ledger;        assert n = 0, 'bob cannot see alice rewards';
  select count(*) into n from public.garment_fingerprints; assert n = 0, 'bob cannot see alice fingerprints';
  select count(*) into n from public.profiles;             assert n = 1, 'bob sees only his profile';

  update public.garments set name = 'hacked';
  get diagnostics n = row_count;                           assert n = 0, 'bob cannot update alice garments';

  -- Alice's fingerprints do not affect Bob's rewards
  insert into public.garments (category, source, image_original_path, content_hash)
  values ('shoes', 'flat', '00000000-0000-0000-0000-00000000000b/x/original.webp', repeat('a', 64));
  select item_points into n from public.reward_summary;    assert n = 1, 'fingerprints are per user';

  -- Cannot attach Alice's garment to his own outfit (composite FK)
  insert into public.outfits (id) values ('00000000-0000-0000-0000-0000000000f1');
  begin
    insert into public.outfit_items (outfit_id, garment_id, slot)
    values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e2', 'top');
    assert false, 'bob must not reference alice garment';
  exception when foreign_key_violation then null;
  end;

  begin
    perform 1 from public.weather_cache;
    assert false, 'weather_cache must be server-only';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------- anonymous ----------
reset role;
set local role anon;
select set_config('request.jwt.claim.sub', '', true);

do $$
begin
  begin
    perform 1 from public.garments;
    assert false, 'anon must not read garments';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------- room unlock: 5 stars = 1 room, stars not spent (as Alice) ----------
reset role;
insert into public.garments (user_id, category, name, source)
select '00000000-0000-0000-0000-00000000000a', 'accessory', 'Fictional Item ' || g, 'manual'
from generate_series(1, 41) g;   -- 9 + 41 = 50 points => 5 stars => 1 room credit

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);

do $$
declare n int;
begin
  select stars into n from public.reward_summary;          assert n = 5, '50 points = 5 stars';
  perform public.claim_room('shoe_room');
  select count(*) into n from public.rooms;                assert n = 2, 'one room claimed';
  select stars into n from public.reward_summary;          assert n = 5, 'unlocking does not spend stars';
  begin
    perform public.claim_room('jewelry_room');
    assert false, 'second claim must fail (milestone already used)';
  exception when raise_exception then null;
  end;
end $$;

-- ---------- boundaries: 1 point / item, 10 points = 1 star, 5 stars = 1 room (as Carol) ----------
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', true);

do $$
declare
  r public.reward_summary;
  i int;
begin
  select * into r from public.reward_summary;
  assert r.item_points = 0 and r.stars = 0 and r.points_to_next_star = 10
     and r.room_credits = 0 and r.stars_to_next_room_credit = 5, 'new user starts at zero';

  for i in 1..51 loop
    insert into public.garments (category, name, source)
    values ('accessory', 'Boundary Item ' || i, 'manual');

    select * into r from public.reward_summary;
    assert r.item_points = i, format('item %s = %s points', i, i);

    if i = 9 then
      assert r.stars = 0 and r.points_to_next_star = 1, '9 items: 0 stars, 1 point to next star';
    elsif i = 10 then
      assert r.stars = 1 and r.points_to_next_star = 10, '10 items: 1 star';
    elsif i = 49 then
      assert r.stars = 4 and r.points_to_next_star = 1
         and r.room_credits = 0 and r.stars_to_next_room_credit = 1, '49 items: 4 stars, no room yet';
      begin
        perform public.claim_room('shoe_room');
        assert false, 'cannot claim a room at 49 items';
      exception when raise_exception then null;
      end;
    elsif i = 50 then
      assert r.stars = 5 and r.room_credits = 1 and r.room_credits_available = 1
         and r.stars_to_next_room_credit = 5, '50 items: 5 stars, 1 room credit';
      perform public.claim_room('shoe_room');
      select * into r from public.reward_summary;
      assert r.stars = 5 and r.rooms_claimed = 1 and r.room_credits_available = 0,
             'claiming keeps stars, uses the credit';
    elsif i = 51 then
      assert r.stars = 5 and r.points_to_next_star = 9 and r.room_credits_available = 0,
             '51 items: still 5 stars, credit already used';
      begin
        perform public.claim_room('jewelry_room');
        assert false, 'the same room credit cannot be used twice';
      exception when raise_exception then null;
      end;
    end if;
  end loop;

  -- Deleting, archiving and restoring at the boundary never changes totals
  delete from public.garments where name = 'Boundary Item 51';
  update public.garments set archived_at = now() where name = 'Boundary Item 50';
  update public.garments set archived_at = null  where name = 'Boundary Item 50';
  update public.garments set name = 'Boundary Item 50 renamed' where name = 'Boundary Item 50';
  select * into r from public.reward_summary;
  assert r.item_points = 51 and r.stars = 5, 'delete / archive / restore / edit keep 51 points';
end $$;

select 'ALL RLS/REWARD TESTS PASSED' as result;

rollback;
