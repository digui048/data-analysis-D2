# =====================================================================
# 11_payers.R
# Who plays less in group A: the payers or the non-payers?
#
# Group A played on 18% fewer days during the test. Two explanations:
#   a) Boredom: the stronger boost makes the game too easy for the players
#      who use it. Boosts are bought (players who used a boost and payers
#      are almost the same people), so these are the payers. Then A's
#      payers win more and play less than B's payers.
#   b) Pay to win: players who do not pay see a game where paying wins and
#      lose interest. Then A's non-payers play less than B's non-payers
#      while their success rate does not change.
#
# Payer = at least one purchase during the test (same definition as the
# conversion KPI of 04). Population = players active in the test.
# Paying is decided during the test, so the payers of A and B are not
# randomised groups (A has 55% more payers). Three checks:
#   1. Daily series: active players per 100 players of the group who had
#      already joined (DAU rate) and level success rate, A vs B inside
#      each type, and the change of the daily A - B gap compared with the
#      gap before the test (Newey-West SE, 7 lags)
#   2. Per player: A vs B inside each type during and after the test, and
#      the group x payer interaction: is the loss bigger in one type?
#   3. Robustness with a label fixed before the test: players who joined
#      before June, split by whether they paid before June. This label
#      cannot be changed by the boost, so A and B stay comparable inside
#      each type.
#
# Input: data/processed/daily_payer.csv (SQL export 7)
# Output: output/tables/payer_*.csv, output/figures/payer_daily.png
# =====================================================================

source("R/00_setup.R")
source("R/01_load_data.R")
source("R/functions_stats.R")

type_levels <- c("Payer", "Non-payer")


# ---------------------------------------------------------------------
# 0. Payer label and checks of the export
# ---------------------------------------------------------------------
pay_label <- test_players %>%
  transmute(player_id, test_group = as.character(test_group),
            payer_type = factor(if_else(payer == 1, "Payer", "Non-payer"), levels = type_levels))

daily_payer <- read_csv(file.path(data_dir, "daily_payer.csv"), show_col_types = FALSE) %>%
  mutate(payer_type = factor(payer_type, levels = type_levels))

# The export must hold exactly the activity of these players in every period
check_export <- player_period %>%
  inner_join(select(pay_label, player_id, payer_type), by = "player_id") %>%
  group_by(test_group = as.character(test_group), payer_type) %>%
  summarise(players = n_distinct(player_id), player_days = sum(active_days),
            attempts = sum(attempts), revenue = sum(revenue), .groups = "drop") %>%
  left_join(daily_payer %>%
              group_by(test_group, payer_type) %>%
              summarise(player_days_sql = sum(dau), attempts_sql = sum(attempts),
                        revenue_sql = sum(revenue), .groups = "drop"),
            by = c("test_group", "payer_type"))
stopifnot(all(check_export$player_days == check_export$player_days_sql),
          all(check_export$attempts == check_export$attempts_sql),
          all(abs(check_export$revenue - check_export$revenue_sql) < 0.01))


# ---------------------------------------------------------------------
# 1. Daily series (same days and 7-day averages as 05_time_effects.R)
# ---------------------------------------------------------------------
daily_start <- daily %>%
  filter(dau >= 50) %>%
  count(day) %>%
  filter(n == 2) %>%
  pull(day) %>%
  min()
# Last day with sessions (31 December only has sign-ups, as in 05)
days <- seq(daily_start, max(daily$day[daily$dau > 0]), by = "day")

# Players of each group and type who had already joined on each day
join_dates <- pay_label %>% left_join(select(players, player_id, date_created), by = "player_id")
stopifnot(!anyNA(join_dates$date_created))
joined <- join_dates %>%
  group_by(test_group, payer_type) %>%
  group_modify(function(d, ...) {
    tibble(day = days, players = findInterval(as.numeric(days), sort(as.numeric(d$date_created))))
  }) %>%
  ungroup()

roll7 <- function(x) as.numeric(stats::filter(x, rep(1, 7), sides = 2))
count_cols <- c("dau", "sessions", "playtime_min", "attempts", "successes", "boost_attempts",
                "boost_successes", "transactions", "revenue")

