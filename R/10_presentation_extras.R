# =====================================================================
# 10_presentation_extras.R
# Extra tables for the presentation workbook (presentation/presentation_tables.xlsx):
#
#   1. ARPPU (revenue per paying player), A vs B, in each period. The test
#      row and the pre-test row are the ones of 04_ab_test.R, so they match
#      the report; the post-test row is computed here with the same test.
#   2. Boosts used. The levels table only says whether a boost was used in
#      each level attempt (usedBoost True / False, used_boost 0 / 1 after
#      cleaning), so the number of boosts used is the number of level
#      attempts played with a boost.
#      a) per period: total boosts used, boosts per active player (Welch
#         t-test, bootstrap CI, Mann-Whitney) and share of players who used
#         at least one boost (two-proportion z-test)
#      b) per day: boosts used per day and per daily active player, as
#         7-day averages, and the mean daily A - B gap tested with
#         Newey-West SE (7 lags) and Wilcoxon, as in 05_time_effects.R
#
# Output: output/tables/pres_*.csv
# =====================================================================

source("R/00_setup.R")
source("R/01_load_data.R")
source("R/functions_stats.R")


# ---------------------------------------------------------------------
# 1. ARPPU per period
# ---------------------------------------------------------------------
pick_arppu <- function(file, period) {
  read_csv(file.path(tab_dir, paste0(file, ".csv")), show_col_types = FALSE) %>%
    filter(kpi == "ARPPU") %>%
    mutate(period = period)
}

arppu_post <- player_period %>%
  filter(period == "post", payer == 1) %>%
  compare_means("revenue", "ARPPU", "Monetisation") %>%
  mutate(period = "post")

pres_arppu <- bind_rows(pick_arppu("ab_pre_period", "pre"),
                        pick_arppu("ab_test_results", "test"),
                        arppu_post) %>%
  select(period, kpi, n_a, n_b, value_a, value_a_low, value_a_high, value_b, value_b_low,
         value_b_high, diff, ci_low, ci_high, lift_pct, lift_ci_low, lift_ci_high,
         p_value, p_robust, effect_size, any_of("p_holm")) %>%
  mutate(period = as_period(period)) %>%
  arrange(period)

# Revenue of the payers, to show where the ARPPU comes from
pres_arppu <- pres_arppu %>%
  left_join(player_period %>%
              filter(payer == 1) %>%
              group_by(period, test_group) %>%
              summarise(revenue = sum(revenue), .groups = "drop") %>%
              pivot_wider(names_from = test_group, values_from = revenue, names_prefix = "revenue_") %>%
              mutate(period = as_period(period)),
            by = "period")


# ---------------------------------------------------------------------
# 2a. Boosts used per period (unit: player active in the period)
# ---------------------------------------------------------------------
boost_pop <- player_period %>% mutate(used_a_boost = as.integer(boost_attempts > 0))

pres_boosts_period <- lapply(period_levels, function(p) {
  d <- boost_pop %>% filter(period == p)
  totals <- d %>%
    group_by(test_group) %>%
    summarise(boosts = sum(boost_attempts), attempts = sum(attempts), players = n(), .groups = "drop")
  bind_rows(compare_means(d, "boost_attempts", "Boosts used per player", "Boost"),
            compare_props(d, "used_a_boost", "Players who used a boost", "Boost")) %>%
    mutate(period = p, .before = 1,
           boosts_a   = totals$boosts[totals$test_group == "A"],
           boosts_b   = totals$boosts[totals$test_group == "B"],
           attempts_a = totals$attempts[totals$test_group == "A"],
           attempts_b = totals$attempts[totals$test_group == "B"])
}) %>%
  bind_rows() %>%
  mutate(period = as_period(period))

# The totals must add up to the daily export
stopifnot(sum(pres_boosts_period$boosts_a[pres_boosts_period$kpi == "Boosts used per player"]) +
            sum(pres_boosts_period$boosts_b[pres_boosts_period$kpi == "Boosts used per player"]) ==
            sum(daily$boost_attempts))


