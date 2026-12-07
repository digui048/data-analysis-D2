# =====================================================================
# 04_ab_test.R
# A/B test of the stronger boost during the test period (Jun-Sep 2020).
#
#   1. Randomisation checks: sample ratio and balance of the groups
#   2. A/A check: the groups should not differ BEFORE the test (Jan-May)
#   3. Main tests: every KPI of A vs B during the test, with p-values,
#      95% confidence intervals, effect sizes and Holm correction
#   4. Robustness: boost success adjusted by level (Mantel-Haenszel)
#   5. Power: smallest effect the test was able to detect
#
# Population: players with at least one session during the test (6,036).
# Players who joined after the reset (October) never had the stronger
# boost, so they are not part of the comparison.
#
# Output: output/tables/ab_*.csv, output/figures/ab_*.png
# =====================================================================

source("R/00_setup.R")
source("R/01_load_data.R")
source("R/functions_stats.R")

# Extra per-player columns used by the tests
add_test_columns <- function(df) {
  df %>% mutate(
    nb_attempts     = attempts - boost_attempts,
    nb_successes    = successes - boost_successes,
    used_boost_once = as.integer(boost_attempts > 0)
  )
}

post_ids <- player_period$player_id[player_period$period == "post"]

test_pop <- test_players %>%
  add_test_columns() %>%
  mutate(returned_post = as.integer(player_id %in% post_ids)) %>%
  left_join(select(players, player_id, ret_d7), by = "player_id")

pre_pop <- player_period %>%
  filter(period == "pre") %>%
  add_test_columns()


# ---------------------------------------------------------------------
# 1. Randomisation checks
# If the split was random, group sizes should be ~50/50 (sample ratio
# mismatch test) and both groups should have the same kind of players.
# ---------------------------------------------------------------------
chi_check <- function(check, tab) {
  t <- suppressWarnings(chisq.test(tab))
  tibble(check = check, test = "Chi-squared",
         statistic = unname(t$statistic), df = unname(t$parameter), p_value = t$p.value)
}

age_test <- t.test(age ~ test_group, data = test_pop)

ab_balance <- bind_rows(
  chi_check("Group sizes, all players (expected 50/50)", table(players$test_group)),
  chi_check("Group sizes, players active in the test", table(test_pop$test_group)),
  tibble(check = "Age", test = "Welch t-test", statistic = unname(age_test$statistic),
         df = unname(age_test$parameter), p_value = age_test$p.value),
  chi_check("Sex", table(test_pop$test_group, test_pop$sex)),
  chi_check("Country", table(test_pop$test_group, test_pop$country)),
  chi_check("Sign-up before / during the test", table(test_pop$test_group, droplevels(test_pop$join_period)))
) %>%
  mutate(balanced = p_value > 0.05,
         across(c(statistic, df), ~ round(.x, 2)),
         p_value = signif(p_value, 3))


# ---------------------------------------------------------------------
# 2 + 3. KPI tests
# ---------------------------------------------------------------------
kpi_tests <- function(pop) {
  bind_rows(
    compare_ratio(pop, "boost_successes", "boost_attempts", "Boost success rate", "Boost"),
    compare_ratio(pop, "boost_attempts", "attempts", "Boost usage rate", "Boost"),
    compare_props(pop, "used_boost_once", "Players using a boost", "Boost"),
    compare_ratio(pop, "nb_successes", "nb_attempts", "Success rate without boost", "Difficulty"),
    compare_ratio(pop, "successes", "attempts", "Overall success rate", "Difficulty"),
    compare_ratio(pop, "abandons", "attempts", "Abandon rate", "Difficulty"),
    compare_props(pop, "payer", "Conversion (share of payers)", "Monetisation"),
    compare_means(pop, "revenue", "ARPU", "Monetisation"),
    compare_means(filter(pop, payer == 1), "revenue", "ARPPU", "Monetisation"),
    compare_means(pop, "transactions", "Purchases per player", "Monetisation"),
    compare_means(pop, "active_days", "Active days", "Engagement"),
    compare_means(pop, "sessions", "Sessions", "Engagement"),
    compare_means(pop, "playtime_min", "Playtime (min)", "Engagement"),
    compare_means(pop, "attempts", "Level attempts", "Engagement"),
    compare_means(pop, "levels_cleared", "Levels cleared", "Progression")
  )
}

# A/A check on the pre-test period (same boost for everyone)
ab_pre <- add_holm(kpi_tests(pre_pop))

# Main results on the test period
ab_results <- bind_rows(
  kpi_tests(test_pop),
  compare_props(test_pop, "returned_post", "Active again after the test", "Retention"),
  compare_props(filter(test_pop, join_period == "test"), "ret_d7",
                "D7 retention (joined during the test)", "Retention")
) %>%
  add_holm()


