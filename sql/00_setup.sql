-- =====================================================================
-- 00_setup.sql
-- Create the schema and check that the dump was loaded correctly.
--
-- Steps:
--   1. Run the first two statements below.
--   2. Load delivery2_data.sql into the delivery2 schema:
--        DBeaver: right click on delivery2 > Tools > Restore database
--                 (or open the file and run it with "Execute SQL Script", Alt+X)
--        Terminal: mysql -u root -p delivery2 < delivery2_data.sql
--   3. Run the checks at the end of this file.
-- =====================================================================

create database if not exists delivery2;
use delivery2;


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
