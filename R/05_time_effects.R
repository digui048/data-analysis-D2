# =====================================================================
# 05_time_effects.R
# How the effect of the stronger boost changes over time.
#
#   1. Difference-in-differences (pre / test / post): change of the A-B
#      gap when the boost was changed and when it was reset, controlling
#      for any difference the groups already had before the test
#   2. Monthly and weekly evolution of the A-B gap
#   3. Trend inside the test: does the effect fade (novelty effect)?
#   4. Net revenue: was revenue created or only brought forward?
#   5. Boost stock: do A players keep using boosts after the reset
#      without buying them?
#
# Output: output/tables/time_*.csv, output/figures/time_*.png
# =====================================================================

source("R/00_setup.R")
source("R/01_load_data.R")
source("R/functions_stats.R")

# Periods have different lengths (5, 4 and 3 months), so volume KPIs are
# expressed per active month to make the periods comparable.
panel <- player_period %>%
  mutate(
    group                 = relevel(test_group, ref = "B"),
    revenue_per_month     = revenue / months_active,
    active_days_per_month = active_days / months_active,
    attempts_per_month    = attempts / months_active
  )

did_kpis <- tribble(
  ~var,                     ~kpi,                         ~percent,
  "boost_success_rate",     "Boost success rate",         TRUE,
  "boost_usage",            "Boost usage rate",           TRUE,
  "no_boost_success_rate",  "Success rate without boost", TRUE,
  "payer",                  "Conversion (share of payers)", TRUE,
  "revenue_per_month",      "Revenue per active month",   FALSE,
  "active_days_per_month",  "Active days per month",      FALSE,
  "attempts_per_month",     "Level attempts per month",   FALSE
)


# ---------------------------------------------------------------------
# 1. Difference-in-differences
#    y = b0 + b1*A + b2*test + b3*post + b4*A:test + b5*A:post
#    b1 = gap before the test, b4 = change of the gap during the test,
#    b5 = change of the gap after the reset. Standard errors clustered by
#    player (the same player appears in several periods).
# ---------------------------------------------------------------------
did_terms <- c("groupA"            = "A - B before the test",
               "groupA:periodtest" = "Change of the A - B gap during the test",
               "groupA:periodpost" = "Change of the A - B gap after the reset")

did_model <- function(df, var, kpi, sample_label) {
  d <- df[!is.na(df[[var]]), ]
  d$y <- d[[var]]
  m <- lm(y ~ group * period, data = d)
  vc <- vcovCL(m, cluster = ~ player_id)
  ct <- coeftest(m, vcov. = vc)
  ci <- coefci(m, vcov. = vc)
  tibble(sample = sample_label, kpi = kpi, term = unname(did_terms),
         estimate = ct[names(did_terms), "Estimate"],
         ci_low = ci[names(did_terms), 1], ci_high = ci[names(did_terms), 2],
         p_value = ct[names(did_terms), "Pr(>|t|)"],
         n_players = n_distinct(d$player_id), n_rows = nrow(d))
}

# Robustness: same model only with players active in all three periods
balanced_ids <- panel %>% count(player_id) %>% filter(n == 3) %>% pull(player_id)

time_did <- bind_rows(
  lapply(seq_len(nrow(did_kpis)), function(i)
    did_model(panel, did_kpis$var[i], did_kpis$kpi[i], "All players")),
  lapply(seq_len(nrow(did_kpis)), function(i)
    did_model(filter(panel, player_id %in% balanced_ids), did_kpis$var[i], did_kpis$kpi[i],
              "Players active in the 3 periods"))
) %>%
  group_by(sample) %>%
  mutate(p_holm = p.adjust(p_value, method = "holm")) %>%
  ungroup()

# Means by group and period (for the plot)
time_period_means <- lapply(seq_len(nrow(did_kpis)), function(i) {
  v <- did_kpis$var[i]
  panel %>%
    filter(!is.na(.data[[v]])) %>%
    group_by(period, test_group) %>%
    summarise(n = n(), mean = mean(.data[[v]]), se = sd(.data[[v]]) / sqrt(n())) %>%
    ungroup() %>%
    mutate(kpi = did_kpis$kpi[i], ci_low = mean - 1.96 * se, ci_high = mean + 1.96 * se)
}) %>% bind_rows()


