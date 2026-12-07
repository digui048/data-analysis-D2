# =====================================================================
# 02_kpi_overview.R
# KPI tables by group (A / B) and period (pre / test / post), computed
# from the exports. They reproduce the queries of sql/02_kpis.sql, so
# the numbers must match what DBeaver returns for those queries (this is
# our check that the SQL and the R side calculate the KPIs the same way).
#
# Output (output/tables/):
#   kpi_group_sizes.csv       query 1
#   kpi_engagement.csv        query 3
#   kpi_gameplay.csv          query 4
#   kpi_monetisation.csv      query 5
#   kpi_monthly.csv           query 7
#   kpi_daily.csv             query 11
#   kpi_period_retention.csv  query 8
#   kpi_cohort_retention.csv  query 9
#   kpi_overview.csv          main KPIs side by side, A vs B, per period
# =====================================================================

source("R/00_setup.R")
source("R/01_load_data.R")

order_rows <- function(df) arrange(df, period, test_group)


# ---------------------------------------------------------------------
# Query 1. Group sizes
# ---------------------------------------------------------------------
kpi_group_sizes <- players %>%
  count(test_group, name = "players") %>%
  mutate(pct_players = round(100 * players / sum(players), 2))


# ---------------------------------------------------------------------
# Query 3. Engagement
# ---------------------------------------------------------------------
kpi_engagement <- player_period %>%
  group_by(period, test_group) %>%
  summarise(
    active_players      = n(),
    sessions            = sum(sessions),
    sessions_per_player = round(sum(sessions) / n(), 2),
    avg_session_min     = round(sum(playtime_min) / sum(sessions), 2),
    active_days_per_player = round(mean(active_days), 2)
  ) %>%
  ungroup() %>%
  order_rows()


# ---------------------------------------------------------------------
# Query 4. Gameplay / difficulty
# ---------------------------------------------------------------------
players_with_attempts <- player_period %>%
  filter(attempts > 0) %>%
  count(period, test_group, name = "players")

kpi_gameplay <- level_stats %>%
  group_by(period, test_group) %>%
  # boost columns first: inside summarise() a new column hides the
  # original one, so attempts / successes must still be the raw values
  summarise(
    boost_attempts  = sum(attempts[used_boost == 1]),
    boost_successes = sum(successes[used_boost == 1]),
    attempts        = sum(attempts),
    successes       = sum(successes),
    fails           = sum(fails),
    abandons        = sum(abandons)
  ) %>%
  ungroup() %>%
  left_join(players_with_attempts, by = c("period", "test_group")) %>%
  transmute(
    period, test_group, attempts,
    attempts_per_player  = round(attempts / players, 2),
    success_pct          = round(100 * successes / attempts, 2),
    boost_usage_pct      = round(100 * boost_attempts / attempts, 2),
    boost_success_pct    = round(100 * boost_successes / boost_attempts, 2),
    no_boost_success_pct = round(100 * (successes - boost_successes) / (attempts - boost_attempts), 2),
    fail_pct             = round(100 * fails / attempts, 2),
    abandon_pct          = round(100 * abandons / attempts, 2)
  ) %>%
  order_rows()


# ---------------------------------------------------------------------
# Query 5. Monetisation
# ---------------------------------------------------------------------
kpi_monetisation <- player_period %>%
  group_by(period, test_group) %>%
  summarise(
    active_players = n(),
    payers         = sum(payer),
    transactions   = sum(transactions),
    revenue        = round(sum(revenue), 2)
  ) %>%
  ungroup() %>%
  mutate(
    conversion_pct = round(100 * payers / active_players, 2),
    arpu           = round(revenue / active_players, 2),
    arppu          = round(revenue / payers, 2),
    avg_ticket     = round(revenue / transactions, 2)
  ) %>%
  order_rows()


# ---------------------------------------------------------------------
# Query 7. Monthly evolution
# ---------------------------------------------------------------------
kpi_monthly <- player_month %>%
  group_by(month, test_group) %>%
  summarise(
    active_players       = n(),
    boost_usage_pct      = round(100 * sum(boost_attempts) / sum(attempts), 2),
    boost_success_pct    = round(100 * sum(boost_successes) / sum(boost_attempts), 2),
    no_boost_success_pct = round(100 * (sum(successes) - sum(boost_successes)) /
                                   (sum(attempts) - sum(boost_attempts)), 2),
    payers               = sum(revenue > 0),
    conversion_pct       = round(100 * sum(revenue > 0) / n(), 2),
    arpu                 = round(sum(revenue) / n(), 2),
    arppu                = round(sum(revenue) / sum(revenue > 0), 2),
    revenue              = round(sum(revenue), 2)
  ) %>%
  ungroup() %>%
  arrange(month, test_group)