# ---------------------------------------------------------------------
# 4. Boost success adjusted by level
# Group A advanced faster, so its players were on harder levels. The
# Mantel-Haenszel test compares A and B within each level and pools the
# result (note: it treats attempts as independent, so it is only a
# robustness check of the player-level GLM above).
# ---------------------------------------------------------------------
boosted_test <- level_stats %>% filter(period == "test", used_boost == 1)
levels_both <- boosted_test %>% count(level_number) %>% filter(n == 2) %>% pull(level_number)

mh_table <- array(0, dim = c(2, 2, length(levels_both)),
                  dimnames = list(group = c("A", "B"), result = c("success", "no_success"),
                                  level = levels_both))
for (i in seq_along(levels_both)) {
  s <- boosted_test %>% filter(level_number == levels_both[i])
  for (g in c("A", "B")) {
    mh_table[g, "success", i]    <- s$successes[s$test_group == g]
    mh_table[g, "no_success", i] <- s$attempts[s$test_group == g] - s$successes[s$test_group == g]
  }
}
mh <- mantelhaen.test(mh_table)

crude <- apply(mh_table, c(1, 2), sum)
crude_or <- (crude["A", "success"] * crude["B", "no_success"]) /
  (crude["A", "no_success"] * crude["B", "success"])
crude_se <- sqrt(sum(1 / crude))
crude_p <- chisq.test(crude, correct = FALSE)$p.value

ab_level_adjusted <- tibble(
  analysis   = c("Crude (all boosted attempts)", "Adjusted by level (Mantel-Haenszel)"),
  levels     = c(NA, length(levels_both)),
  odds_ratio = c(crude_or, unname(mh$estimate)),
  ci_low     = c(exp(log(crude_or) - 1.96 * crude_se), mh$conf.int[1]),
  ci_high    = c(exp(log(crude_or) + 1.96 * crude_se), mh$conf.int[2]),
  p_value    = c(crude_p, mh$p.value)
) %>%
  mutate(across(c(odds_ratio, ci_low, ci_high), ~ round(.x, 3)), p_value = signif(p_value, 3))


# ---------------------------------------------------------------------
# 5. Power: minimum detectable effect (alpha 0.05, power 0.80)
# ---------------------------------------------------------------------
mde_row <- function(pop, label) {
  n <- min(table(pop$test_group))
  b <- pop %>% filter(test_group == "B")
  conv_b <- mean(b$payer)
  mde_conv <- power.prop.test(n = n, p1 = conv_b, power = 0.8)$p2 - conv_b
  mde_arpu <- power.t.test(n = n, sd = sd(b$revenue), power = 0.8)$delta
  mde_days <- power.t.test(n = n, sd = sd(b$active_days), power = 0.8)$delta
  tibble(
    population = label, n_per_group = n,
    kpi = c("Conversion", "ARPU", "Active days"),
    baseline_b = c(conv_b, mean(b$revenue), mean(b$active_days)),
    mde_abs = c(mde_conv, mde_arpu, mde_days)
  ) %>%
    mutate(mde_rel_pct = round(100 * mde_abs / baseline_b, 1),
           across(c(baseline_b, mde_abs), ~ round(.x, 4)))
}

ab_power <- bind_rows(mde_row(test_pop, "Test period (Jun-Sep)"),
                      mde_row(pre_pop, "Pre-test (Jan-May)"))


# ---------------------------------------------------------------------
# Figures
# ---------------------------------------------------------------------
# Forest plot: relative difference of A vs B for every KPI
forest_df <- ab_results %>%
  mutate(kpi    = factor(kpi, levels = rev(unique(kpi))),
         family = factor(family, levels = unique(family)),
         status = ifelse(significant, "Significant (Holm p < 0.05)", "Not significant"),
         label  = ifelse(abs(lift_pct) < 0.5, "0%", sprintf("%+.0f%%", lift_pct)),
         # labels outside the CI, on the side away from the zero line
         label_x    = ifelse(lift_pct < 0, lift_ci_low, lift_ci_high),
         label_just = ifelse(lift_pct < 0, 1.25, -0.25))

p_forest <- ggplot(forest_df, aes(x = lift_pct, y = kpi, colour = status)) +
  geom_vline(xintercept = 0, colour = text_light, linewidth = 0.4) +
  geom_linerange(aes(xmin = lift_ci_low, xmax = lift_ci_high), linewidth = 0.9) +
  geom_point(size = 2.4) +
  geom_text(aes(x = label_x, label = label, hjust = label_just), size = 2.8,
            colour = text_dark, show.legend = FALSE) +
  facet_grid(family ~ ., scales = "free_y", space = "free_y") +
  scale_colour_manual(values = c("Significant (Holm p < 0.05)" = group_colors[["A"]],
                                 "Not significant" = "#9c9c9c")) +
  scale_x_continuous(labels = function(x) paste0(x, "%"),
                     expand = expansion(mult = c(0.12, 0.15))) +
  labs(title = "Group A vs group B during the test (Jun-Sep 2020)",
       subtitle = "Relative difference of A against B with 95% confidence interval",
       x = NULL, y = NULL,
       caption = "Unit of analysis: player (n = 2,982 A / 3,054 B). Holm correction over the 17 KPIs.") +
  theme(strip.text.y = element_text(angle = 0, hjust = 0),
        panel.grid.major.y = element_blank())

