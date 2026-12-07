-- =====================================================================
-- 04_easter_eggs.sql
-- Data quality problems and unexpected findings ("easter eggs").
-- Each query is independent. Numbers in the comments are what we got
-- when running them.
--
-- Requires: 01_cleaning.sql
-- =====================================================================

-- Runs on the active schema (see 00_setup.sql).
select database() as active_schema;


-- ---------------------------------------------------------------------
-- 1. Column names stored as a data row
--    users, sessions and transactions each have a dummy row with id 0
--    and date 0000-00-00 (the real ids also start at 0, so id 0 is
--    duplicated). Removed in 01_cleaning.sql.
-- ---------------------------------------------------------------------
select * from users where TestGroup not in ('A', 'B');
select * from sessions where `start` < '2000-01-01';
select * from transactions where `date` < '2000-01-01';


-- ---------------------------------------------------------------------
-- 2. The same person registered twice
--    Same name and email, different country and age. (1 case)
-- ---------------------------------------------------------------------
select u.*
from users u
join (
    select email
    from users
    group by email
    having count(*) > 1
) d on d.email = u.email
order by u.user_id;


-- ---------------------------------------------------------------------
-- 3. Referral system never used
--    Invided_By_ID (sic) is -1 for every player.
-- ---------------------------------------------------------------------
select Invided_By_ID, count(*) as players
from users
where TestGroup in ('A', 'B')
group by Invided_By_ID;


-- ---------------------------------------------------------------------
-- 4. Players that signed up but never played (108)
-- ---------------------------------------------------------------------
select u.test_group, count(*) as players_without_sessions
from users_clean u
where not exists (select 1 from sessions_clean s where s.player_id = u.user_id)
group by u.test_group;


-- ---------------------------------------------------------------------
-- 5. Players still split into A / B after the test ended
--    Players who joined from October on never had the stronger boost,
--    but they still have a test group. They must be excluded from the
--    A/B comparison.
-- ---------------------------------------------------------------------
select join_period, test_group, count(*) as players
from users_clean
group by join_period, test_group
order by field(join_period, 'pre', 'test', 'post'), test_group;


-- ---------------------------------------------------------------------
-- 6. Level attempts that last 0 seconds (7,545, 1,621 of them "Success")
-- ---------------------------------------------------------------------
select result, used_boost, count(*) as attempts
from levels_clean
where duration_sec = 0
group by result, used_boost
order by result, used_boost;


-- ---------------------------------------------------------------------
-- 7. Sessions of 0 seconds (596) and overlapping sessions of the same
--    player (a session starting before the previous one ended: 100)
-- ---------------------------------------------------------------------
select count(*) as zero_second_sessions
from sessions_clean
where duration_sec = 0;

with ordered as (
    select
        player_id,
        session_start,
        lag(session_end) over (partition by player_id order by session_start, session_id) as prev_end
    from sessions_clean
)
select count(*) as overlapping_sessions
from ordered
where session_start < prev_end;


-- ---------------------------------------------------------------------
-- 8. Players skipping levels or going back
--    Levels are linear (you must clear one to unlock the next), so the
--    level of the next attempt should be the same or +1.
-- ---------------------------------------------------------------------
with ordered as (
    select
        player_id,
        level_number - lag(level_number) over (
            partition by player_id order by attempt_start, level_id
        ) as jump
    from levels_clean
)
select
    case
        when jump < 0 then 'went back'
        when jump = 0 then 'same level'
        when jump = 1 then 'next level'
        else 'skipped levels'
    end as move,
    count(*) as attempts
from ordered
where jump is not null
group by move
order by attempts desc;


-- ---------------------------------------------------------------------
-- 9. Purchases recorded after the session had already ended
--    (about 60% of the transactions, up to ~18 minutes later)
-- ---------------------------------------------------------------------
select
    count(*) as transactions,
    sum(t.after_session_end) as after_session_end,
    round(100 * avg(t.after_session_end), 2) as pct_after_end,
    max(timestampdiff(second, s.session_end, t.transaction_date)) / 60 as max_minutes_after_end
from transactions_clean t
join sessions_clean s on s.session_id = t.session_id;


-- ---------------------------------------------------------------------
-- 10. Boosts are used much more often than they are bought
--     Every session with a purchase has a boosted attempt, but most
--     sessions with a boost have no purchase -> players seem to keep a
--     stock of boosts. This could explain why group A keeps using more
--     boosts after the reset while spending less (checked in R).
-- ---------------------------------------------------------------------
select
    (select count(distinct session_id) from levels_clean where used_boost = 1) as sessions_with_boost,
    (select count(distinct session_id) from transactions_clean) as sessions_with_purchase,
    (select count(distinct t.session_id)
       from transactions_clean t
      where exists (select 1 from levels_clean l
                     where l.session_id = t.session_id and l.used_boost = 1)) as purchase_sessions_with_boost;


-- ---------------------------------------------------------------------
-- 11. No day / night pattern: sessions are spread evenly over the 24 h
-- ---------------------------------------------------------------------
select hour(session_start) as hour_of_day, count(*) as sessions
from sessions_clean
group by hour_of_day
order by hour_of_day;


-- ---------------------------------------------------------------------
-- 12. Difficulty curve is not smooth: level 1 (38% success) is harder
--     than level 2 (46%), and level 3 is a spike (24%) before it settles
--     around 35% from level 4 on
-- ---------------------------------------------------------------------
select
    level_number,
    count(*) as attempts,
    round(100 * avg(is_success), 2) as success_pct
from levels_clean
where level_number <= 10
group by level_number
order by level_number;


-- ---------------------------------------------------------------------
-- 13. Staggered launch: Greece and Italy have no players in January
-- ---------------------------------------------------------------------
select country, min(date_created) as first_signup, count(*) as players
from users_clean
group by country
order by first_signup;


-- ---------------------------------------------------------------------
-- 14. Revenue concentration: share of revenue from the top payers
-- ---------------------------------------------------------------------
with spend as (
    select player_id, sum(price) as revenue
    from transactions_clean
    group by player_id
),
ranked as (
    select revenue, ntile(100) over (order by revenue desc) as percentile
    from spend
)
select
    count(*) as payers,
    round(100 * sum(case when percentile = 1 then revenue end) / sum(revenue), 2) as top1_pct_share,
    round(100 * sum(case when percentile <= 10 then revenue end) / sum(revenue), 2) as top10_pct_share,
    max(revenue) as max_spent_by_one_player
from ranked;
