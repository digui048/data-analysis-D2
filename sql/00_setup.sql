-- =====================================================================
-- 00_setup.sql
-- Load the dump and check that it was loaded correctly.
--
-- The scripts do not name a schema: they run on the active schema of the
-- editor (DBeaver / Workbench) or on the database given to the mysql
-- client. We use a local MySQL server with a delivery2 schema.
--
-- Steps:
--   1. Create the schema and load the dump (terminal):
--        mysql -u root -p -e "create database delivery2 character set utf8mb4"
--        mysql -u root -p delivery2 < delivery2_data.sql
--      (or open delivery2_data.sql in DBeaver / Workbench with delivery2
--       as active schema and run it as a script)
--   2. Run the checks below with delivery2 as active schema.
--
-- On the university server (citmalumnes.upc.es) students cannot create
-- databases: there, use your personal schema (same name as your user).
-- =====================================================================

select database() as active_schema;


-- ---------------------------------------------------------------------
-- Row counts of the raw tables
-- Expected: users 13941, sessions 432133, levels 1553163, transactions 26030
-- (users, sessions and transactions contain one extra dummy row each,
--  removed in 01_cleaning.sql)
-- ---------------------------------------------------------------------
select 'users' as table_name, count(*) as n_rows from users
union all
select 'sessions', count(*) from sessions
union all
select 'levels', count(*) from levels
union all
select 'transactions', count(*) from transactions;


-- ---------------------------------------------------------------------
-- Quick look at each table
-- ---------------------------------------------------------------------
select * from users limit 10;
select * from sessions limit 10;
select * from levels limit 10;
select * from transactions limit 10;


-- ---------------------------------------------------------------------
-- Date range covered by the data
-- ---------------------------------------------------------------------
select min(start) as first_session, max(start) as last_session
from sessions
where start > '2000-01-01';
