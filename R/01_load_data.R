# =====================================================================
# 01_load_data.R
# Loads the CSV exports of sql/03_exports.sql, checks that they are
# complete and consistent with each other, and builds the tables used in
# the rest of the analysis.
#
# Objects created:
#   players        one row per player (profile, lifetime KPIs, retention)
#   player_month   one row per player and month with activity
#   player_period  one row per player and period with activity (pre/test/post)
#   daily          one row per day and group
#   level_stats    one row per level, group, period and boost use
#   transactions   one row per purchase
#   test_players   players active during the test (the A/B population)
#   data_checks    result of the consistency checks
# =====================================================================

if (!exists("data_dir")) source("R/00_setup.R")


# ---------------------------------------------------------------------
# 1. Read the exports
# Numbers are read as double (MySQL returns SUM() as DECIMAL, so counts
# may come as "12" or "12.0" depending on the export settings).
# ---------------------------------------------------------------------
read_export <- function(file, col_types) {
  path <- file.path(data_dir, file)
  if (!file.exists(path)) {
    stop("Missing ", path, ". Run the matching query of sql/03_exports.sql and export it.")
  }
  read_csv(path, col_types = col_types, na = c("", "NULL", "NA"), progress = FALSE)
}

players <- read_export("players.csv", cols(
  test_group    = col_character(),
  sex           = col_character(),
  age_group     = col_character(),
  country       = col_character(),
  join_period   = col_character(),
  date_created  = col_date(),
  first_session = col_date(),
  last_session  = col_date(),
  .default      = col_double()
))

player_month <- read_export("player_month.csv", cols(
  test_group = col_character(),
  month      = col_character(),
  period     = col_character(),
  .default   = col_double()
))

daily <- read_export("daily_kpis.csv", cols(
  day        = col_date(),
  test_group = col_character(),
  period     = col_character(),
  .default   = col_double()
))

level_stats <- read_export("level_stats.csv", cols(
  test_group = col_character(),
  period     = col_character(),
  .default   = col_double()
))

transactions <- read_export("transactions.csv", cols(
  test_group       = col_character(),
  period           = col_character(),
  session_date     = col_date(),
  transaction_date = col_datetime(),
  .default         = col_double()
))


# ---------------------------------------------------------------------
# 2. Types and factor levels
# ---------------------------------------------------------------------
players <- players %>%
  mutate(
    test_group  = factor(test_group, levels = c("A", "B")),
    join_period = as_period(join_period),
    sex         = factor(sex),
    age_group   = factor(age_group, levels = c("18-24", "25-34", "35-44", "45+")),
    country     = factor(country),
    payer       = as.integer(total_revenue > 0)
  )

player_month <- player_month %>%
  mutate(test_group = factor(test_group, levels = c("A", "B")),
         period     = as_period(period),
         month_date = as.Date(paste0(month, "-01")))

daily <- daily %>%
  mutate(test_group = factor(test_group, levels = c("A", "B")),
         period     = as_period(period))

level_stats <- level_stats %>%
  mutate(test_group = factor(test_group, levels = c("A", "B")),
         period     = as_period(period))

transactions <- transactions %>%
  mutate(test_group = factor(test_group, levels = c("A", "B")),
         period     = as_period(period))


# ---------------------------------------------------------------------
# 3. Consistency checks
# Every total must be the same no matter which export it comes from.
# ---------------------------------------------------------------------
check_rows <- list()
add_check <- function(check, ok, detail = "") {
  check_rows[[length(check_rows) + 1]] <<- tibble(check = check, ok = isTRUE(ok),
                                                  detail = as.character(detail))
}
same_total <- function(...) {
  x <- c(...)
  isTRUE(all(abs(x - x[1]) < 0.01))
}

# 3.1 Row counts (see sql/README.md)
expected_rows <- c(players = 13940, player_month = 47985, daily = 727,
                   level_stats = 2050, transactions = 26029)
actual_rows <- c(players = nrow(players), player_month = nrow(player_month),
                 daily = nrow(daily), level_stats = nrow(level_stats),
                 transactions = nrow(transactions))
for (tbl in names(expected_rows)) {
  add_check(paste("rows", tbl), actual_rows[[tbl]] == expected_rows[[tbl]],
            paste0(actual_rows[[tbl]], " (expected ", expected_rows[[tbl]], ")"))
}

# 3.2 Unique keys
add_check("unique player_id in players", !anyDuplicated(players$player_id))
add_check("unique player + month in player_month",
          !anyDuplicated(player_month[, c("player_id", "month")]))
add_check("unique day + group in daily", !anyDuplicated(daily[, c("day", "test_group")]))
add_check("unique key in level_stats",
          !anyDuplicated(level_stats[, c("level_number", "test_group", "period", "used_boost")]))
add_check("unique transaction_id", !anyDuplicated(transactions$transaction_id))