# ---------------------------------------------------------------------
# Query 11. Daily monetisation (conversion, ARPU and ARPPU per day)
#   Only days with sessions; ARPPU is NA on days without payers.
# ---------------------------------------------------------------------
kpi_daily <- daily %>%
  filter(dau > 0) %>%
  transmute(
    day, test_group, period, dau, payers,
    revenue        = round_sql(revenue, 2),
    conversion_pct = round_sql(100 * payers / dau, 2),
    arpu           = round_sql(revenue / dau, 3),
    arppu          = if_else(payers > 0, round_sql(revenue / payers, 2), NA_real_)
  ) %>%
  arrange(day, test_group)


# ---------------------------------------------------------------------
# Query 8. Retention between periods
# ---------------------------------------------------------------------
active_in <- function(p) unique(player_period$player_id[player_period$period == p])

period_transition <- function(from, to, label) {
  player_period %>%
    filter(period == from) %>%
    mutate(returned = as.integer(player_id %in% active_in(to))) %>%
    group_by(test_group) %>%
    summarise(players = n(),
              returned_pct = round(100 * mean(returned), 2),
              returned = sum(returned)) %>%
    relocate(returned, .before = returned_pct) %>%
    mutate(transition = label, .before = 1)
}

kpi_period_retention <- bind_rows(
  period_transition("pre", "test", "pre -> test"),
  period_transition("test", "post", "test -> post")
)


# ---------------------------------------------------------------------
# Query 9. D1 / D7 / D30 retention by sign-up period
# ---------------------------------------------------------------------
kpi_cohort_retention <- players %>%
  group_by(join_period, test_group) %>%
  summarise(
    new_players       = n(),
    d1_retention_pct  = round(100 * mean(ret_d1, na.rm = TRUE), 2),
    d7_retention_pct  = round(100 * mean(ret_d7, na.rm = TRUE), 2),
    d30_retention_pct = round(100 * mean(ret_d30, na.rm = TRUE), 2)
  ) %>%
  ungroup() %>%
  arrange(join_period, test_group)


# ---------------------------------------------------------------------
# Overview: main KPIs of A and B side by side, with the relative
# difference of A against B (descriptive only, the tests are in
# 04_ab_test.R).
# ---------------------------------------------------------------------
kpi_overview <- kpi_engagement %>%
  select(period, test_group, active_players, sessions_per_player, avg_session_min,
         active_days_per_player) %>%
  left_join(select(kpi_gameplay, period, test_group, attempts_per_player, success_pct,
                   boost_usage_pct, boost_success_pct, no_boost_success_pct, abandon_pct),
            by = c("period", "test_group")) %>%
  left_join(select(kpi_monetisation, period, test_group, conversion_pct, arpu, arppu, revenue),
            by = c("period", "test_group")) %>%
  pivot_longer(-c(period, test_group), names_to = "kpi") %>%
  pivot_wider(names_from = test_group, values_from = value) %>%
  mutate(diff_a_vs_b_pct = round(100 * (A - B) / B, 1),
         kpi = factor(kpi, levels = unique(kpi))) %>%
  arrange(kpi, period)


# ---------------------------------------------------------------------
# Save and print
# ---------------------------------------------------------------------
save_table(kpi_group_sizes, "kpi_group_sizes")
save_table(kpi_engagement, "kpi_engagement")
save_table(kpi_gameplay, "kpi_gameplay")
save_table(kpi_monetisation, "kpi_monetisation")
save_table(kpi_monthly, "kpi_monthly")
save_table(kpi_daily, "kpi_daily")
save_table(kpi_period_retention, "kpi_period_retention")
save_table(kpi_cohort_retention, "kpi_cohort_retention")
save_table(kpi_overview, "kpi_overview")

print(kpi_group_sizes)
print(kpi_engagement)
print(kpi_gameplay)
print(kpi_monetisation)
print(kpi_period_retention)
print(kpi_cohort_retention)
print(as.data.frame(kpi_overview))