# ---------------------------------------------------------------------
# 2. Monthly evolution: A vs B in every month
# ---------------------------------------------------------------------
pm <- player_month %>% mutate(nb_attempts = attempts - boost_attempts,
                              payer = as.integer(revenue > 0))

time_monthly <- lapply(sort(unique(pm$month)), function(m) {
  d <- filter(pm, month == m)
  bind_rows(
    compare_ratio(d, "boost_successes", "boost_attempts", "Boost success rate"),
    compare_ratio(d, "boost_attempts", "attempts", "Boost usage rate"),
    compare_props(d, "payer", "Conversion (share of payers)"),
    compare_means(d, "revenue", "ARPU"),
    compare_means(d, "active_days", "Active days")
  ) %>% mutate(month = m, .before = 1)
}) %>%
  bind_rows() %>%
  mutate(month_date = as.Date(paste0(month, "-01")),
         period = as_period(case_when(month < "2020-06" ~ "pre",
                                      month < "2020-10" ~ "test",
                                      TRUE ~ "post")))

# Weekly evolution from the daily table (whole population)
time_weekly <- daily %>%
  mutate(week = as.Date(cut(day, "week", start.on.monday = TRUE))) %>%
  group_by(week, test_group) %>%
  summarise(boost_attempts = sum(boost_attempts), boost_successes = sum(boost_successes),
            attempts = sum(attempts), revenue = sum(revenue), player_days = sum(dau)) %>%
  ungroup() %>%
  mutate(boost_success_rate = boost_successes / boost_attempts,
         boost_usage_rate   = boost_attempts / attempts,
         arpdau             = revenue / player_days) %>%
  filter(week >= as.Date("2020-02-03"))   # January has too few players


# ---------------------------------------------------------------------
# 3. Trend inside the test: does the A - B gap shrink month after month?
#    Player-month rates, month index 0-3 (June-September), SE clustered
#    by player. The interaction is the monthly change of the gap.
# ---------------------------------------------------------------------
test_months <- pm %>%
  filter(period == "test") %>%
  mutate(group = relevel(test_group, ref = "B"),
         month_index = as.integer(substr(month, 6, 7)) - 6,
         boost_success_rate = safe_div(boost_successes, boost_attempts))

trend_model <- function(var, kpi) {
  d <- test_months[!is.na(test_months[[var]]), ]
  d$y <- d[[var]]
  m <- lm(y ~ group * month_index, data = d)
  vc <- vcovCL(m, cluster = ~ player_id)
  ct <- coeftest(m, vcov. = vc)
  ci <- coefci(m, vcov. = vc)
  tibble(kpi = kpi,
         gap_june = ct["groupA", "Estimate"],
         gap_change_per_month = ct["groupA:month_index", "Estimate"],
         ci_low = ci["groupA:month_index", 1], ci_high = ci["groupA:month_index", 2],
         p_value = ct["groupA:month_index", "Pr(>|t|)"])
}

time_trend_test <- bind_rows(
  trend_model("boost_success_rate", "Boost success rate"),
  trend_model("revenue", "Revenue per player-month")
)

# Relative lift of A over B per test month (from the monthly table)
time_lift_test <- time_monthly %>%
  filter(period == "test") %>%
  select(month, kpi, value_a, value_b, lift_pct, lift_ci_low, lift_ci_high, p_value)


# ---------------------------------------------------------------------
# 4. Net revenue: players who lived the test, revenue during the test and
#    after the reset. If A only bought earlier (stockpiling), the post
#    period should compensate part of the test gain.
#    Placebo: players who joined after the reset never had the stronger
#    boost, so A and B must spend the same.
# ---------------------------------------------------------------------
post_rev <- player_period %>% filter(period == "post") %>% select(player_id, revenue_post = revenue)

