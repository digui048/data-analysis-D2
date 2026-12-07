-- =====================================================================
-- 01_cleaning.sql
-- Build clean tables from the raw dump. Everything after this script
-- (KPIs, exports, R, Tableau) uses only the *_clean tables.
--
-- What is cleaned:
--   * users, sessions and transactions contain a dummy row (the column
--     names inserted as data, with id 0 and date 0000-00-00). Removed.
--   * personal data (names, email) is not copied to the clean tables.
--   * usedBoost ('True'/'False' text) -> 0/1, Result -> is_success 0/1.
--   * prices stored as float -> decimal(10,2) so sums are exact.
--   * test group, period and month are added to every event table.
--
-- Periods (based on the START of the session, so a whole session always
-- belongs to one period):
--   pre  : before 2020-06-01   (original boost for everyone)
--   test : 2020-06-01 to 2020-09-30  (stronger boost for group A)
--   post : from 2020-10-01     (original boost for everyone again)
--
-- Runtime: around 1-3 minutes (levels has 1.5M rows).
-- =====================================================================

-- Runs on the active schema (see 00_setup.sql).
select database() as active_schema;


-- ---------------------------------------------------------------------
-- users_clean: one row per player
-- ---------------------------------------------------------------------
drop table if exists users_clean;

create table users_clean as
select
    u.user_id,
    u.TestGroup as test_group,
    u.sex,
    u.age,
    case
        when u.age < 25 then '18-24'
        when u.age < 35 then '25-34'
        when u.age < 45 then '35-44'
        else '45+'
    end as age_group,
    u.country,
    date(u.dateCreated) as date_created,
    case
        when u.dateCreated < '2020-06-01' then 'pre'
        when u.dateCreated < '2020-10-01' then 'test'
        else 'post'
    end as join_period
from users u
where u.TestGroup in ('A', 'B');

alter table users_clean
    modify test_group varchar(1),
    modify sex varchar(1),
    modify country varchar(20),
    add primary key (user_id);


-- ---------------------------------------------------------------------
-- sessions_clean: one row per session, with group and period
-- ---------------------------------------------------------------------
drop table if exists sessions_clean;

create table sessions_clean as
select
    s.session_id,
    s.player_id,
    u.test_group,
    s.`start` as session_start,
    s.`end` as session_end,
    date(s.`start`) as session_date,
    date_format(s.`start`, '%Y-%m') as session_month,
    case
        when s.`start` < '2020-06-01' then 'pre'
        when s.`start` < '2020-10-01' then 'test'
        else 'post'
    end as period,
    timestampdiff(second, s.`start`, s.`end`) as duration_sec
from sessions s
join users_clean u on u.user_id = s.player_id
where s.`start` > '2000-01-01';

alter table sessions_clean
    add primary key (session_id),
    add index idx_sessions_player (player_id),
    add index idx_sessions_date (session_date);


-- ---------------------------------------------------------------------
-- levels_clean: one row per level attempt
-- ---------------------------------------------------------------------
drop table if exists levels_clean;

create table levels_clean as
select
    l.level_id,
    l.session_id,
    s.player_id,
    s.test_group,
    s.session_date,
    s.session_month,
    s.period,
    l.`Level` as level_number,
    l.startDate as attempt_start,
    l.endDate as attempt_end,
    timestampdiff(second, l.startDate, l.endDate) as duration_sec,
    case when l.usedBoost = 'True' then 1 else 0 end as used_boost,
    l.Result as result,
    case when l.Result = 'Success' then 1 else 0 end as is_success
from levels l
join sessions_clean s on s.session_id = l.session_id;

alter table levels_clean
    add primary key (level_id),
    add index idx_levels_player (player_id),
    add index idx_levels_session (session_id),
    add index idx_levels_level (level_number);


-- ---------------------------------------------------------------------
-- transactions_clean: one row per purchase
-- ---------------------------------------------------------------------
drop table if exists transactions_clean;

create table transactions_clean as
select
    t.transaction_id,
    t.session_id,
    s.player_id,
    s.test_group,
    s.session_date,
    s.session_month,
    s.period,
    t.item_id,
    t.`level` as level_number,
    cast(round(t.totalPrice, 2) as decimal(10, 2)) as price,
    t.`date` as transaction_date,
    case when t.`date` > s.session_end then 1 else 0 end as after_session_end
from transactions t
join sessions_clean s on s.session_id = t.session_id
where t.`date` > '2000-01-01';

alter table transactions_clean
    add primary key (transaction_id),
    add index idx_tx_player (player_id),
    add index idx_tx_session (session_id);


-- ---------------------------------------------------------------------
-- Checks. Expected rows:
--   users_clean 13940 | sessions_clean 432132
--   levels_clean 1553163 | transactions_clean 26029
-- ---------------------------------------------------------------------
select 'users_clean' as table_name, count(*) as n_rows from users_clean
union all
select 'sessions_clean', count(*) from sessions_clean
union all
select 'levels_clean', count(*) from levels_clean
union all
select 'transactions_clean', count(*) from transactions_clean;
