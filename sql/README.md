# SQL

MySQL 8 scripts (tested on MySQL Server 8.4), run in this order:

| Script | What it does |
|---|---|
| `00_setup.sql` | Explains how to load the dump and checks the row counts |
| `01_cleaning.sql` | Builds `users_clean`, `sessions_clean`, `levels_clean`, `transactions_clean` (dummy rows removed, group / period / month added) |
| `02_kpis.sql` | KPI overview by group (A/B) and period (pre / test / post) for the report, plus the monthly and daily evolution (DAU, conversion, ARPU, ARPPU) |
| `03_exports.sql` | The 7 analysis tables exported to `data/processed/` (the 6th, daily by country, is only for Tableau; the 7th, daily by payer type, is only for `R/11_payers.R`) |
| `04_easter_eggs.sql` | Data quality problems and unexpected findings |
| `export_csv.sh` | Runs all the queries of `03_exports.sql` and writes the CSV files |

The scripts do not name a schema: they run on the **active schema** of the editor (DBeaver / MySQL Workbench) or on the database given to the `mysql` client. We use a local MySQL server with a `delivery2` schema. The university server (`citmalumnes.upc.es`) does not let students create databases, so there the scripts have to run on your personal schema instead.

## 1. Load the dump

```bash
mysql -u root -p -e "create database delivery2 character set utf8mb4"
mysql -u root -p delivery2 < delivery2_data.sql
```

It takes less than a minute on a local server. From DBeaver / Workbench you can also open `delivery2_data.sql` with `delivery2` as active schema and run it as a script (slower). Then run `00_setup.sql` to check the row counts.

## 2. Clean the data and compute the KPIs

```bash
mysql -u root -p delivery2 < sql/01_cleaning.sql
mysql -u root -p --table delivery2 < sql/02_kpis.sql
mysql -u root -p --table delivery2 < sql/04_easter_eggs.sql
```

Or open each script in DBeaver / Workbench and run it as a script.

## 3. Export the CSV files

From the repo root (Git Bash on Windows). To avoid typing the password for every query, save it once with `mysql_config_editor`:

```bash
mysql_config_editor set --login-path=delivery2 --host=127.0.0.1 --port=3306 --user=root --password
MYSQL="/c/Program Files/MySQL/MySQL Server 8.4/bin/mysql.exe" bash sql/export_csv.sh
```

Exporting by hand from DBeaver also works: run each query of `03_exports.sql` with *Execute* > *Export From Query* (exporting from the results panel may keep only the first 200 rows), CSV format, `,` as delimiter, header on top, empty NULLs, **"Format numbers" unchecked** (so the decimal separator is `.`), UTF-8 without BOM.

| Query | File | Expected rows |
|---|---|---|
| EXPORT 1 | `players.csv` | 13,940 |
| EXPORT 2 | `player_month.csv` | 47,985 |
| EXPORT 3 | `daily_kpis.csv` | 727 |
| EXPORT 4 | `level_stats.csv` | 2,050 |
| EXPORT 5 | `transactions.csv` | 26,029 |
| EXPORT 6 | `daily_country.csv` | 3,416 |
| EXPORT 7 | `daily_payer.csv` | 1,442 |

If a file has a different number of rows, something went wrong in the cleaning step. `R/01_load_data.R` checks all of this automatically.
