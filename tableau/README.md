# Tableau

Step-by-step guide to build the Tableau workbook in class (Thursday 10 December). The dashboards follow the story of the report: what changed during the test, how it changed over time, who reacted and what else the data show. Time series are shown **by day**, as the professor asked.

| Priority | Dashboard | Message | Time |
|---|---|---|---|
| Must | 1. Daily KPIs | Conversion and ARPU of A jump on 1 June and fall back on 1 October | 40 min |
| Must | 2. A/B test result | A pays much more but plays less | 25 min |
| Should | 3. Effect over time | The gain fades and play time does not recover | 20 min |
| Should | 4. Who reacts | Bulgaria drives the extra boost use; sex and age do not matter | 25 min |
| Nice | 5. Game insights | Difficulty walls at levels 3 and 13; the data look simulated | 20 min |
| Nice | Story | The six points of the report in order | 15 min |

Build them in this order: if time runs out, the first two already answer the case question.

## 0. Setup (15 min)

1. **Get the data.** On the class computer open the repo on GitHub, *Code* > *Download ZIP* and unzip it (for example on the Desktop). If the repo is private, sign in to GitHub first.
2. **Connect the files.** In Tableau: *Connect* > *Text file* and open the first file of the table below. Add every other file the same way with *Data* > *New Data Source* > *Text file*. Each file is its own data source: no joins are needed.
3. **Decimal separator.** If prices such as `0.99` appear as text or as `99`, right-click the data source in the *Data* pane > *Text File Properties...* > *Locale*: **English (United States)**. The CSV files use `.` as decimal separator.
4. **Group colours and names** (do it in every data source that has `test_group`):
   - Right-click `test_group` > *Aliases...*: `A` = **A - stronger boost**, `B` = **B - control**.
   - Put `test_group` on *Color* > *Edit Colors...* > select each group and set the colour. To type a custom colour double-click the group, which opens the colour picker (RGB values below).

   | Use | Hex | RGB |
   |---|---|---|
   | Group A | `#257de0` | 37, 125, 224 |
   | Group B | `#f47230` | 244, 114, 48 |
   | Whole game (not split by group) | `#4d5b6a` | 77, 91, 106 |
   | Not significant / secondary | `#9e9e9e` | 158, 158, 158 |

   Blue and orange always mean A and B, in the report and in Tableau, so do not use them for anything else.
5. **Period order.** Wherever `period` appears, sort it manually: *pre*, *test*, *post* (right-click > *Sort* > *Manual*), and give aliases *Pre-test*, *Test*, *Post-test*.

### Files

| File | One row per | Dashboard |
|---|---|---|
| `data/processed/daily_country.csv` | day, group and country | 1 |
| `output/tables/ab_test_results.csv` | KPI (A vs B during the test, with p-values and CIs) | 2 |
| `output/tables/tableau_groups.csv` | region, period, KPI and group (value with CI, long format) | 2, 4 |
| `output/tables/time_lift_test.csv` | month of the test and KPI | 3 |
| `output/tables/time_period_means.csv` | period, group and KPI | 3 |
| `output/tables/seg_results.csv` | segment and KPI | 4 |
| `output/tables/seg_heterogeneity.csv` | segment dimension and KPI (interaction test) | 4 |
| `data/processed/level_stats.csv` | level, group, period and boost use | 5 |
| `data/processed/transactions.csv` | purchase | 5 |
| `data/processed/players.csv` | player | 5 |

Tableau may show the column names with spaces and capitals (`lift_ci_low` becomes *Lift Ci Low*). This guide uses the names of the CSV files.

Shares and rates in `output/tables/` are stored between 0 and 1 (format them as percentage), except the `lift_pct`, `lift_ci_low` and `lift_ci_high` columns, which are already percentages (49.6 means +49.6%).

## 1. Daily KPIs (must, 40 min)

Data source: `daily_country.csv`.

**Calculated fields** (*Analysis* > *Create Calculated Field*). They divide sums, so they stay correct when you filter by country or group by week:

```
Active players       SUM([dau])
Conversion rate      SUM([payers]) / SUM([dau])
ARPU                 SUM([revenue]) / SUM([dau])
ARPPU                IIF(SUM([payers]) > 0, SUM([revenue]) / SUM([payers]), NULL)
Boost usage rate     SUM([boost_attempts]) / SUM([attempts])
Boost success rate   IIF(SUM([boost_attempts]) > 0, SUM([boost_successes]) / SUM([boost_attempts]), NULL)
```

**Test period band.** Create two parameters of type *Date*: `Test start` = 2020-06-01 and `Test end` = 2020-09-30. In every daily sheet: *Analytics* pane > drag *Reference Band* > *Table*, *Band From* = `Test start`, *Band To* = `Test end`, light grey fill, no line.

