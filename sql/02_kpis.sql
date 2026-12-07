-- =====================================================================
-- 02_kpis.sql
-- KPI overview by test group (A = stronger boost, B = control) and
-- period (pre / test / post). These are the summary tables used in the
-- report. The statistical tests are done in R with the exports of
-- 03_exports.sql.
--
-- Requires: 01_cleaning.sql
-- =====================================================================

-- Runs on the active schema (see 00_setup.sql).
select database() as active_schema;


-- ---------------------------------------------------------------------
-- 1. Group sizes (sample ratio check: should be close to 50 / 50)
-- ---------------------------------------------------------------------
select
    test_group,
    count(*) as players,
    round(100 * count(*) / sum(count(*)) over (), 2) as pct_players
from users_clean
group by test_group;


-- ---------------------------------------------------------------------
-- 2. Group balance on demographics (randomisation check)
-- ---------------------------------------------------------------------
select
    test_group,
    count(*) as players,
    round(avg(age), 2) as avg_age,
    round(100 * avg(sex = 'F'), 2) as pct_female
from users_clean
group by test_group;

select
    country,
    sum(test_group = 'A') as players_a,
    sum(test_group = 'B') as players_b,
    round(100 * avg(test_group = 'A'), 2) as pct_a
from users_clean
group by country
order by country;

select
    join_period,
    sum(test_group = 'A') as players_a,
    sum(test_group = 'B') as players_b
from users_clean
group by join_period
order by field(join_period, 'pre', 'test', 'post');


-- ---------------------------------------------------------------------
-- 3. Engagement by group and period
-- ---------------------------------------------------------------------
select
    period,
    test_group,
    count(distinct player_id) as active_players,
    count(*) as sessions,
    round(count(*) / count(distinct player_id), 2) as sessions_per_player,
    round(avg(duration_sec) / 60, 2) as avg_session_min
from sessions_clean
group by period, test_group
order by field(period, 'pre', 'test', 'post'), test_group;


-- ---------------------------------------------------------------------
-- 4. Gameplay / difficulty by group and period
--    boost_usage_pct     : % of level attempts where a boost was used
--    boost_success_pct   : % of boosted attempts that ended in Success
--    no_boost_success_pct: same for attempts without boost (should not
--                          change, the test only modifies the boost)
-- ---------------------------------------------------------------------
select
    period,
    test_group,
    count(*) as attempts,
    round(count(*) / count(distinct player_id), 2) as attempts_per_player,
    round(100 * avg(is_success), 2) as success_pct,
    round(100 * avg(used_boost), 2) as boost_usage_pct,
    round(100 * sum(used_boost * is_success) / sum(used_boost), 2) as boost_success_pct,
    round(100 * sum((1 - used_boost) * is_success) / sum(1 - used_boost), 2) as no_boost_success_pct,
    round(100 * avg(result = 'Fail'), 2) as fail_pct,
    round(100 * avg(result = 'Abandon'), 2) as abandon_pct
from levels_clean
group by period, test_group
order by field(period, 'pre', 'test', 'post'), test_group;


-- ---------------------------------------------------------------------
-- 5. Monetisation by group and period
--    conversion = payers / active players
--    ARPU       = revenue / active players
--    ARPPU      = revenue / payers
-- ---------------------------------------------------------------------
with act as (
    select period, test_group, count(distinct player_id) as active_players
    from sessions_clean
    group by period, test_group
),
pay as (
    select
        period,
        test_group,
        count(distinct player_id) as payers,
        count(*) as transactions,
        sum(price) as revenue
    from transactions_clean
    group by period, test_group
)
select
    a.period,
    a.test_group,
    a.active_players,
    p.payers,
    round(100 * p.payers / a.active_players, 2) as conversion_pct,
    p.transactions,
    p.revenue,
    round(p.revenue / a.active_players, 2) as arpu,
    round(p.revenue / p.payers, 2) as arppu,
    round(p.revenue / p.transactions, 2) as avg_ticket
from act a
left join pay p on p.period = a.period and p.test_group = a.test_group
order by field(a.period, 'pre', 'test', 'post'), a.test_group;


-- ---------------------------------------------------------------------
-- 6. Items bought by group and period
-- ---------------------------------------------------------------------
select
    period,
    test_group,
    item_id,
    price,
    count(*) as purchases,
    sum(price) as revenue
from transactions_clean
group by period, test_group, item_id, price
order by field(period, 'pre', 'test', 'post'), test_group, item_id;


-- ---------------------------------------------------------------------
-- 7. Monthly evolution by group (time effect of the test)
-- ---------------------------------------------------------------------
with se as (
    select session_month, test_group, count(distinct player_id) as active_players
    from sessions_clean
    group by session_month, test_group
),
lv as (
    select
        session_month,
        test_group,
        round(100 * avg(used_boost), 2) as boost_usage_pct,
        round(100 * sum(used_boost * is_success) / sum(used_boost), 2) as boost_success_pct,
        round(100 * sum((1 - used_boost) * is_success) / sum(1 - used_boost), 2) as no_boost_success_pct,
        round(avg(level_number), 1) as avg_level_played
    from levels_clean
    group by session_month, test_group
),
tr as (
    select session_month, test_group, count(distinct player_id) as payers, sum(price) as revenue
    from transactions_clean
    group by session_month, test_group
)
select
    se.session_month as month,
    se.test_group,
    se.active_players,
    lv.boost_usage_pct,
    lv.boost_success_pct,
    lv.no_boost_success_pct,
    lv.avg_level_played,
    coalesce(tr.payers, 0) as payers,
    coalesce(tr.revenue, 0) as revenue,
    round(100 * coalesce(tr.payers, 0) / se.active_players, 2) as conversion_pct,
    round(coalesce(tr.revenue, 0) / se.active_players, 2) as arpu,
    round(tr.revenue / tr.payers, 2) as arppu
