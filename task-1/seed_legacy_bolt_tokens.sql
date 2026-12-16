begin;

do $$
declare
  v_user uuid;
  v_seed_ids uuid[] := '{}';
  v_backfill_ids uuid[] := '{}';
  v_start_wk int;
  v_wk int;
  v_monday date;
  v_activity double precision;
  v_created_at timestamptz;
  v_spends int;
  v_s int;
  v_spend_ts timestamptz;
  v_last_ok timestamptz;
  v_row_count int;
  v_id1 uuid;
  v_id2 uuid;
  v_min_id uuid;
  v_max_id uuid;
  v_row_may04 uuid;
  v_row_may11 uuid;
  v_token_row record;
  v_spend_date date;
  v_cities text[] := array['Nairobi', 'Lisbon', 'Austin', 'Seoul', 'Accra', 'Lyon'];
  v_themes text[] := array['Rooftop', 'Live music', 'Brunch', 'Night market'];
  v_spend_choices int[] := array[0, 0, 1, 1, 2, 3, 4, 5];
  v_alex_id uuid;
  v_bri_id uuid;
begin
  -- Seed PRNG for deterministic replay
  perform setseed(0.2026);

  create temp table _spends_log (
    user_id uuid not null,
    spend_ts timestamptz not null
  ) on commit drop;

  -- 1. Insert 248 seed users into auth.users
  for i in 1..248 loop
    insert into auth.users (
      instance_id,
      id,
      aud,
      role,
      email,
      encrypted_password,
      email_confirmed_at,
      created_at,
      updated_at,
      raw_app_meta_data,
      raw_user_meta_data,
      confirmation_token,
      recovery_token,
      email_change_token_new,
      email_change
    )
    values (
      '00000000-0000-0000-0000-000000000000',
      gen_random_uuid(),
      'authenticated',
      'authenticated',
      'seed' || lpad(i::text, 3, '0') || '@example.test',
      '',
      '2026-01-19 00:00:00+00'::timestamptz,
      '2026-01-19 00:00:00+00'::timestamptz,
      '2026-01-19 00:00:00+00'::timestamptz,
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      '',
      '',
      '',
      ''
    )
    returning id into v_id1;

    v_seed_ids := array_append(v_seed_ids, v_id1);
  end loop;

  -- Pick 12 users at random for the batch backfill
  select array_agg(u_id)
  into v_backfill_ids
  from (
    select unnest(v_seed_ids) as u_id
    order by random()
    limit 12
  ) sub;

  -- 2. Weekly era: 2026-01-19 to 2026-05-14 (weeks 0..16, Mondays 2026-01-19..2026-05-11)
  foreach v_user in array v_seed_ids loop
    v_start_wk := floor(random() * 15)::int; -- 2026-01-19 (0) to 2026-04-27 (14)
    v_activity := 0.15 + random() * 0.45;
    v_row_count := 0;

    for v_wk in v_start_wk..16 loop
      -- Backfill users skip normal 2026-05-04 (15) and 2026-05-11 (16) and stay at <= 8 rows before backfill
      if v_user = any(v_backfill_ids) then
        if v_wk >= 15 or v_row_count >= 8 then
          exit;
        end if;
      else
        if v_row_count >= 10 then
          exit;
        end if;
      end if;

      if random() < v_activity then
        v_monday := date '2026-01-19' + (v_wk * 7);

        -- Random day 0..6, hour 7..23, minute 0..59, second 0..59
        v_created_at := (v_monday::timestamptz)
          + make_interval(
              days => floor(random() * 7)::int,
              hours => 7 + floor(random() * 17)::int,
              mins => floor(random() * 60)::int,
              secs => floor(random() * 60)::int
            );

        if v_created_at >= '2026-05-15 00:00:00+00'::timestamptz then
          v_created_at := (v_monday::timestamptz)
            + make_interval(
                days => floor(random() * 3)::int,
                hours => 7 + floor(random() * 17)::int,
                mins => floor(random() * 60)::int,
                secs => floor(random() * 60)::int
              );
        end if;

        v_spends := v_spend_choices[1 + floor(random() * 8)::int];
        v_spend_ts := v_created_at;
        v_last_ok := null;
        v_s := 0;

        for k in 1..v_spends loop
          v_spend_ts := v_spend_ts + ((3 + random() * 597) * interval '1 minute');
          if v_spend_ts >= (v_monday + 7)::timestamptz
             or v_spend_ts >= '2026-05-15 00:00:00+00'::timestamptz then
            exit;
          end if;
          v_s := v_s + 1;
          v_last_ok := v_spend_ts;
          insert into _spends_log (user_id, spend_ts) values (v_user, v_spend_ts);
        end loop;

        insert into public."BoltTokens" (
          "userId",
          "tokenCount",
          "weekStartDate",
          "totalGenerations",
          "lastUsedAt",
          "createdAt"
        )
        values (
          v_user,
          5 - v_s,
          v_monday,
          v_s,
          v_last_ok,
          v_created_at
        );

        v_row_count := v_row_count + 1;
      end if;
    end loop;

    -- Ensure every user has at least one row
    if v_row_count = 0 then
      if v_user = any(v_backfill_ids) then
        v_monday := date '2026-01-19' + (floor(random() * 15)::int * 7);
      else
        v_monday := date '2026-01-19' + (floor(random() * 17)::int * 7);
      end if;

      insert into public."BoltTokens" (
        "userId",
        "tokenCount",
        "weekStartDate",
        "totalGenerations",
        "lastUsedAt",
        "createdAt"
      )
      values (
        v_user,
        5,
        v_monday,
        0,
        null,
        (v_monday::timestamptz) + interval '9 hours'
      );
    end if;
  end loop;

  -- 3. Batch backfill for 12 users with tied createdAt on 2026-05-11 03:00:00+00
  for i in 1..12 loop
    v_id1 := gen_random_uuid();
    v_id2 := gen_random_uuid();
    while v_id2 = v_id1 loop
      v_id2 := gen_random_uuid();
    end loop;

    v_min_id := least(v_id1, v_id2);
    v_max_id := greatest(v_id1, v_id2);

    -- First 7 users: May 11 row gets smaller UUID; last 5: May 11 row gets larger UUID
    if i <= 7 then
      v_row_may11 := v_min_id;
      v_row_may04 := v_max_id;
    else
      v_row_may11 := v_max_id;
      v_row_may04 := v_min_id;
    end if;

    insert into public."BoltTokens" (
      id,
      "userId",
      "tokenCount",
      "weekStartDate",
      "totalGenerations",
      "lastUsedAt",
      "createdAt"
    )
    values
      (
        v_row_may04,
        v_backfill_ids[i],
        5,
        date '2026-05-04',
        0,
        null,
        '2026-05-11 03:00:00+00'::timestamptz
      ),
      (
        v_row_may11,
        v_backfill_ids[i],
        5,
        date '2026-05-11',
        0,
        null,
        '2026-05-11 03:00:00+00'::timestamptz
      );

    -- 1 to 3 spends on the 2026-05-11 row only
    v_spends := 1 + floor(random() * 3)::int;
    v_spend_ts := '2026-05-11 08:00:00+00'::timestamptz
      + (random() * extract(epoch from ('2026-05-14 23:59:00+00'::timestamptz - '2026-05-11 08:00:00+00'::timestamptz))) * interval '1 second';
    v_last_ok := null;
    v_s := 0;

    for k in 1..v_spends loop
      if k > 1 then
        v_spend_ts := v_spend_ts + ((20 + random() * 280) * interval '1 minute');
      end if;
      if v_spend_ts > '2026-05-14 23:59:00+00'::timestamptz then
        exit;
      end if;
      v_s := v_s + 1;
      v_last_ok := v_spend_ts;
      insert into _spends_log (user_id, spend_ts) values (v_backfill_ids[i], v_spend_ts);
    end loop;

    if v_s > 0 then
      update public."BoltTokens"
      set "tokenCount" = "tokenCount" - v_s,
          "totalGenerations" = "totalGenerations" + v_s,
          "lastUsedAt" = v_last_ok
      where id = v_row_may11;
    end if;
  end loop;

  -- 4. May 15 migration: set cycleStartDate to UTC date of createdAt
  update public."BoltTokens"
  set "cycleStartDate" = ("createdAt" at time zone 'UTC')::date;

  -- 5. Consolidated era: 2026-05-15 to 2026-05-26 (excluding the 12 backfill users)
  foreach v_user in array v_seed_ids loop
    if v_user = any(v_backfill_ids) then
      continue;
    end if;

    if random() < 0.45 then
      select *
      into v_token_row
      from public."BoltTokens"
      where "userId" = v_user
      order by "createdAt" desc, id desc
      limit 1;

      if found then
        v_spends := 1 + floor(random() * 6)::int;
        v_spend_ts := '2026-05-15 00:00:00+00'::timestamptz + ((1 + random() * 59) * interval '1 hour');

        for k in 1..v_spends loop
          if k > 1 then
            v_spend_ts := v_spend_ts + ((1 + random() * 39) * interval '1 hour');
          end if;
          if v_spend_ts > '2026-05-26 23:00:00+00'::timestamptz then
            exit;
          end if;

          v_spend_date := (v_spend_ts at time zone 'UTC')::date;

          if (v_spend_date - v_token_row."weekStartDate") >= 7 then
            v_token_row."tokenCount" := 7;
            v_token_row."weekStartDate" := v_spend_date;
          end if;

          if v_token_row."tokenCount" > 0 then
            v_token_row."tokenCount" := v_token_row."tokenCount" - 1;
            v_token_row."totalGenerations" := v_token_row."totalGenerations" + 1;
            v_token_row."lastUsedAt" := v_spend_ts;
            insert into _spends_log (user_id, spend_ts) values (v_user, v_spend_ts);
          end if;
        end loop;

        update public."BoltTokens"
        set "tokenCount" = v_token_row."tokenCount",
            "weekStartDate" = v_token_row."weekStartDate",
            "totalGenerations" = v_token_row."totalGenerations",
            "lastUsedAt" = v_token_row."lastUsedAt"
        where id = v_token_row.id;
      end if;
    end if;
  end loop;

  -- 6. Usage log for successful spends at or after 2026-03-02 00:00:00+00
  insert into public."BoltTokenUsage" (
    "userId",
    "cityName",
    "themeName",
    success,
    refunded,
    "groupFlowId",
    "createdAt"
  )
  select
    s.user_id,
    v_cities[1 + floor(random() * array_length(v_cities, 1))::int],
    v_themes[1 + floor(random() * array_length(v_themes, 1))::int],
    true,
    false,
    null,
    s.spend_ts
  from _spends_log s
  where s.spend_ts >= '2026-03-02 00:00:00+00'::timestamptz;

  -- 7. Set updatedAt to lastUsedAt if not null, otherwise createdAt
  update public."BoltTokens"
  set "updatedAt" = coalesce("lastUsedAt", "createdAt");

  -- 8. Test users: alex.test@litplanz.dev and bri.test@litplanz.dev
  select id into v_alex_id from auth.users where email = 'alex.test@litplanz.dev';
  if v_alex_id is null then
    raise exception 'Missing test user alex.test@litplanz.dev';
  end if;

  select id into v_bri_id from auth.users where email = 'bri.test@litplanz.dev';
  if v_bri_id is null then
    raise exception 'Missing test user bri.test@litplanz.dev';
  end if;

  insert into public."BoltTokens" (
    "userId",
    "tokenCount",
    "weekStartDate",
    "cycleStartDate",
    "totalGenerations",
    "lastUsedAt",
    "createdAt",
    "updatedAt"
  )
  values
    (
      v_alex_id,
      7,
      date '2026-05-20',
      date '2026-05-20',
      0,
      null,
      '2026-05-20 10:00:00+00'::timestamptz,
      '2026-05-20 10:00:00+00'::timestamptz
    ),
    (
      v_bri_id,
      7,
      date '2026-05-20',
      date '2026-05-20',
      0,
      null,
      '2026-05-20 10:00:00+00'::timestamptz,
      '2026-05-20 10:00:00+00'::timestamptz
    );
end;
$$;

commit;