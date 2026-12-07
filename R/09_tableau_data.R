# =====================================================================
# 09_tableau_data.R
# Data for the Tableau dashboards (see tableau/README.md) that is not in
# the right shape in output/tables/:
#
#   1. tableau_groups.csv: value of A and B with the 95% CI in long
#      format (one row per group), so Tableau can draw A vs B bars with
#      error bars. All countries before and during the test (from 04)
#      and Bulgaria vs the other countries in every period (from 06)
#   2. Check that data/processed/daily_country.csv (SQL export 6) adds
#      up to daily_kpis.csv, so both daily dashboards agree
#
# Run 04_ab_test.R and 06_segments.R first.
#
# Output: output/tables/tableau_groups.csv
# =====================================================================

source("R/00_setup.R")

read_tab <- function(name) read_csv(file.path(tab_dir, paste0(name, ".csv")), show_col_types = FALSE)


# ---------------------------------------------------------------------
# 1. A and B values with CI, one row per group
# ---------------------------------------------------------------------
ab_test <- read_tab("ab_test_results")
kpi_family <- distinct(ab_test, kpi, family)

results <- bind_rows(
  read_tab("ab_pre_period")   %>% mutate(region = "All countries", period = "pre"),
  ab_test                     %>% mutate(region = "All countries", period = "test"),
  read_tab("seg_bulgaria")    %>% select(-family) %>% left_join(kpi_family, by = "kpi")
)

to_long <- function(df, group) {
  sfx <- tolower(group)
  df %>% transmute(region, period, family, kpi, test,
                   test_group = group,
                   players = .data[[paste0("n_", sfx)]],
                   value   = .data[[paste0("value_", sfx)]],
                   ci_low  = .data[[paste0("value_", sfx, "_low")]],
                   ci_high = .data[[paste0("value_", sfx, "_high")]])
}

tableau_groups <- bind_rows(to_long(results, "A"), to_long(results, "B")) %>%
  mutate(
    # Shares and rates are stored as 0-1; money and counts as they are
    unit         = if_else(grepl("Welch", test), "number", "share"),
    value_label  = if_else(unit == "share", fmt_pct(value), fmt_num(value)),
    group_label  = unname(group_labels[test_group]),
    period_label = c(pre = "Pre-test", test = "Test", post = "Post-test")[period],
    period_order = match(period, period_levels)
  ) %>%
  select(region, period, period_label, period_order, family, kpi, unit,
         test_group, group_label, players, value, ci_low, ci_high, value_label) %>%
  arrange(region, period_order, family, kpi, test_group)

save_table(tableau_groups, "tableau_groups")


# ---------------------------------------------------------------------
# 2. daily_country.csv must add up to daily_kpis.csv
# ---------------------------------------------------------------------
count_cols <- c("new_players", "dau", "sessions", "attempts", "successes",
                "boost_attempts", "boost_successes", "transactions", "payers", "revenue")

daily_kpis    <- read_csv(file.path(data_dir, "daily_kpis.csv"), show_col_types = FALSE)
daily_country <- read_csv(file.path(data_dir, "daily_country.csv"), show_col_types = FALSE)

country_sum <- daily_country %>%
  group_by(day, test_group) %>%
  summarise(across(all_of(count_cols), sum), .groups = "drop")

compared <- full_join(daily_kpis, country_sum, by = c("day", "test_group"), suffix = c("", "_country"))
mismatch <- sapply(count_cols, function(col) {
  sum(abs(compared[[col]] - compared[[paste0(col, "_country")]]) > 0.005, na.rm = TRUE) +
    sum(is.na(compared[[col]]) != is.na(compared[[paste0(col, "_country")]]))
})

if (any(mismatch > 0)) {
  print(mismatch[mismatch > 0])
  stop("daily_country.csv does not add up to daily_kpis.csv")
}

cat("tableau_groups.csv:", nrow(tableau_groups), "rows\n")
cat("daily_country.csv adds up to daily_kpis.csv on", nrow(compared), "day-group rows\n")