payer_daily <- joined %>%
  left_join(select(daily_payer, -period), by = c("day", "test_group", "payer_type")) %>%
  mutate(across(all_of(count_cols), ~ coalesce(.x, 0)),
         period = as_period(case_when(day < test_start ~ "pre", day <= test_end ~ "test", TRUE ~ "post"))) %>%
  arrange(test_group, payer_type, day) %>%
  group_by(test_group, payer_type, period) %>%
  mutate(
    active_rate              = 100 * safe_div(dau, players),
    success_rate             = safe_div(successes, attempts),
    success_rate_no_boost    = safe_div(successes - boost_successes, attempts - boost_attempts),
    boost_usage_rate         = safe_div(boost_attempts, attempts),
    dau_7d                   = roll7(dau) / 7,
    active_rate_7d           = 100 * roll7(dau) / roll7(players),
    success_rate_7d          = roll7(successes) / roll7(attempts),
    success_rate_no_boost_7d = roll7(successes - boost_successes) / roll7(attempts - boost_attempts),
    boost_usage_rate_7d      = roll7(boost_attempts) / roll7(attempts)
  ) %>%
  ungroup()
stopifnot(all(payer_daily$dau <= payer_daily$players))

payer_vars <- c(active_rate           = "Active players per 100 players (DAU rate)",
                success_rate          = "Level success rate",
                success_rate_no_boost = "Success rate without boost",
                boost_usage_rate      = "Boost usage rate")

hac <- function(model) NeweyWest(model, lag = 7, prewhite = FALSE)

payer_gap <- function(v, type) {
  payer_daily %>%
    filter(payer_type == type) %>%
    select(day, period, test_group, value = all_of(v)) %>%
    pivot_wider(names_from = test_group, values_from = value) %>%
    filter(!is.na(A), !is.na(B)) %>%
    mutate(gap = A - B)
}

combos <- expand_grid(v = names(payer_vars), type = type_levels)

# Mean daily A - B gap in each period
payer_daily_tests <- lapply(seq_len(nrow(combos)), function(i) {
  v <- combos$v[i]; type <- combos$type[i]
  payer_gap(v, type) %>%
    group_by(period) %>%
    group_modify(function(d, ...) {
      m <- lm(gap ~ 1, data = d)
      ct <- coeftest(m, vcov. = hac(m))
      ci <- coefci(m, vcov. = hac(m))
      tibble(days = nrow(d), mean_a = mean(d$A), mean_b = mean(d$B),
             diff = ct[1, "Estimate"], ci_low = ci[1, 1], ci_high = ci[1, 2],
             p_value = ct[1, "Pr(>|t|)"],
             p_wilcoxon = wilcox.test(d$A, d$B, paired = TRUE, exact = FALSE)$p.value,
             days_a_higher_pct = 100 * mean(d$A > d$B))
    }) %>%
    ungroup() %>%
    mutate(kpi = payer_vars[[v]], payer_type = type, .before = 1)
}) %>%
  bind_rows() %>%
  mutate(lift_pct     = 100 * diff / mean_b,
         lift_ci_low  = 100 * ci_low / mean_b,
         lift_ci_high = 100 * ci_high / mean_b)

# Change of the daily gap compared with the gap before the test. The payer
# groups are not randomised, so the gap before the test is the baseline.
did_terms <- c(periodtest = "Change of the daily A - B gap during the test",
               periodpost = "Change of the daily A - B gap after the reset")
payer_daily_did <- lapply(seq_len(nrow(combos)), function(i) {
  v <- combos$v[i]; type <- combos$type[i]
  d <- payer_gap(v, type)
  m <- lm(gap ~ period, data = d)
  ct <- coeftest(m, vcov. = hac(m))
  ci <- coefci(m, vcov. = hac(m))
  base_b <- mean(d$B[d$period == "pre"])
  tibble(kpi = payer_vars[[v]], payer_type = type, term = unname(did_terms),
         gap_before = coef(m)[["(Intercept)"]], b_before = base_b,
         estimate = ct[names(did_terms), "Estimate"],
         ci_low = ci[names(did_terms), 1], ci_high = ci[names(did_terms), 2],
         p_value = ct[names(did_terms), "Pr(>|t|)"])
}) %>%
  bind_rows() %>%
  mutate(p_holm = p.adjust(p_value, "holm"))


# ---------------------------------------------------------------------
# 2. Per player: A vs B inside each type, during and after the test
# ---------------------------------------------------------------------
post_activity <- player_period %>%
  filter(period == "post") %>%
  select(player_id, active_days_post = active_days)