save_plot(p_forest, "ab_forest", width = 8, height = 6.5)

# Bar chart of one KPI per group with its 95% CI
bar_kpi <- function(res, kpi_name, percent = TRUE, digits = 2) {
  r <- res %>% filter(kpi == kpi_name)
  d <- tibble(test_group = factor(c("A", "B"), levels = c("A", "B")),
              value = c(r$value_a, r$value_b),
              low   = c(r$value_a_low, r$value_b_low),
              high  = c(r$value_a_high, r$value_b_high))
  fmt <- if (percent) function(x) fmt_pct(x, 1) else function(x) fmt_num(x, digits)
  ggplot(d, aes(x = test_group, y = value, fill = test_group)) +
    geom_col(width = 0.55) +
    geom_errorbar(aes(ymin = low, ymax = high), width = 0.12, colour = text_dark, linewidth = 0.4) +
    geom_text(aes(y = high, label = fmt(value)), vjust = -0.7, size = 3.2, colour = text_dark) +
    scale_fill_group() +
    scale_y_continuous(labels = if (percent) label_percent(accuracy = 1) else label_number(),
                       expand = expansion(mult = c(0, 0.15))) +
    labs(title = kpi_name,
         subtitle = sprintf("A vs B: %+.1f%%, p %s", r$lift_pct,
                            ifelse(r$p_value < 0.001, "< 0.001", paste("=", signif(r$p_value, 2)))),
         x = NULL, y = NULL) +
    theme(plot.title = element_text(size = 10.5), plot.subtitle = element_text(size = 9),
          panel.grid.major.x = element_blank())
}

p_boost <- (bar_kpi(ab_results, "Boost usage rate") +
              bar_kpi(ab_results, "Boost success rate") +
              bar_kpi(ab_results, "Success rate without boost")) +
  plot_layout(guides = "collect") +
  plot_annotation(title = "The stronger boost wins more levels and is used more",
                  subtitle = "Test period (Jun-Sep 2020), level attempts of players active in the test, 95% CI") &
  theme(legend.position = "bottom")
save_plot(p_boost, "ab_boost", width = 9, height = 4.2)

p_money <- (bar_kpi(ab_results, "Conversion (share of payers)") +
              bar_kpi(ab_results, "ARPU", percent = FALSE) +
              bar_kpi(ab_results, "ARPPU", percent = FALSE)) +
  plot_layout(guides = "collect") +
  plot_annotation(title = "More players pay, and payers spend more, with the stronger boost",
                  subtitle = "Test period (Jun-Sep 2020), revenue per player, 95% CI") &
  theme(legend.position = "bottom")
save_plot(p_money, "ab_monetisation", width = 9, height = 4.2)

p_engagement <- (bar_kpi(ab_results, "Active days", percent = FALSE, digits = 1) +
                   bar_kpi(ab_results, "Sessions", percent = FALSE, digits = 1) +
                   bar_kpi(ab_results, "Level attempts", percent = FALSE, digits = 1)) +
  plot_layout(guides = "collect") +
  plot_annotation(title = "But players with the stronger boost play less",
                  subtitle = "Test period (Jun-Sep 2020), mean per player, 95% CI") &
  theme(legend.position = "bottom")
save_plot(p_engagement, "ab_engagement", width = 9, height = 4.2)


# ---------------------------------------------------------------------
# Save and print
# ---------------------------------------------------------------------
save_table(ab_balance, "ab_balance")
save_table(readable_results(ab_pre), "ab_pre_period")
save_table(readable_results(ab_results), "ab_test_results")
save_table(ab_level_adjusted, "ab_level_adjusted")
save_table(ab_power, "ab_power")

summary_cols <- function(df) {
  df %>% transmute(kpi, A = signif(value_a, 4), B = signif(value_b, 4),
                   lift = sprintf("%+.1f%% [%+.1f, %+.1f]", lift_pct, lift_ci_low, lift_ci_high),
                   p = fmt_p(p_value), p_holm = fmt_p(p_holm),
                   effect = sprintf("%s %.2f (%s)", effect_measure, effect_size, magnitude))
}

cat("\n== Randomisation checks ==\n"); print(as.data.frame(ab_balance))
cat("\n== A/A check, pre-test period ==\n"); print(as.data.frame(summary_cols(ab_pre)))
cat("\n== Test period ==\n"); print(as.data.frame(summary_cols(ab_results)))
cat("\n== Boost success adjusted by level ==\n")
print(as.data.frame(mutate(ab_level_adjusted, p_value = fmt_p(p_value))))
cat("\n== Minimum detectable effects ==\n"); print(as.data.frame(ab_power))
