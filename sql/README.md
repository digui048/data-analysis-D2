# SQL

MySQL 8 scripts, run in DBeaver in this order:

| Script | What it does |
|---|---|
| `00_setup.sql` | Creates the `delivery2` schema, explains how to load the dump and checks the row counts |
| `01_cleaning.sql` | Builds `users_clean`, `sessions_clean`, `levels_clean`, `transactions_clean` (dummy rows removed, group / period / month added) |
| `02_kpis.sql` | KPI overview by group (A/B) and period (pre / test / post) for the report |
| `03_exports.sql` | The 5 analysis tables exported to `data/processed/` |
| `04_easter_eggs.sql` | Data quality problems and unexpected findings |

## Loading the dump

The dump does not create the database, so create it first (`00_setup.sql`, first two lines) and then load `delivery2_data.sql` into it. The file is ~150 MB, so the DBeaver SQL editor can be slow. The fastest options are:

- DBeaver: right click on `delivery2` > *Tools* > *Restore database* > select `delivery2_data.sql`.
- Terminal: `mysql -u root -p delivery2 < delivery2_data.sql`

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
