-- =====================================================================
-- 03_exports.sql
-- Analysis tables exported to data/processed/ as CSV. They are the input
-- of the R scripts and of the Tableau dashboards.
--
-- Run each query and export the result with the file name given in its
-- header (export settings in sql/README.md).
--
-- Requires: 01_cleaning.sql
-- =====================================================================

-- Runs on the active schema (see 00_setup.sql).
select database() as active_schema;


-- ---------------------------------------------------------------------
-- EXPORT 1 -> data/processed/players.csv
-- One row per player: profile, lifetime activity and D1/D7/D30 retention
-- (retention is NULL when it cannot be observed yet).
-- ---------------------------------------------------------------------
with ses as (
    select
        player_id,
        count(*) as total_sessions,
        count(distinct session_date) as total_active_days,
        min(session_date) as first_session,
        max(session_date) as last_session
    from sessions_clean
    group by player_id
),
ret as (
    select
        u.user_id,
        max(s.session_date = u.date_created + interval 1 day) as d1,
        max(s.session_date = u.date_created + interval 7 day) as d7,
        max(s.session_date = u.date_created + interval 30 day) as d30
    from users_clean u
    join sessions_clean s on s.player_id = u.user_id
    group by u.user_id
),
lv as (
    select player_id, count(*) as total_attempts, max(level_number) as max_level
    from levels_clean
    group by player_id
),
tr as (
    select player_id, count(*) as total_transactions, sum(price) as total_revenue
    from transactions_clean
    group by player_id
)
select
    u.user_id as player_id,
    u.test_group,
    u.sex,
    u.age,
    u.age_group,
    u.country,
    u.date_created,
    u.join_period,
    ses.first_session,
    ses.last_session,
    coalesce(ses.total_sessions, 0) as total_sessions,
    coalesce(ses.total_active_days, 0) as total_active_days,
    coalesce(lv.total_attempts, 0) as total_attempts,
    lv.max_level,
    coalesce(tr.total_transactions, 0) as total_transactions,
    coalesce(tr.total_revenue, 0) as total_revenue,
    case when u.date_created <= '2020-12-29' then coalesce(ret.d1, 0) end as ret_d1,
    case when u.date_created <= '2020-12-23' then coalesce(ret.d7, 0) end as ret_d7,
    case when u.date_created <= '2020-11-30' then coalesce(ret.d30, 0) end as ret_d30
from users_clean u
left join ses on ses.player_id = u.user_id
left join ret on ret.user_id = u.user_id
left join lv on lv.player_id = u.user_id
left join tr on tr.player_id = u.user_id
order by u.user_id;


-- ---------------------------------------------------------------------
-- EXPORT 2 -> data/processed/player_month.csv
-- One row per player and month in which the player had at least one
-- session. Main table for the A/B tests (the player is the unit of
-- analysis, not the single level attempt).
-- ---------------------------------------------------------------------
with se as (
    select
        player_id,
        session_month,
        period,
        count(*) as sessions,
        count(distinct session_date) as active_days,
        round(sum(duration_sec) / 60, 2) as playtime_min
    from sessions_clean
    group by player_id, session_month, period
),
lv as (
    select
        player_id,
        session_month,
        count(*) as attempts,
        sum(is_success) as successes,
        sum(result = 'Fail') as fails,
        sum(result = 'Abandon') as abandons,
        sum(used_boost) as boost_attempts,
        sum(used_boost * is_success) as boost_successes,
        min(level_number) as min_level,
        max(level_number) as max_level,
        count(distinct case when is_success = 1 then level_number end) as levels_cleared
    from levels_clean
    group by player_id, session_month
),
tr as (
    select
        player_id,
        session_month,
        count(*) as transactions,
        sum(price) as revenue
    from transactions_clean
    group by player_id, session_month
)
select
    se.player_id,
    u.test_group,
    se.session_month as month,
    se.period,
    se.sessions,
    se.active_days,
    se.playtime_min,
    coalesce(lv.attempts, 0) as attempts,
    coalesce(lv.successes, 0) as successes,
    coalesce(lv.fails, 0) as fails,
    coalesce(lv.abandons, 0) as abandons,
    coalesce(lv.boost_attempts, 0) as boost_attempts,
    coalesce(lv.boost_successes, 0) as boost_successes,
    lv.min_level,
    lv.max_level,
    coalesce(lv.levels_cleared, 0) as levels_cleared,
    coalesce(tr.transactions, 0) as transactions,
    coalesce(tr.revenue, 0) as revenue
