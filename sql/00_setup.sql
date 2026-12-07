-- =====================================================================
-- 00_setup.sql
-- Load the dump and check that it was loaded correctly.
--
-- The scripts do not name a schema: they run on the active schema of the
-- DBeaver editor. On the university server (citmalumnes.upc.es) we
-- cannot create databases, so we use our own schema, which has the same
-- name as the user (e.g. mariomr2). Our Delivery 1 tables (UsersTable,
-- SessionTable, ...) have different names, so the dump does not touch them.
--
-- Steps:
--   1. Select your schema as the active one (selector in the editor
--      toolbar, or run: use <your_user>;).
--   2. Load delivery2_data.sql into that schema:
--        DBeaver: open delivery2_data.sql, select the schema and run it
--                 with "Execute SQL Script" (Alt+X)
--        Terminal: mysql -h citmalumnes.upc.es -u <your_user> -p <your_user> < delivery2_data.sql
--   3. Run the checks below.
--
-- On a local MySQL you can create a separate schema first:
--   create database if not exists delivery2;
--   use delivery2;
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