net <- test_players %>%
  select(player_id, test_group, revenue_test = revenue) %>%
  left_join(post_rev, by = "player_id") %>%
  mutate(revenue_post = coalesce(revenue_post, 0),
         revenue_total = revenue_test + revenue_post)

placebo <- player_period %>%
  filter(period == "post", join_period == "post")

time_net_revenue <- bind_rows(
  compare_means(net, "revenue_test", "Revenue during the test", "Players active in the test"),
  compare_means(net, "revenue_post", "Revenue after the reset", "Players active in the test"),
  compare_means(net, "revenue_total", "Revenue test + post", "Players active in the test"),
  compare_means(placebo, "revenue", "Revenue after the reset (placebo)", "Players who joined after the reset")
)


# ---------------------------------------------------------------------
# 5. Boost stock
#    Boosts can only be obtained by buying them: before the test, the
#    players who used a boost are exactly the players who paid (326 = 326).
#    So the number of boosted attempts per purchase tells if players are
#    buying more than they use (stock grows) or using boosts bought before
#    (stock shrinks). CI by bootstrap resampling players.
# ---------------------------------------------------------------------
boosts_per_purchase <- function(d, label) {
  a <- d[d$test_group == "A", ]
  b <- d[d$test_group == "B", ]
  boot_a <- boot_ratio(a$boost_attempts, a$transactions)
  boot_b <- boot_ratio(b$boost_attempts, b$transactions)
  ra <- sum(a$boost_attempts) / sum(a$transactions)
  rb <- sum(b$boost_attempts) / sum(b$transactions)
  q <- function(x, p) quantile(x, p, names = FALSE)
  tibble(population = label, kpi = "Boosted attempts per purchase",
         value_a = ra, value_a_low = q(boot_a, 0.025), value_a_high = q(boot_a, 0.975),
         value_b = rb, value_b_low = q(boot_b, 0.025), value_b_high = q(boot_b, 0.975),
         diff = ra - rb, ci_low = q(boot_a - boot_b, 0.025), ci_high = q(boot_a - boot_b, 0.975),
         p_boot = 2 * min(mean(boot_a - boot_b <= 0), mean(boot_a - boot_b >= 0)))
}

time_stock <- bind_rows(
  boosts_per_purchase(filter(player_period, period == "pre"), "Pre-test (Jan-May)"),
  boosts_per_purchase(filter(test_players), "Test (Jun-Sep)"),
  boosts_per_purchase(filter(player_period, period == "post", player_id %in% test_players$player_id),
                      "Post-test, players who lived the test"),
  boosts_per_purchase(filter(player_period, period == "post", !player_id %in% test_players$player_id),
                      "Post-test, players who joined later")
) %>%
  mutate(period = factor(c("pre", "test", "post", "post"), levels = period_levels))

# Players who used boosts after the reset without buying any (only
# possible with boosts bought before)
post_lived_test <- player_period %>%
  filter(period == "post", player_id %in% test_players$player_id) %>%
  mutate(boost_without_purchase = as.integer(boost_attempts > 0 & payer == 0))

time_stock_users <- compare_props(post_lived_test, "boost_without_purchase",
                                  "Used boosts after the reset without buying any",
                                  "Players who lived the test")


# ---------------------------------------------------------------------
# Figures
# ---------------------------------------------------------------------
# Period means by group (difference-in-differences picture)
period_plot <- function(kpi_name, percent) {
  d <- time_period_means %>% filter(kpi == kpi_name)
  ggplot(d, aes(x = period, y = mean, colour = test_group, group = test_group)) +
    geom_line(linewidth = 0.7) +
    geom_errorbar(aes(ymin = ci_low, ymax = ci_high), width = 0.08, linewidth = 0.5) +
    geom_point(size = 2.2) +
    scale_color_group() +
    scale_x_discrete(labels = c(pre = "Pre", test = "Test", post = "Post")) +
    scale_y_continuous(labels = if (percent) label_percent(accuracy = 1) else label_number()) +
    labs(title = kpi_name, x = NULL, y = NULL) +
    theme(plot.title = element_text(size = 10.5))
}