from se
join users_clean u on u.user_id = se.player_id
left join lv on lv.player_id = se.player_id and lv.session_month = se.session_month
left join tr on tr.player_id = se.player_id and tr.session_month = se.session_month
order by se.player_id, se.session_month;


-- ---------------------------------------------------------------------
-- EXPORT 3 -> data/processed/daily_kpis.csv
-- One row per day and group. Used for the time series (Tableau + R).
-- ---------------------------------------------------------------------
with days as (
    select session_date as day, test_group from sessions_clean
    union
    select date_created, test_group from users_clean
),
nu as (
    select date_created as day, test_group, count(*) as new_players
    from users_clean
    group by date_created, test_group
),
se as (
    select
        session_date as day,
        test_group,
        count(distinct player_id) as dau,
        count(*) as sessions,
        round(sum(duration_sec) / 60, 2) as playtime_min
    from sessions_clean
    group by session_date, test_group
),
lv as (
    select
        session_date as day,
        test_group,
        count(*) as attempts,
        sum(is_success) as successes,
        sum(used_boost) as boost_attempts,
        sum(used_boost * is_success) as boost_successes
    from levels_clean
    group by session_date, test_group
),
tr as (
    select
        session_date as day,
        test_group,
        count(*) as transactions,
        count(distinct player_id) as payers,
        sum(price) as revenue
    from transactions_clean
    group by session_date, test_group
)
select
    d.day,
    d.test_group,
    case
        when d.day < '2020-06-01' then 'pre'
        when d.day < '2020-10-01' then 'test'
        else 'post'
    end as period,
    coalesce(nu.new_players, 0) as new_players,
    coalesce(se.dau, 0) as dau,
    coalesce(se.sessions, 0) as sessions,
    coalesce(se.playtime_min, 0) as playtime_min,
    coalesce(lv.attempts, 0) as attempts,
    coalesce(lv.successes, 0) as successes,
    coalesce(lv.boost_attempts, 0) as boost_attempts,
    coalesce(lv.boost_successes, 0) as boost_successes,
    coalesce(tr.transactions, 0) as transactions,
    coalesce(tr.payers, 0) as payers,
    coalesce(tr.revenue, 0) as revenue
from days d
left join nu on nu.day = d.day and nu.test_group = d.test_group
left join se on se.day = d.day and se.test_group = d.test_group
left join lv on lv.day = d.day and lv.test_group = d.test_group
left join tr on tr.day = d.day and tr.test_group = d.test_group
order by d.day, d.test_group;


-- ---------------------------------------------------------------------
-- EXPORT 4 -> data/processed/level_stats.csv
-- One row per level, group, period and boost use. Difficulty curve and
-- boost effect per level.
-- ---------------------------------------------------------------------
select
    level_number,
    test_group,
    period,
    used_boost,
    count(*) as attempts,
    sum(is_success) as successes,
    sum(result = 'Fail') as fails,
    sum(result = 'Abandon') as abandons,
    count(distinct player_id) as players,
    round(avg(duration_sec), 1) as avg_duration_sec
from levels_clean
group by level_number, test_group, period, used_boost
order by level_number, test_group, field(period, 'pre', 'test', 'post'), used_boost;


-- ---------------------------------------------------------------------
-- EXPORT 5 -> data/processed/transactions.csv
-- One row per purchase (clean).
-- ---------------------------------------------------------------------
select
    transaction_id,
    player_id,
    test_group,
    period,
    session_date,
    transaction_date,
    item_id,
    level_number,
    price,
    after_session_end
from transactions_clean
order by transaction_id;


