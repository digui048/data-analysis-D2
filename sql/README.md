# SQL

MySQL 8 scripts, run in DBeaver in this order:

| Script | What it does |
|---|---|
| `00_setup.sql` | Explains how to load the dump and checks the row counts |
| `01_cleaning.sql` | Builds `users_clean`, `sessions_clean`, `levels_clean`, `transactions_clean` (dummy rows removed, group / period / month added) |
| `02_kpis.sql` | KPI overview by group (A/B) and period (pre / test / post) for the report |
| `03_exports.sql` | The 5 analysis tables exported to `data/processed/` |
| `04_easter_eggs.sql` | Data quality problems and unexpected findings |

## Loading the dump

The scripts do not name a schema, they run on the **active schema** of the DBeaver editor (selector in the editor toolbar). On the university server (`citmalumnes.upc.es`) we cannot create databases (`Access denied ... to database`), so each of us uses our own schema, which has the same name as the user. Our Delivery 1 tables (`UsersTable`, `SessionTable`, `PurchaseTable`, `ItemTable`) have different names, so the dump does not overwrite them.

1. In DBeaver, open a SQL editor on the connection and select your schema as the active one (or run `use <your_user>;`). `select database();` must return your schema, not `NULL`.
2. Load `delivery2_data.sql` (~150 MB, it takes a few minutes through the network):
   - DBeaver: *File* > *Open File* > `delivery2_data.sql`, check that the active schema is yours and run it with *Execute SQL Script* (Alt+X).
   - Terminal (if the MySQL client is installed): `mysql -h citmalumnes.upc.es -u <your_user> -p <your_user> < delivery2_data.sql`
3. Run `00_setup.sql` to check the row counts.

On a local MySQL you can create a separate schema first (`create database delivery2; use delivery2;`) and load the dump there.

## Exporting the CSV files

For each query of `03_exports.sql`: run it, then in the results panel *Export data* > *CSV* with these settings:

- Delimiter `,`, header at the top, quote character `"`, quote *only when needed*
- NULL values as empty
- Number formatting: **no thousands separator and `.` as decimal separator** (in *Format settings*, use the `en_US` locale or disable "Use grouping")
- Encoding UTF-8
- Output folder `data/processed/`, file names:

| Query | File | Expected rows |
|---|---|---|
| EXPORT 1 | `players.csv` | 13,940 |
| EXPORT 2 | `player_month.csv` | 47,985 |
| EXPORT 3 | `daily_kpis.csv` | 727 |
| EXPORT 4 | `level_stats.csv` | 2,050 |
| EXPORT 5 | `transactions.csv` | 26,029 |

If a file has a different number of rows, something went wrong in the cleaning step.