p_periods <- (period_plot("Boost success rate", TRUE) + period_plot("Boost usage rate", TRUE) +
                period_plot("Revenue per active month", FALSE) + period_plot("Active days per month", FALSE)) +
  plot_layout(ncol = 2, guides = "collect") +
  plot_annotation(title = "The gap opens with the test and does not fully close after the reset",
                  subtitle = "Mean per player and period with 95% CI") &
  theme(legend.position = "bottom")
save_plot(p_periods, "time_period_means", width = 8, height = 6.5)

# Monthly evolution with 95% CI
monthly_long <- groups_long(time_monthly, month_date, kpi)

monthly_plot <- function(kpi_name, percent) {
  # Points in the middle of their month, so the band covers exactly Jun-Sep
  d <- monthly_long %>% filter(kpi == kpi_name) %>% mutate(month_mid = month_date + 14)
  ggplot(d, aes(x = month_mid, y = value, colour = test_group, fill = test_group)) +
    test_period_band(label = FALSE) +
    geom_ribbon(aes(ymin = low, ymax = high), alpha = 0.15, colour = NA) +
    geom_line(linewidth = 0.7) +
    geom_point(size = 1.4) +
    scale_color_group() + scale_fill_group() +
    scale_x_date(breaks = as.Date(sprintf("2020-%02d-15", seq(2, 12, 2))), date_labels = "%b") +
    scale_y_continuous(labels = if (percent) label_percent(accuracy = 1) else label_number()) +
    labs(title = kpi_name, x = NULL, y = NULL) +
    theme(plot.title = element_text(size = 10.5))
}

p_monthly <- (monthly_plot("Boost success rate", TRUE) + monthly_plot("Boost usage rate", TRUE) +
                monthly_plot("ARPU", FALSE) + monthly_plot("Active days", FALSE)) +
  plot_layout(ncol = 2, guides = "collect") +
  plot_annotation(title = "Monthly evolution by group (grey band = test period)",
                  subtitle = "Players active in each month, 95% CI") &
  theme(legend.position = "bottom")
save_plot(p_monthly, "time_monthly", width = 8, height = 6.5)

# Weekly boost success and revenue per daily active player
weekly_plot <- function(var, title, percent) {
  ggplot(time_weekly, aes(x = week, y = .data[[var]], colour = test_group)) +
    test_period_band() +
    geom_line(linewidth = 0.7) +
    scale_color_group() +
    scale_x_date(breaks = seq(as.Date("2020-02-01"), as.Date("2020-12-01"), by = "month"),
                 date_labels = "%b") +
    scale_y_continuous(labels = if (percent) label_percent(accuracy = 1) else label_number(accuracy = 0.01)) +
    labs(title = title, x = NULL, y = NULL) +
    theme(plot.title = element_text(size = 10.5))
}

p_weekly <- (weekly_plot("boost_success_rate", "Boost success rate per week", TRUE) /
               weekly_plot("arpdau", "Revenue per daily active player (ARPDAU) per week", FALSE)) +
  plot_layout(guides = "collect") &
  theme(legend.position = "bottom")
save_plot(p_weekly, "time_weekly", width = 8, height = 6)

# Net revenue of the players who lived the test
net_plot_df <- time_net_revenue %>%
  filter(family == "Players active in the test") %>%
  groups_long(kpi) %>%
  mutate(kpi = factor(kpi, levels = c("Revenue during the test", "Revenue after the reset",
                                      "Revenue test + post")))

p_net <- ggplot(net_plot_df, aes(x = kpi, y = value, fill = test_group)) +
  geom_col(position = position_dodge(width = 0.7), width = 0.6) +
  geom_errorbar(aes(ymin = low, ymax = high), position = position_dodge(width = 0.7),
                width = 0.12, colour = text_dark, linewidth = 0.4) +
  geom_text(aes(y = high, label = fmt_num(value, 1)), position = position_dodge(width = 0.7),
            vjust = -0.6, size = 3, colour = text_dark) +
  scale_fill_group() +
  scale_y_continuous(expand = expansion(mult = c(0, 0.12))) +
  labs(title = "Revenue per player who lived the test",
       subtitle = "A pays much more during the test and slightly less after the reset; the net balance stays positive",
       x = NULL, y = "Mean revenue per player") +
  theme(panel.grid.major.x = element_blank())
