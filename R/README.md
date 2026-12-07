# R

Statistical analysis of the A/B test. Open `data-analysis-D2.Rproj` in RStudio (so the working directory is the repo root) and run the scripts in order. They read the CSV exports in `data/processed/` (see [`sql/README.md`](../sql/README.md)) and write to `output/`.

| Script | What it does | Output |
|---|---|---|
| `00_setup.R` | Packages (installed if missing), paths, test dates, plot style and helpers | - |
| `01_load_data.R` | Loads the 5 exports, runs the consistency checks and builds `player_period` and `test_players` | `tables/data_checks.csv` |
| `02_kpi_overview.R` | KPI tables by group and period, same as `sql/02_kpis.sql` (both must give the same numbers) | `tables/kpi_*.csv` |
| `03_eda.R` | Exploratory analysis: growth, players, difficulty curve, revenue | `figures/eda_*` |
| `04_ab_test.R` | A/B tests on the test period: p-values, confidence intervals, effect sizes | `tables/ab_*`, `figures/ab_*` |
| `05_time_effects.R` | Pre / test / post comparison (difference-in-differences) and monthly evolution | `tables/time_*`, `figures/time_*` |
| `06_segments.R` | Effect by country, sex, age and level | `tables/seg_*`, `figures/seg_*` |
| `07_easter_eggs.R` | Data anomalies and unexpected findings | `tables/egg_*`, `figures/egg_*` |

`01_load_data.R` stops with an error if any check fails (wrong number of rows, totals that do not match between exports, missing values...). The most common cause is exporting from DBeaver with `,` as decimal separator.

Main objects available after `source("R/01_load_data.R")`:

| Object | One row per |
|---|---|
| `players` | player |
| `player_month` | player and month with activity |
| `player_period` | player and period with activity (pre / test / post), with rates per player |
| `test_players` | player active during the test (`player_period` filtered to `test`) |
| `daily` | day and group |
| `level_stats` | level, group, period and boost use |
| `transactions` | purchase |