# ---------------------------------------------------------------------
# 2b. Boosts used per day (same days and 7-day averages as 05)
# ---------------------------------------------------------------------
daily_start <- daily %>%
  filter(dau >= 50) %>%
  count(day) %>%
  filter(n == 2) %>%
  pull(day) %>%
  min()

roll7 <- function(x) as.numeric(stats::filter(x, rep(1, 7), sides = 2))

pres_boosts_daily <- daily %>%
  filter(day >= daily_start, dau > 0) %>%
  arrange(test_group, day) %>%
  group_by(test_group, period) %>%
  mutate(boosts_per_player = boost_attempts / dau,
         boosts_7d            = roll7(boost_attempts) / 7,
         boosts_per_player_7d = roll7(boost_attempts) / roll7(dau)) %>%
  ungroup() %>%
  select(day, period, test_group, dau, boosts = boost_attempts, boosts_per_player,
         boosts_7d, boosts_per_player_7d)

stopifnot(all(table(pres_boosts_daily$test_group) ==
                as.integer(max(pres_boosts_daily$day) - daily_start) + 1))

hac <- function(model) NeweyWest(model, lag = 7, prewhite = FALSE)

daily_vars_boost <- c(boosts = "Boosts used per day", boosts_per_player = "Boosts per daily active player")

pres_boosts_daily_tests <- lapply(names(daily_vars_boost), function(v) {
  pres_boosts_daily %>%
    select(day, period, test_group, value = all_of(v)) %>%
    pivot_wider(names_from = test_group, values_from = value) %>%
    filter(!is.na(A), !is.na(B)) %>%
    group_by(period) %>%
    group_modify(function(d, ...) {
      m <- lm(I(A - B) ~ 1, data = d)
      ct <- coeftest(m, vcov. = hac(m))
      ci <- coefci(m, vcov. = hac(m))
      tibble(days = nrow(d), mean_a = mean(d$A), mean_b = mean(d$B),
             diff = ct[1, "Estimate"], ci_low = ci[1, 1], ci_high = ci[1, 2],
             p_value = ct[1, "Pr(>|t|)"],
             p_wilcoxon = wilcox.test(d$A, d$B, paired = TRUE, exact = FALSE)$p.value,
             days_a_higher_pct = 100 * mean(d$A > d$B))
    }) %>%
    ungroup() %>%
    mutate(kpi = daily_vars_boost[[v]], .before = 1)
}) %>%
  bind_rows() %>%
  mutate(period       = as_period(period),
         lift_pct     = 100 * diff / mean_b,
         lift_ci_low  = 100 * ci_low / mean_b,
         lift_ci_high = 100 * ci_high / mean_b) %>%
  arrange(kpi, period)


# ---------------------------------------------------------------------
# Save
# ---------------------------------------------------------------------
save_table(mutate(pres_arppu, across(where(is.double), ~ signif(.x, 6))), "pres_arppu")
save_table(mutate(pres_boosts_period, across(where(is.double), ~ signif(.x, 6))), "pres_boosts_period")
save_table(mutate(pres_boosts_daily, across(where(is.double), ~ round(.x, 4))), "pres_boosts_daily")
save_table(mutate(pres_boosts_daily_tests, across(where(is.double), ~ signif(.x, 4))), "pres_boosts_daily_tests")

show <- function(df) print(as.data.frame(df), digits = 4)
cat("\n== ARPPU per period ==\n")
show(select(pres_arppu, period, n_a, n_b, value_a, value_b, lift_pct, lift_ci_low, lift_ci_high, p_value, p_robust))
cat("\n== Boosts used per period ==\n")
show(select(pres_boosts_period, period, kpi, boosts_a, boosts_b, n_a, n_b, value_a, value_b,
            lift_pct, lift_ci_low, lift_ci_high, p_value, p_robust))
cat("\n== Boosts used per day ==\n")
show(select(pres_boosts_daily_tests, kpi, period, days, mean_a, mean_b, lift_pct, lift_ci_low,
            lift_ci_high, p_value, p_wilcoxon, days_a_higher_pct))