save_plot(p_net, "time_net_revenue", width = 8, height = 4.5)

# Boost stock: boosted attempts per purchase
stock_df <- groups_long(time_stock, population) %>%
  mutate(population = factor(population, levels = time_stock$population))

p_stock <- ggplot(stock_df, aes(x = population, y = value, fill = test_group)) +
  geom_col(position = position_dodge(width = 0.7), width = 0.6) +
  geom_errorbar(aes(ymin = low, ymax = high), position = position_dodge(width = 0.7),
                width = 0.12, colour = text_dark, linewidth = 0.4) +
  geom_text(aes(y = high, label = fmt_num(value, 1)), position = position_dodge(width = 0.7),
            vjust = -0.6, size = 3, colour = text_dark) +
  scale_fill_group() +
  scale_x_discrete(labels = label_wrap(18)) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.12))) +
  labs(title = "Group A bought boosts in advance during the test and used them up after the reset",
       subtitle = "Boosted level attempts per purchase, 95% bootstrap CI",
       x = NULL, y = "Boosted attempts per purchase") +
  theme(panel.grid.major.x = element_blank())
save_plot(p_stock, "time_boost_stock", width = 8, height = 4.5)


# ---------------------------------------------------------------------
# Save and print
# ---------------------------------------------------------------------
save_table(mutate(time_did, across(c(estimate, ci_low, ci_high), ~ round(.x, 4)),
                  across(c(p_value, p_holm), ~ signif(.x, 3))), "time_did")
save_table(mutate(time_period_means, across(c(mean, se, ci_low, ci_high), ~ round(.x, 4))),
           "time_period_means")
save_table(readable_results(time_monthly), "time_monthly")
save_table(mutate(time_weekly, across(c(boost_success_rate, boost_usage_rate, arpdau), ~ round(.x, 4))),
           "time_weekly")
save_table(mutate(time_trend_test, across(-kpi, ~ signif(.x, 4))), "time_trend_test")
save_table(readable_results(time_lift_test), "time_lift_test")
save_table(readable_results(time_net_revenue), "time_net_revenue")
save_table(mutate(time_stock, across(where(is.numeric), ~ round(.x, 3))), "time_stock")
save_table(readable_results(time_stock_users), "time_stock_users")

show <- function(df) print(as.data.frame(df), digits = 4)
cat("\n== Difference-in-differences ==\n")
show(time_did %>% transmute(sample, kpi, term, estimate = signif(estimate, 3),
                            ci = sprintf("[%.4g, %.4g]", ci_low, ci_high),
                            p = fmt_p(p_value), p_holm = fmt_p(p_holm)))
cat("\n== Lift of A over B per test month ==\n")
show(time_lift_test %>% transmute(month, kpi, lift = sprintf("%+.1f%% [%+.1f, %+.1f]", lift_pct, lift_ci_low, lift_ci_high), p = fmt_p(p_value)))
cat("\n== Trend inside the test ==\n"); show(time_trend_test)
cat("\n== Net revenue ==\n")
show(time_net_revenue %>% transmute(family, kpi, A = round(value_a, 2), B = round(value_b, 2),
                                    diff = sprintf("%+.2f [%+.2f, %+.2f]", diff, ci_low, ci_high),
                                    p = fmt_p(p_value)))
cat("\n== Boost stock ==\n")
show(time_stock %>% transmute(population, A = round(value_a, 2), B = round(value_b, 2),
                              diff = sprintf("%+.2f [%+.2f, %+.2f]", diff, ci_low, ci_high),
                              p_boot = fmt_p(p_boot)))
show(time_stock_users %>% transmute(kpi, A = fmt_pct(value_a, 2), B = fmt_pct(value_b, 2),
                                    diff = sprintf("%+.4f [%+.4f, %+.4f]", diff, ci_low, ci_high),
                                    p = fmt_p(p_value), n_a, n_b))
