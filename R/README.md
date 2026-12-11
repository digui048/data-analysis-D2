# R

Statistical analysis of the A/B test. Open `data-analysis-D2.Rproj` in RStudio (so the working directory is the repo root) and run the scripts in order. They read the CSV exports in `data/processed/` (see [`sql/README.md`](../sql/README.md)) and write to `output/`.

| Script | What it does | Output |
|---|---|---|
| `00_setup.R` | Packages (installed if missing), paths, test dates, plot style and helpers | - |
| `01_load_data.R` | Loads the 5 exports, runs the consistency checks and builds `player_period` and `test_players` | `tables/data_checks.csv` |
| `02_kpi_overview.R` | KPI tables by group and period, by month and by day, same as `sql/02_kpis.sql` (both must give the same numbers) | `tables/kpi_*.csv` |
| `03_eda.R` | Exploratory analysis of the whole game: players by country, sex and age, launch dates and daily growth, difficulty curve and level funnel, revenue by price point and how concentrated it is | `tables/eda_*`, `figures/eda_*` |
| `functions_stats.R` | Shared test functions used by 04, 05 and 06 (sourced by them, not run on its own) | - |
| `04_ab_test.R` | A/B tests on the test period: balance and pre-period (A/A) checks, p-values with Holm correction, confidence intervals, effect sizes, level-adjusted odds ratio and minimum detectable effects | `tables/ab_*`, `figures/ab_*` |
| `05_time_effects.R` | Pre / test / post difference-in-differences, monthly tests, daily evolution of DAU, conversion, ARPU and ARPPU with tests on the daily gap, trend inside the test, net revenue after the reset and boost stockpiling | `tables/time_*`, `figures/time_*` |
| `06_segments.R` | Test effect by country, sex, age group and sign-up date (before or during the test), with Holm correction inside each KPI and a Wald test of the group x segment interaction; the Bulgaria case (pre / test / post) and the effect without Bulgaria; boost success by level band | `tables/seg_*`, `figures/seg_*` |
| `07_easter_eggs.R` | Data anomalies and unexpected findings, with a test where it applies (purchases by hour, active players by weekday, D1 / D7 / D30 retention). `egg_summary.csv` lists every finding with its evidence and impact, including the ones found only in `sql/04_easter_eggs.sql` | `tables/egg_*`, `figures/egg_*` |
| `08_report_figures.R` | Compact figures without titles (the report captions explain them), built from the tables of 05 and 06: daily evolution of DAU, conversion and ARPU (used in the report) and Bulgaria vs the other countries (spare) | `figures/report_*` |
| `09_tableau_data.R` | Data for the Tableau dashboards: A and B values with CI in long format (all countries, Bulgaria and the other countries) and a check that `daily_country.csv` adds up to `daily_kpis.csv` | `tables/tableau_groups.csv` |
| `10_presentation_extras.R` | Extra tables for the presentation workbook: ARPPU A vs B in each period (same test as 04), and boosts used (level attempts played with a boost) per period and per day, with the daily A - B gap tested as in 05 | `tables/pres_*.csv` |
| `11_payers.R` | Payers vs non-payers (payer = at least one purchase during the test): daily active players per 100 players and level success rate per group and payer type, tests on the daily A - B gap and difference-in-differences, per-player tests with the group x payer interaction, and two checks for selection (a payer label fixed before the test, and how active the extra payers of A would need to be to explain the gap). Reads `daily_payer.csv` (SQL export 7) and checks it against `player_period` | `tables/payer_*`, `figures/payer_daily.png` |

In every figure blue is group A and orange is group B. Figures of the whole game, not split by group, use a neutral grey-blue, so the two group colours never mean anything else.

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

## Statistical tests

The unit of analysis is always the **player**: attempts of the same player are not independent, so testing on attempts would overstate the evidence. `functions_stats.R` has one function per kind of KPI, and all of them return a row with the same columns (value and CI per group, difference and its CI, lift %, p-value, effect size), so the results can be stacked and corrected together with Holm.

| Function | KPI type | Test | Effect size |
|---|---|---|---|
| `compare_props()` | Share of players with a 0/1 outcome (conversion, retention) | Two-proportion z-test | Cohen's h |
| `compare_means()` | Mean of a per-player value (revenue, active days) | Welch t-test, Mann-Whitney U as robust check, bootstrap CI | Cohen's d |
| `compare_ratio()` | Pooled rate over attempts (boost success, boost usage) | Binomial GLM on player counts with robust (sandwich) SE, bootstrap CI resampling players | Cohen's h, odds ratio |

Bootstrap uses 2,000 resamples and `set.seed(2020)` (set in `00_setup.R`), so the results are reproducible. `05_time_effects.R` also fits `lm(y ~ group * period)` with standard errors clustered by player for the difference-in-differences.

The time series are shown **by day** (one value per day and group, with a 7-day moving average). In `05_time_effects.R` each day is a paired observation (A and B on the same day): the mean daily gap per period uses Newey-West standard errors (7 lags) because consecutive days are correlated, with a Wilcoxon signed-rank test as robust check. The same players appear on many days, so these daily tests complement the player-level tests, they do not replace them.

In `06_segments.R` the same functions are run inside each segment, and the Holm correction is applied within each KPI (all the segments of one KPI form one family). A segment with a significant lift does not prove that the effect is different there, so the script also fits `group * segment` and tests the interaction with a Wald test on robust (HC0) standard errors: that is the test that says whether the effect really changes across segments. `11_payers.R` tests the group x payer interaction with quasi-Poisson models (counts, with the days since joining as offset) or binomial models (rates), with robust (HC0) standard errors; the lifts inside each payer type use the same functions as 04, with Holm over the table. `07_easter_eggs.R` uses a chi-square test against a flat distribution for purchases by hour, Kruskal-Wallis for active players by weekday and McNemar for D1 vs D30 retention of the same players.