# 3.3 Valid values (a wrong decimal separator shows up as NA here)
add_check("groups are only A / B",
          !any(is.na(c(players$test_group, player_month$test_group, daily$test_group,
                       level_stats$test_group, transactions$test_group))))
add_check("periods are only pre / test / post",
          !any(is.na(c(player_month$period, daily$period, level_stats$period, transactions$period))))
add_check("no missing numbers in player_month",
          !anyNA(select(player_month, -min_level, -max_level)))
add_check("no missing prices", !anyNA(transactions$price) && all(transactions$price > 0))
add_check("no missing revenue in daily", !anyNA(daily$revenue))

# 3.4 Same totals across exports
add_check("revenue total",
          same_total(sum(transactions$price), sum(player_month$revenue),
                     sum(daily$revenue), sum(players$total_revenue)),
          fmt_num(sum(transactions$price)))
add_check("transactions total",
          same_total(nrow(transactions), sum(player_month$transactions),
                     sum(daily$transactions), sum(players$total_transactions)),
          nrow(transactions))
add_check("level attempts total",
          same_total(sum(level_stats$attempts), sum(player_month$attempts),
                     sum(daily$attempts), sum(players$total_attempts)),
          sum(level_stats$attempts))
add_check("boosted attempts total",
          same_total(sum(level_stats$attempts[level_stats$used_boost == 1]),
                     sum(player_month$boost_attempts), sum(daily$boost_attempts)),
          sum(player_month$boost_attempts))
add_check("sessions total",
          same_total(sum(player_month$sessions), sum(daily$sessions), sum(players$total_sessions)),
          sum(player_month$sessions))

# 3.5 Each player keeps the same group in every table
group_of <- setNames(as.character(players$test_group), players$player_id)
add_check("same group in player_month",
          all(group_of[as.character(player_month$player_id)] == player_month$test_group))
add_check("same group in transactions",
          all(group_of[as.character(transactions$player_id)] == transactions$test_group))

# 3.6 Period matches the month
month_period <- case_when(player_month$month < "2020-06" ~ "pre",
                          player_month$month < "2020-10" ~ "test",
                          TRUE ~ "post")
add_check("period matches month", all(month_period == player_month$period))

data_checks <- bind_rows(check_rows)
save_table(data_checks, "data_checks")

if (!all(data_checks$ok)) {
  print(filter(data_checks, !ok))
  stop("Some data checks failed (see output/tables/data_checks.csv).")
}


# ---------------------------------------------------------------------
# 4. player_period: one row per player and period with activity
# The player is the unit of analysis for the A/B tests: level attempts of
# the same player are not independent, so we compare players, not attempts.
# ---------------------------------------------------------------------
min_or_na <- function(x) if (all(is.na(x))) NA_real_ else min(x, na.rm = TRUE)
max_or_na <- function(x) if (all(is.na(x))) NA_real_ else max(x, na.rm = TRUE)

player_period <- player_month %>%
  group_by(player_id, test_group, period) %>%
  summarise(
    months_active   = n(),
    sessions        = sum(sessions),
    active_days     = sum(active_days),
    playtime_min    = sum(playtime_min),
    attempts        = sum(attempts),
    successes       = sum(successes),
    fails           = sum(fails),
    abandons        = sum(abandons),
    boost_attempts  = sum(boost_attempts),
    boost_successes = sum(boost_successes),
    min_level       = min_or_na(min_level),
    max_level       = max_or_na(max_level),
    levels_cleared  = sum(levels_cleared),
    transactions    = sum(transactions),
    revenue         = sum(revenue)
  ) %>%
  ungroup() %>%
  mutate(
    success_rate          = safe_div(successes, attempts),
    boost_usage           = safe_div(boost_attempts, attempts),
    boost_success_rate    = safe_div(boost_successes, boost_attempts),
    no_boost_success_rate = safe_div(successes - boost_successes, attempts - boost_attempts),
    abandon_rate          = safe_div(abandons, attempts),
    sessions_per_day      = safe_div(sessions, active_days),
    avg_session_min       = safe_div(playtime_min, sessions),
    payer                 = as.integer(revenue > 0)
  ) %>%
  left_join(players %>% select(player_id, sex, age, age_group, country, date_created, join_period),
            by = "player_id")

# Players exposed to the test: at least one session between 2020-06-01 and
# 2020-09-30. Players who joined after the reset never saw the stronger
# boost and are not part of the A/B comparison.
test_players <- player_period %>% filter(period == "test")


# ---------------------------------------------------------------------
# 5. Summary
# ---------------------------------------------------------------------
message(sprintf(
  "Data loaded: %s players | %s player-months | %s purchases | %s attempts | %d/%d checks OK | %s players in the test",
  fmt_num(nrow(players), 0), fmt_num(nrow(player_month), 0), fmt_num(nrow(transactions), 0),
  fmt_num(sum(level_stats$attempts), 0), sum(data_checks$ok), nrow(data_checks),
  fmt_num(nrow(test_players), 0)
))