pp <- test_players %>%
  mutate(test_group         = as.character(test_group),
         payer_type         = factor(if_else(payer == 1, "Payer", "Non-payer"), levels = type_levels),
         exposure_days      = as.integer(test_end - pmax(date_created, test_start)) + 1,
         active_share       = active_days / exposure_days,
         no_boost_successes = successes - boost_successes,
         no_boost_attempts  = attempts - boost_attempts,
         levels_per_day     = levels_cleared / active_days) %>%
  left_join(post_activity, by = "player_id") %>%
  mutate(active_days_post = coalesce(active_days_post, 0),
         played_after     = as.integer(active_days_post > 0))
stopifnot(all(pp$exposure_days >= pp$active_days))

player_kpis <- function(df) {
  bind_rows(
    compare_means(df, "active_days", "Active days in the test"),
    compare_means(df, "active_share", "Share of days active since joining"),
    compare_means(df, "attempts", "Level attempts"),
    compare_ratio(df, "successes", "attempts", "Level success rate"),
    compare_ratio(df, "no_boost_successes", "no_boost_attempts", "Success rate without boost"),
    compare_means(df, "levels_per_day", "Levels cleared per active day"),
    compare_props(df, "played_after", "Played again after the test"),
    compare_means(df, "active_days_post", "Active days after the test")
  )
}

payer_player_tests <- lapply(type_levels, function(type) {
  player_kpis(filter(pp, payer_type == type)) %>% mutate(payer_type = type, .before = 1)
}) %>%
  bind_rows() %>%
  mutate(p_holm = p.adjust(p_value, "holm"))

# Interaction: is the A vs B effect different for payers and non-payers?
# Ratios A / B inside each type from one model with robust (HC0) SE:
#   counts  -> quasi-Poisson, rate ratio (offset = days since joining)
#   0/1 and success counts -> binomial, odds ratio
lincomb <- function(model, vc, w) {
  est <- sum(w * coef(model)[names(w)])
  se <- sqrt(as.numeric(t(w) %*% vc[names(w), names(w)] %*% w))
  z <- est / se
  c(ratio = exp(est), low = exp(est - 1.96 * se), high = exp(est + 1.96 * se), p = 2 * pnorm(-abs(z)))
}

interaction_row <- function(kpi, model, measure) {
  vc <- vcovHC(model, type = "HC0")
  inter <- "groupA:payer_typeNon-payer"
  pay <- lincomb(model, vc, c(groupA = 1))
  non <- lincomb(model, vc, setNames(c(1, 1), c("groupA", inter)))
  int <- lincomb(model, vc, setNames(1, inter))
  tibble(kpi = kpi, measure = measure,
         payers = pay[["ratio"]], payers_low = pay[["low"]], payers_high = pay[["high"]], payers_p = pay[["p"]],
         non_payers = non[["ratio"]], non_payers_low = non[["low"]], non_payers_high = non[["high"]], non_payers_p = non[["p"]],
         ratio_of_ratios = int[["ratio"]], ror_low = int[["low"]], ror_high = int[["high"]], p_interaction = int[["p"]])
}

md <- pp %>% mutate(group = relevel(factor(test_group), ref = "B"))
payer_interactions <- bind_rows(
  interaction_row("Active days in the test (per day since joining)",
                  glm(active_days ~ group * payer_type + offset(log(exposure_days)), family = quasipoisson, data = md),
                  "Rate ratio A / B"),
  interaction_row("Level attempts in the test (per day since joining)",
                  glm(attempts ~ group * payer_type + offset(log(exposure_days)), family = quasipoisson,
                      data = filter(md, attempts > 0)),
                  "Rate ratio A / B"),
  interaction_row("Level success rate",
                  glm(cbind(successes, attempts - successes) ~ group * payer_type, family = binomial,
                      data = filter(md, attempts > 0)),
                  "Odds ratio A / B"),
  interaction_row("Played again after the test",
                  glm(played_after ~ group * payer_type, family = binomial, data = md),
                  "Odds ratio A / B"),
  interaction_row("Active days after the test",
                  glm(active_days_post ~ group * payer_type, family = quasipoisson, data = md),
                  "Rate ratio A / B")
) %>%
  mutate(p_interaction_holm = p.adjust(p_interaction, "holm"))


# Can selection alone explain the gap of the non-payers? The boost turned
# some players into payers who would not have paid in B (compliers). If the
# boost had no effect on players who never pay, A's non-payers would equal
# the never-payers of B, and B's non-payers would be never-payers plus the
# compliers. Then the compliers would need the activity below to produce
# the gap we see. Assumes that no player pays in B but not in A.
conv <- pp %>% group_by(test_group) %>% summarise(conv = mean(payer))
complier_share <- (conv$conv[conv$test_group == "A"] - conv$conv[conv$test_group == "B"]) /
  (1 - conv$conv[conv$test_group == "B"])