-- ---------------------------------------------------------------------
-- EXPORT 6 -> data/processed/daily_country.csv
-- Same as EXPORT 3, also split by country: one row per day, group and
-- country. For the Tableau daily dashboard with a country filter. The
-- counts of all countries add up to daily_kpis.csv.
-- ---------------------------------------------------------------------
with days as (
    select s.session_date as day, s.test_group, u.country
    from sessions_clean s
    join users_clean u on u.user_id = s.player_id
    union
    select date_created, test_group, country from users_clean
),
nu as (
    select date_created as day, test_group, country, count(*) as new_players
    from users_clean
    group by date_created, test_group, country
),
se as (
    select
        s.session_date as day,
        s.test_group,
        u.country,
        count(distinct s.player_id) as dau,
        count(*) as sessions,
        round(sum(s.duration_sec) / 60, 2) as playtime_min
    from sessions_clean s
    join users_clean u on u.user_id = s.player_id
    group by s.session_date, s.test_group, u.country
),
lv as (
    select
        l.session_date as day,
        l.test_group,
        u.country,
        count(*) as attempts,
        sum(l.is_success) as successes,
        sum(l.used_boost) as boost_attempts,
        sum(l.used_boost * l.is_success) as boost_successes
    from levels_clean l
    join users_clean u on u.user_id = l.player_id
    group by l.session_date, l.test_group, u.country
),
tr as (
    select
        t.session_date as day,
        t.test_group,
        u.country,
        count(*) as transactions,
        count(distinct t.player_id) as payers,
        sum(t.price) as revenue
    from transactions_clean t
    join users_clean u on u.user_id = t.player_id
    group by t.session_date, t.test_group, u.country
)
select
    d.day,
    d.test_group,
    d.country,
    case
        when d.day < '2020-06-01' then 'pre'
        when d.day < '2020-10-01' then 'test'
        else 'post'
    end as period,
    coalesce(nu.new_players, 0) as new_players,
    coalesce(se.dau, 0) as dau,
    coalesce(se.sessions, 0) as sessions,
    coalesce(se.playtime_min, 0) as playtime_min,
    coalesce(lv.attempts, 0) as attempts,
    coalesce(lv.successes, 0) as successes,
    coalesce(lv.boost_attempts, 0) as boost_attempts,
    coalesce(lv.boost_successes, 0) as boost_successes,
    coalesce(tr.transactions, 0) as transactions,
    coalesce(tr.payers, 0) as payers,
    coalesce(tr.revenue, 0) as revenue
from days d
left join nu on nu.day = d.day and nu.test_group = d.test_group and nu.country = d.country
left join se on se.day = d.day and se.test_group = d.test_group and se.country = d.country
left join lv on lv.day = d.day and lv.test_group = d.test_group and lv.country = d.country
left join tr on tr.day = d.day and tr.test_group = d.test_group and tr.country = d.country
order by d.day, d.test_group, d.country;


-- ---------------------------------------------------------------------
-- EXPORT 7 -> data/processed/daily_payer.csv
-- Daily activity of the A/B population (players with at least one
-- session during the test), split into payers (at least one purchase
-- between 2020-06-01 and 2020-09-30) and non-payers. One row per day,
-- group and payer type with activity. Used to see which players play
-- less in group A (R/11_payers.R).
-- ---------------------------------------------------------------------
with tp as (
    select distinct player_id, test_group
    from sessions_clean
    where period = 'test'
),
test_payers as (
    select distinct player_id
    from transactions_clean
    where period = 'test'
),
pl as (
    select
        tp.player_id,
        tp.test_group,
        case when p.player_id is null then 'Non-payer' else 'Payer' end as payer_type
    from tp
    left join test_payers p on p.player_id = tp.player_id
),
se as (
    select
        s.session_date as day,
        pl.test_group,
        pl.payer_type,
        count(distinct s.player_id) as dau,
        count(*) as sessions,
        round(sum(s.duration_sec) / 60, 2) as playtime_min
    from sessions_clean s
    join pl on pl.player_id = s.player_id
    group by s.session_date, pl.test_group, pl.payer_type
),
lv as (
    select
        l.session_date as day,
        pl.test_group,
        pl.payer_type,
        count(*) as attempts,
        sum(l.is_success) as successes,
        sum(l.used_boost) as boost_attempts,
        sum(l.used_boost * l.is_success) as boost_successes
    from levels_clean l
    join pl on pl.player_id = l.player_id
    group by l.session_date, pl.test_group, pl.payer_type
),
tr as (
    select
        t.session_date as day,
        pl.test_group,
        pl.payer_type,
        count(*) as transactions,
        sum(t.price) as revenue
    from transactions_clean t
    join pl on pl.player_id = t.player_id
    group by t.session_date, pl.test_group, pl.payer_type
)
select
    se.day,
    se.test_group,
    se.payer_type,
    case
        when se.day < '2020-06-01' then 'pre'
        when se.day < '2020-10-01' then 'test'
        else 'post'
    end as period,
    se.dau,
    se.sessions,
    se.playtime_min,
    coalesce(lv.attempts, 0) as attempts,
    coalesce(lv.successes, 0) as successes,
    coalesce(lv.boost_attempts, 0) as boost_attempts,
    coalesce(lv.boost_successes, 0) as boost_successes,
    coalesce(tr.transactions, 0) as transactions,
    coalesce(tr.revenue, 0) as revenue
from se
left join lv on lv.day = se.day and lv.test_group = se.test_group and lv.payer_type = se.payer_type
left join tr on tr.day = se.day and tr.test_group = se.test_group and tr.payer_type = se.payer_type
order by se.day, se.test_group, se.payer_type;