**Sheet "Daily conversion"** (build this one completely, then duplicate it):

1. Drag `day` to *Columns*, right-click it > **Exact Date**, then **Continuous** (green pill).
2. Drag `Conversion rate` to *Rows* **twice**.
3. Second pill: right-click > *Quick Table Calculation* > *Moving Average*. Then right-click > *Edit Table Calculation...*: average of the **6 previous values and the current one**, *Compute using* > *Specific dimensions* > only `day` checked.
4. Drag `test_group` to *Color* on the *All* marks card and `period` to *Detail*. With `period` on Detail the 7-day average restarts at 1 June and 1 October, like in the report.
5. Right-click the second pill on *Rows* > *Dual Axis*, then right-click the right axis > *Synchronize Axis* and untick *Show Header* to hide it.
6. First marks card (daily value): line, thin, 30 % opacity. Second marks card (7-day average): line, thicker.
7. Format the axis as percentage (one decimal) and add the test period band.

Duplicate the sheet three times and replace `Conversion rate` by `Active players`, `ARPU` and `ARPPU` in both pills. Redo the table calculation of step 3 (it is not kept when the field changes). Optional fifth sheet: `Boost usage rate`.

**Dashboard 1.** Stack the four sheets (Active players, Conversion rate, ARPU, ARPPU), one legend for the group and a `country` filter: right-click the filter > *Apply to Worksheets* > *All Using This Data Source*, shown as a multiple-values dropdown. Title: *Daily KPIs by group: conversion and ARPU of A jump while the stronger boost is active*. With the filter you can show Bulgaria on its own, where B's daily conversion during the test is under 1%.

Check (all countries, whole test period): conversion **13.64%** A vs **5.17%** B, ARPU **2.13** vs **0.71**, ARPPU **15.64** vs **13.77**, boost usage rate **15.59%** vs **10.34%**. After the reset: conversion **4.87%** vs **5.00%**. These are ratios of the period sums, so they differ slightly from the means of the daily values in the report (13.6% vs 5.2%).

## 2. A/B test result (must, 25 min)

**Sheet "Lift with CI"**, data source `ab_test_results.csv`. It is the forest plot of the report (Figure 1).

```
CI width       [lift_ci_high] - [lift_ci_low]
Significance   IIF([significant], "Significant (Holm p < 0.05)", "Not significant")
p (Holm)       IIF([p_holm] < 0.001, "< 0.001", STR(ROUND([p_holm], 3)))
```

1. `family` and `kpi` on *Rows*.
2. `lift_ci_low` on *Columns*, mark type **Gantt Bar**, `CI width` on *Size*: this draws the 95% CI.
3. `lift_pct` also on *Columns*, mark type **Circle**. Right-click the `lift_pct` pill > *Dual Axis*, then right-click its axis > *Synchronize Axis*.
4. `Significance` on *Color* of both marks: blue `#257de0` for significant, grey `#9e9e9e` for not significant.
5. *Analytics* > *Constant Line* at 0.
6. Label the circles with `lift_pct`, number format custom `+0"%";-0"%"`.
7. Tooltip: `value_a`, `value_b`, `p (Holm)`, `effect_measure`, `effect_size`.

**Sheet "Results table"**, same data source: `kpi` on *Rows*, *Measure Names* on *Columns*, *Measure Values* on *Text*, keeping only `value_a`, `value_b`, `lift_pct` and `effect_size`. Add `p (Holm)` as a discrete pill on *Rows*, after `kpi`.

**Sheet "A vs B"** (optional), data source `tableau_groups.csv`. Filter `region` = *All countries* and `period` = *test*, and filter `kpi` (single value, dropdown). `group_label` on *Columns*, `value` on *Rows* as a bar coloured by group, `value_label` as label. For the error bar add a dual axis with `ci_low` as Gantt Bar and size `ci_high - ci_low`.

**Dashboard 2.** Forest plot on the left, results table on the right. Title: *During the test, A pays much more but plays less*.

Check: boost success rate +49.6%, conversion +58.5%, ARPU +146.5%, active days −17.7%, success rate without boost −1.1% (not significant).

## 3. Effect over time (should, 20 min)

**Sheet "Monthly lift"**, data source `time_lift_test.csv`: `month` on *Columns* (discrete), `lift_pct` on *Rows* as line with circles, `kpi` on *Color* and as a filter (show *ARPU*, *Conversion (share of payers)* and *Active days*). Add the CI as before with a Gantt Bar from `lift_ci_low` with size `lift_ci_high - lift_ci_low` on a dual axis, and a constant line at 0. Here the colours are KPIs, not groups, so use the grey palette or three neutral colours, not blue and orange.

Check: ARPU lift +206.5% in June and +99.9% in September; active days 0.0% in June and −33.5% in September.