payer_selection_bound <- lapply(c("active_days", "active_share", "active_days_post"), function(v) {
  m <- pp %>% group_by(test_group, payer_type) %>% summarise(value = mean(.data[[v]]), .groups = "drop")
  get <- function(g, t) m$value[m$test_group == g & m$payer_type == t]
  tibble(kpi = v, a_non_payers = get("A", "Non-payer"), b_non_payers = get("B", "Non-payer"),
         b_payers = get("B", "Payer"), complier_share_of_b_non_payers = complier_share,
         complier_value_needed = (get("B", "Non-payer") - (1 - complier_share) * get("A", "Non-payer")) / complier_share)
}) %>% bind_rows()


# ---------------------------------------------------------------------
# 3. Robustness: label fixed before the test (players who joined before
#    June, payer = paid at least once before June)
# ---------------------------------------------------------------------
pre_revenue <- player_period %>%
  filter(period == "pre") %>%
  select(player_id, revenue_pre = revenue)

pre_levels <- c("Paid before the test", "Did not pay before the test")
pp_pre <- pp %>%
  filter(join_period == "pre") %>%
  left_join(pre_revenue, by = "player_id") %>%
  mutate(revenue_pre = coalesce(revenue_pre, 0),
         pre_type    = factor(if_else(revenue_pre > 0, pre_levels[1], pre_levels[2]), levels = pre_levels))

payer_pre_tests <- lapply(pre_levels, function(type) {
  d <- filter(pp_pre, pre_type == type)
  bind_rows(
    compare_means(d, "active_days", "Active days in the test"),
    compare_means(d, "attempts", "Level attempts"),
    compare_ratio(d, "successes", "attempts", "Level success rate"),
    compare_props(d, "payer", "Paid during the test"),
    compare_props(d, "played_after", "Played again after the test")
  ) %>% mutate(pre_type = type, .before = 1)
}) %>%
  bind_rows() %>%
  mutate(p_holm = p.adjust(p_value, "holm"))

md_pre <- pp_pre %>%
  mutate(group = relevel(factor(test_group), ref = "B"),
         payer_type = factor(if_else(pre_type == pre_levels[1], "Payer", "Non-payer"), levels = type_levels))
payer_pre_interactions <- bind_rows(
  interaction_row("Active days in the test",
                  glm(active_days ~ group * payer_type, family = quasipoisson, data = md_pre),
                  "Rate ratio A / B")
)
# (No model for "played again after the test": all 149 A players who paid
#  before the test came back, so the odds ratio cannot be estimated.)


# ---------------------------------------------------------------------
# 4. Figure for the report: DAU rate and success rate, payers and
#    non-payers (7-day averages)
# ---------------------------------------------------------------------
payer_panel <- function(var, type, title, labels, show_x) {
  d <- filter(payer_daily, payer_type == type)
  p <- ggplot(d, aes(x = day, y = .data[[var]], colour = test_group)) +
    test_period_band(label = var == "active_rate_7d") +
    geom_line(linewidth = 0.6, na.rm = TRUE) +
    scale_color_group() +
    scale_x_date(breaks = seq(as.Date("2020-03-01"), as.Date("2020-12-01"), by = "month"), date_labels = "%b") +
    scale_y_continuous(labels = labels) +
    labs(title = title, x = NULL, y = NULL) +
    theme(plot.title = element_text(size = 9.5, face = "bold"))
  if (!show_x) p <- p + theme(axis.text.x = element_blank())
  p
}
num1 <- label_number(accuracy = 1)
pct1 <- label_percent(accuracy = 1)
p_payer <- (
  (payer_panel("active_rate_7d", "Payer", "Payers: active per 100 players", num1, FALSE) |
     payer_panel("active_rate_7d", "Non-payer", "Non-payers: active per 100 players", num1, FALSE)) /
    (payer_panel("success_rate_7d", "Payer", "Payers: level success rate", pct1, TRUE) |
       payer_panel("success_rate_7d", "Non-payer", "Non-payers: level success rate", pct1, TRUE))
) +
  plot_layout(guides = "collect") +
  plot_annotation(
    title = "In A both payers and non-payers play less, but only the payers win more",
    subtitle = "Players active in the test. Payer = bought during the test. 7-day average within each period"
  ) &
  theme(legend.position = "bottom")