from se
left join lv on lv.session_month = se.session_month and lv.test_group = se.test_group
left join tr on tr.session_month = se.session_month and tr.test_group = se.test_group
order by se.session_month, se.test_group;


-- ---------------------------------------------------------------------
-- 8. Retention between periods
--    Of the players active in one period, how many come back in the next
-- ---------------------------------------------------------------------
with pre as (select distinct player_id, test_group from sessions_clean where period = 'pre'),
     tst as (select distinct player_id, test_group from sessions_clean where period = 'test'),
     pst as (select distinct player_id from sessions_clean where period = 'post')
select
    'pre -> test' as transition,
    p.test_group,
    count(*) as players,
    sum(t.player_id is not null) as returned,
    round(100 * avg(t.player_id is not null), 2) as returned_pct
from pre p
left join tst t on t.player_id = p.player_id
group by p.test_group
union all
select
    'test -> post',
    t.test_group,
    count(*),
    sum(p.player_id is not null),
    round(100 * avg(p.player_id is not null), 2)
from tst t
left join pst p on p.player_id = t.player_id
group by t.test_group;


-- ---------------------------------------------------------------------
-- 9. D1 / D7 / D30 retention by sign-up period and group
--    Only players who could be observed N days after sign-up are counted
--    (last day with data is 2020-12-30).
-- ---------------------------------------------------------------------
with ret as (
    select
        u.user_id,
        u.test_group,
        u.join_period,
        u.date_created,
        max(s.session_date = u.date_created + interval 1 day) as d1,
        max(s.session_date = u.date_created + interval 7 day) as d7,
        max(s.session_date = u.date_created + interval 30 day) as d30
    from users_clean u
    left join sessions_clean s on s.player_id = u.user_id
    group by u.user_id, u.test_group, u.join_period, u.date_created
)
select
    join_period,
    test_group,
    count(*) as new_players,
    round(100 * avg(case when date_created <= '2020-12-29' then coalesce(d1, 0) end), 2) as d1_retention_pct,
    round(100 * avg(case when date_created <= '2020-12-23' then coalesce(d7, 0) end), 2) as d7_retention_pct,
    round(100 * avg(case when date_created <= '2020-11-30' then coalesce(d30, 0) end), 2) as d30_retention_pct
from ret
group by join_period, test_group
order by field(join_period, 'pre', 'test', 'post'), test_group;


-- ---------------------------------------------------------------------
-- 10. Boost success during the test by segment (is the effect the same
--     for every type of player?)
-- ---------------------------------------------------------------------
select
    u.country,
    l.test_group,
    sum(l.used_boost) as boosted_attempts,
    round(100 * sum(l.used_boost * l.is_success) / sum(l.used_boost), 2) as boost_success_pct
from levels_clean l
join users_clean u on u.user_id = l.player_id
where l.period = 'test'
group by u.country, l.test_group
order by u.country, l.test_group;

select
    u.age_group,
    l.test_group,
    sum(l.used_boost) as boosted_attempts,
    round(100 * sum(l.used_boost * l.is_success) / sum(l.used_boost), 2) as boost_success_pct
from levels_clean l
join users_clean u on u.user_id = l.player_id
where l.period = 'test'
group by u.age_group, l.test_group
order by u.age_group, l.test_group;

select
    u.sex,
    l.test_group,
    sum(l.used_boost) as boosted_attempts,
    round(100 * sum(l.used_boost * l.is_success) / sum(l.used_boost), 2) as boost_success_pct
from levels_clean l
join users_clean u on u.user_id = l.player_id
where l.period = 'test'
group by u.sex, l.test_group
order by u.sex, l.test_group;


-- ---------------------------------------------------------------------
-- 11. Daily monetisation by group (daily version of queries 5 and 7)
--     One row per day and group, for the days with at least one session.
--     dau            : players with at least one session that day
--     payers         : players with at least one purchase that day
--     conversion_pct : payers / dau
--     arpu           : revenue / dau     (revenue per daily active user,
--                                         also called ARPDAU)
--     arppu          : revenue / payers  (NULL on days without payers)
--     Purchases are dated by the session they belong to, like the
--     sessions, so payers are always a subset of the active players.
-- ---------------------------------------------------------------------
with se as (
    select session_date, test_group, period, count(distinct player_id) as dau
    from sessions_clean
    group by session_date, test_group, period
),
tr as (
    select session_date, test_group, count(distinct player_id) as payers, sum(price) as revenue
    from transactions_clean
    group by session_date, test_group
)
select
    se.session_date as day,
    se.test_group,
    se.period,
    se.dau,
    coalesce(tr.payers, 0) as payers,
    coalesce(tr.revenue, 0) as revenue,
    round(100 * coalesce(tr.payers, 0) / se.dau, 2) as conversion_pct,
    round(coalesce(tr.revenue, 0) / se.dau, 3) as arpu,
    round(tr.revenue / tr.payers, 2) as arppu
from se
left join tr on tr.session_date = se.session_date and tr.test_group = se.test_group
order by se.session_date, se.test_group;