**Sheet "Before / during / after"**, data source `time_period_means.csv`: `period` and `test_group` on *Columns*, `mean` on *Rows* as bars coloured by group, `kpi` as single-value filter. Error bars from `ci_low` to `ci_high` as before. With *Revenue per active month* and *Conversion (share of payers)*, A comes back to B after the reset; with *Active days per month* it does not.

**Dashboard 3.** Both sheets side by side. Title: *The gain fades and play time does not recover*.

## 4. Who reacts (should, 25 min)

**Sheet "Lift by segment"**, data source `seg_results.csv`: same forest plot as dashboard 2, with `dimension` and `segment` on *Rows* and `kpi` as single-value filter (dropdown). Colour by `significant`. Show it with *Conversion (share of payers)*: all 13 segments are significant.

**Sheet "Interaction tests"**, data source `seg_heterogeneity.csv`: `dimension` on *Rows*, `kpi` on *Columns*, `p_holm` as text (format as number, 3 decimals) and on *Color* with a calculated field `IIF([p_holm] < 0.05, "Effect differs", "Same effect")`. Country differs for boost usage and ARPU, *Joined* for boost success and ARPU; sex and age never differ.

**Sheet "Bulgaria"**, data source `tableau_groups.csv`: filter `region` to *Bulgaria* and *Other countries* and `kpi` as single-value filter. `region` and `period_label` on *Columns* (sort `period_label` by `period_order`), `value` on *Rows* as bars coloured by `group_label`, `value_label` as label, error bars from `ci_low` to `ci_high`. It is Figure 3 of the report.

**Dashboard 4.** Bulgaria sheet on top, lift by segment and interaction tests below. Title: *Bulgaria explains most of the extra boost use; the effect is the same for every sex and age*.

Check: Bulgaria during the test, boost usage rate 11.4% A vs 2.8% B and ARPU 17.67 vs 2.69. Other countries: 18.9% vs 16.2%.

## 5. Game insights (nice, 20 min)

Whole game, not split by group, so use the neutral colour `#4d5b6a`.

- **Difficulty curve** (`level_stats.csv`): filter `used_boost` = 0 and `level_number` ≤ 40. `level_number` on *Columns* as continuous dimension, calculated field `SUM([successes]) / SUM([attempts])` on *Rows* as bars. Highlight the walls with `IIF([level_number] = 3 OR [level_number] = 13, "Wall", "Normal")` on *Color*. Check: level 3 22.2%, level 13 21.1%, levels 2 and 4 44.4% and 32.9%.
- **Revenue by price point** (`transactions.csv`): `price` on *Columns* as discrete dimension, `CNT(transaction_id)` and `SUM(price)` on *Rows*, both with *Quick Table Calculation* > *Percent of Total*. The 0.99 pack is 35.6% of the purchases but 2.5% of the revenue; the 49.99 pack brings 34.9%.
- **Purchases by hour** (`transactions.csv`): calculated field `DATEPART('hour', [transaction_date])` on *Columns*, `CNT(transaction_id)` as *Percent of Total* on *Rows*, constant line at 4.17% (1/24). Every hour is between 3.9% and 4.4%: a real game would have a daily rhythm.
- **Sign-ups by country** (`players.csv`): `date_created` (week) on *Columns*, `CNT(player_id)` with *Running Total* on *Rows*, `country` on *Color* (a palette without blue and orange, for example *Seattle Grays* or *Miller Stone*). Italy only starts on 4 February and Greece on 25 February.

**Dashboard 5.** The four sheets in a 2 x 2 grid. Title: *Difficulty walls, revenue in few hands and signs of simulated data*.

## Story (nice, 15 min)

*Story* > *New Story*, one story point per dashboard, with these captions:

1. *Conversion and ARPU of A jump on 1 June and fall back on 1 October* (dashboard 1)
2. *A pays more: ARPU +147%, conversion +58%, but 18% fewer active days* (dashboard 2)
3. *The gain fades and play time does not recover after the reset* (dashboard 3)
4. *Bulgaria drives the extra boost use; the result holds without it* (dashboard 4)
5. *Difficulty walls at levels 3 and 13 and signs of simulated data* (dashboard 5)
6. *Recommendation: roll out gradually, with a 10% holdout and engagement guardrails* (dashboard 2 again, or a text object)

## Save and upload

- *File* > *Save As* > **Tableau Packaged Workbook (.twbx)**, name `delivery2_dashboards.twbx`. A packaged workbook includes the data, so it opens on any computer.
- Upload it to this folder: on GitHub open `tableau/` > *Add file* > *Upload files* > commit. If GitHub is not available in class, send the file to yourself and add it from home.
- If only **Tableau Public** is installed, it cannot save to disk: use *File* > *Save to Tableau Public* (the workbook becomes public) and paste the link here.
- Optional: *Dashboard* > *Export Image* for each dashboard, saved in this folder.