save_plot(p_payer, "payer_daily", width = 7.5, height = 5.2)


# ---------------------------------------------------------------------
# Save and print
# ---------------------------------------------------------------------
save_table(check_export, "payer_export_check")
save_table(payer_daily %>%
             select(day, period, test_group, payer_type, players, dau, attempts, successes, boost_attempts,
                    boost_successes, revenue, active_rate, success_rate, dau_7d, active_rate_7d,
                    success_rate_7d, success_rate_no_boost_7d, boost_usage_rate_7d) %>%
             mutate(across(where(is.double), ~ round(.x, 5))),
           "payer_daily")
save_table(mutate(payer_daily_tests, across(where(is.double), ~ signif(.x, 4))), "payer_daily_tests")
save_table(mutate(payer_daily_did, across(where(is.double), ~ signif(.x, 4))), "payer_daily_did")
save_table(readable_results(payer_player_tests), "payer_player_tests")
save_table(mutate(payer_interactions, across(where(is.double), ~ signif(.x, 4))), "payer_interactions")
save_table(readable_results(payer_pre_tests), "payer_pre_tests")
save_table(mutate(payer_pre_interactions, across(where(is.double), ~ signif(.x, 4))), "payer_pre_interactions")
save_table(mutate(payer_selection_bound, across(where(is.double), ~ signif(.x, 4))), "payer_selection_bound")

show <- function(df) print(as.data.frame(df), digits = 4)
cat("\n== Players per group and type ==\n")
show(check_export %>% select(test_group, payer_type, players))
cat("\n== Daily A - B gap per period ==\n")
show(payer_daily_tests %>% transmute(payer_type, kpi, period, days, A = signif(mean_a, 4), B = signif(mean_b, 4),
                                     lift = sprintf("%+.1f%% [%+.1f, %+.1f]", lift_pct, lift_ci_low, lift_ci_high),
                                     p = fmt_p(p_value), above = days_a_higher_pct))
cat("\n== Change of the daily gap vs before the test ==\n")
show(payer_daily_did %>% transmute(payer_type, kpi, term, gap_before = signif(gap_before, 3), b_before = signif(b_before, 3),
                                   est = signif(estimate, 3), ci = sprintf("[%.3g, %.3g]", ci_low, ci_high),
                                   p = fmt_p(p_value), p_holm = fmt_p(p_holm)))
cat("\n== Per player, A vs B inside each type ==\n")
show(payer_player_tests %>% transmute(payer_type, kpi, n_a, n_b, A = signif(value_a, 4), B = signif(value_b, 4),
                                      lift = sprintf("%+.1f%% [%+.1f, %+.1f]", lift_pct, lift_ci_low, lift_ci_high),
                                      p = fmt_p(p_value), p_robust = fmt_p(p_robust), p_holm = fmt_p(p_holm)))
cat("\n== Interaction group x payer ==\n")
show(payer_interactions %>% transmute(kpi, measure,
                                      payers = sprintf("%.3f [%.3f, %.3f] p=%s", payers, payers_low, payers_high, fmt_p(payers_p)),
                                      non_payers = sprintf("%.3f [%.3f, %.3f] p=%s", non_payers, non_payers_low, non_payers_high, fmt_p(non_payers_p)),
                                      ror = sprintf("%.3f [%.3f, %.3f]", ratio_of_ratios, ror_low, ror_high),
                                      p_int = fmt_p(p_interaction), p_int_holm = fmt_p(p_interaction_holm)))
cat("\n== Selection bound for the non-payers ==\n")
show(payer_selection_bound)
cat("\n== Robustness: label fixed before the test ==\n")
show(payer_pre_tests %>% transmute(pre_type, kpi, n_a, n_b, A = signif(value_a, 4), B = signif(value_b, 4),
                                   lift = sprintf("%+.1f%% [%+.1f, %+.1f]", lift_pct, lift_ci_low, lift_ci_high),
                                   p = fmt_p(p_value), p_holm = fmt_p(p_holm)))
show(payer_pre_interactions %>% transmute(kpi,
                                          paid_before = sprintf("%.3f [%.3f, %.3f] p=%s", payers, payers_low, payers_high, fmt_p(payers_p)),
                                          did_not_pay = sprintf("%.3f [%.3f, %.3f] p=%s", non_payers, non_payers_low, non_payers_high, fmt_p(non_payers_p)),
                                          p_int = fmt_p(p_interaction)))
