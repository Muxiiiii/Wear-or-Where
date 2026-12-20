-- =============================================================================
-- RLS + reward rules smoke test (plain SQL, no extensions needed)
-- -----------------------------------------------------------------------------
-- Run ONLY against a local or *dev* database, never prod:
--   psql "$DEV_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_and_rewards_test.sql
-- Everything runs inside one transaction and is rolled back at the end.
-- Uses two fictional users (Alice / Bob). No real data.
-- =============================================================================

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'alice@example.test'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@example.test');

-- ---------- act as Alice ----------
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);

do $$
declare n int; r record;
begin
  -- bootstrap trigger created profile + starter room
  select count(*) into n from public.profiles;            assert n = 1, 'alice sees own profile';
  select count(*) into n from public.rooms;               assert n = 1, 'alice has starter room';

  -- 12 manual items, one of them a duplicate of another (case/space differences)
  insert into public.garments (category, name, colors, source)
  select 'top', 'Fictional Tee ' || g, array['white'], 'manual' from generate_series(1, 11) g;
  insert into public.garments (id, category, name, colors, source)
  values ('00000000-0000-0000-0000-0000000000e1', 'top', '  fictional   tee 1 ', array['WHITE'], 'manual');

  select count(*) into n from public.garments;            assert n = 12, '12 garments saved';
  select item_points into n from public.reward_summary;   assert n = 11, 'duplicate manual item not rewarded';
  select stars into n from public.reward_summary;         assert n = 1,  '11 points = 1 star';

  -- photo item, then delete + re-add the same photo => no new point
  insert into public.garments (category, source, image_original_path, content_hash)
  values ('shoes', 'flat', '00000000-0000-0000-0000-00000000000a/x/original.webp', repeat('a', 64));
  delete from public.garments where content_hash = repeat('a', 64);
  insert into public.garments (category, source, image_original_path, content_hash)
  values ('shoes', 'flat', '00000000-0000-0000-0000-00000000000a/y/original.webp', repeat('a', 64));
  select item_points into n from public.reward_summary;   assert n = 12, 're-uploaded photo not rewarded twice';

  -- client cannot write the ledger directly
  begin
    insert into public.reward_ledger (user_id, dedupe_key) values (auth.uid(), 'cheat');
    assert false, 'ledger insert should fail';
  exception when insufficient_privilege then null;
  end;

  -- no room credit yet (needs 50 points)
  begin
    perform public.claim_room('shoe_room');
    assert false, 'claim should fail without credit';
  exception when raise_exception then null;
  end;
end $$;

-- ---------- act as Bob ----------
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', true);

do $$
declare n int;
begin
  select count(*) into n from public.garments;      assert n = 0, 'bob cannot see alice garments';
  select count(*) into n from public.reward_ledger; assert n = 0, 'bob cannot see alice rewards';
  select count(*) into n from public.profiles;      assert n = 1, 'bob sees only his profile';

  update public.garments set name = 'hacked';
  get diagnostics n = row_count;                    assert n = 0, 'bob cannot update alice garments';

  -- cannot attach Alice's garment to his own outfit (composite FK)
  insert into public.outfits (id) values ('00000000-0000-0000-0000-0000000000f1');
  begin
    insert into public.outfit_items (outfit_id, garment_id, slot)
    values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e1', 'top');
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

-- ---------- room unlock with enough points (as Alice) ----------
reset role;
insert into public.garments (user_id, category, name, source)
select '00000000-0000-0000-0000-00000000000a', 'accessory', 'Fictional Item ' || g, 'manual'
from generate_series(1, 40) g;   -- total 52 points => 5 stars => 1 credit

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);

do $$
declare n int;
begin
  perform public.claim_room('shoe_room');
  select count(*) into n from public.rooms;  assert n = 2, 'one room claimed';
  begin
    perform public.claim_room('jewelry_room');
    assert false, 'second claim must fail (milestone already used)';
  exception when raise_exception then null;
  end;
end $$;

select 'ALL RLS/REWARD TESTS PASSED' as result;

rollback;
