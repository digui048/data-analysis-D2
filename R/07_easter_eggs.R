# =====================================================================
# 07_easter_eggs.R
# Data anomalies and unexpected findings ("easter eggs").
#
# The ones that can be checked with the exports are computed here; the
# ones that need the raw tables (session times, single attempts, user
# names) come from sql/04_easter_eggs.sql. Everything ends in one table
# with how each finding affects the analysis.
#
#   1. Players that never played
#   2. Players still split into A / B after the test ended
#   3. Purchases recorded after the session had ended
#   4. No daily or weekly rhythm
#   5. Retention that does not decay (D1 = D7 = D30)
#   6. Staggered launch by country
#   7. Irregular difficulty curve
#   8. Revenue concentration
#   9. Bulgaria: group B almost does not use boosts during the test
#  10. Summary table
#
# Output: output/tables/egg_*.csv, output/figures/egg_*.png
# =====================================================================

source("R/00_setup.R")
source("R/01_load_data.R")


# ---------------------------------------------------------------------
# 1. Players that signed up but never played
# ---------------------------------------------------------------------
egg_no_sessions <- players %>%
  group_by(test_group) %>%
  summarise(players = n(), never_played = sum(total_sessions == 0)) %>%
  mutate(pct = round(100 * never_played / players, 2))

p_no_sessions <- prop.test(egg_no_sessions$never_played, egg_no_sessions$players)$p.value


# ---------------------------------------------------------------------
# 2. Group assignment continues after the reset: players who joined in
#    October-December still get A or B, although both groups have the
#    same boost by then
# ---------------------------------------------------------------------
egg_groups_after_test <- players %>%
  count(join_period, test_group, name = "players") %>%
  pivot_wider(names_from = test_group, values_from = players, names_prefix = "group_") %>%
  mutate(pct_a = round(100 * group_A / (group_A + group_B), 1))


# ---------------------------------------------------------------------
# 3. Purchases with a date later than the end of their session
# ---------------------------------------------------------------------
egg_after_session <- transactions %>%
  group_by(test_group) %>%
  summarise(purchases = n(), after_session_end = sum(after_session_end)) %>%
  bind_rows(transactions %>%
              summarise(purchases = n(), after_session_end = sum(after_session_end)) %>%
              mutate(test_group = "All")) %>%
  mutate(test_group = as.character(test_group),
         pct = round(100 * after_session_end / purchases, 2))


# ---------------------------------------------------------------------
# 4. No daily or weekly rhythm
#    Real players play and pay more in the evening and at weekends. Here
#    purchases are spread evenly over the 24 hours (chi-square test
#    against a uniform distribution) and active players are the same
#    every day of the week. The weekday index compares each day with
#    the 7-day average around it, so the growth of the game does not
#    count.
# ---------------------------------------------------------------------
egg_hours <- transactions %>%
  mutate(hour = as.integer(format(transaction_date, "%H"))) %>%
  count(hour, name = "purchases") %>%
  mutate(pct = 100 * purchases / sum(purchases))

hours_test <- chisq.test(egg_hours$purchases)

weekday_levels <- c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")

egg_weekday <- daily %>%
  filter(dau > 0) %>%
  group_by(day) %>%
  summarise(dau = sum(dau), signups = sum(new_players)) %>%
  arrange(day) %>%
  mutate(dau_7d     = as.numeric(stats::filter(dau, rep(1 / 7, 7), sides = 2)),
         signups_7d = as.numeric(stats::filter(signups, rep(1 / 7, 7), sides = 2)),
         weekday    = factor(format(day, "%a"), levels = weekday_levels)) %>%
  filter(day >= as.Date("2020-03-01"), !is.na(dau_7d)) %>%
  group_by(weekday) %>%
  summarise(days = n(),
            dau_index     = mean(dau / dau_7d),
            signups_index = mean(signups / signups_7d))

weekday_test <- kruskal.test(dau / dau_7d ~ weekday, data = daily %>%
  filter(dau > 0) %>% group_by(day) %>% summarise(dau = sum(dau)) %>% arrange(day) %>%
  mutate(dau_7d = as.numeric(stats::filter(dau, rep(1 / 7, 7), sides = 2)),
         weekday = factor(format(day, "%a"), levels = weekday_levels)) %>%
  filter(day >= as.Date("2020-03-01"), !is.na(dau_7d)))


# ---------------------------------------------------------------------
# 5. Retention does not decay: the share of players active 1, 7 and 30
#    days after sign-up is the same (~25%). In a real game it falls
#    sharply from day 1 to day 30. Players who joined after the reset
#    have no retention flags in the export.
# ---------------------------------------------------------------------
ret_players <- players %>% filter(!is.na(ret_d1), !is.na(ret_d7), !is.na(ret_d30))

egg_retention <- lapply(c(D1 = "ret_d1", D7 = "ret_d7", D30 = "ret_d30"), function(v) {
  x <- ret_players[[v]]
  ci <- prop.test(sum(x), length(x), correct = FALSE)$conf.int
  tibble(players = length(x), retained = sum(x), rate = mean(x), ci_low = ci[1], ci_high = ci[2])
}) %>%
  bind_rows(.id = "day") %>%
  mutate(day = factor(day, levels = c("D1", "D7", "D30")))

# D1 vs D30 for the same players (paired): McNemar test
retention_test <- mcnemar.test(table(ret_players$ret_d1, ret_players$ret_d30))


# ---------------------------------------------------------------------
# 6. Staggered launch: some countries have no players in January
# ---------------------------------------------------------------------
egg_launch <- players %>%
  group_by(country) %>%
  summarise(first_signup = min(date_created), players = n(),
            players_january = sum(date_created < as.Date("2020-02-01"))) %>%
  arrange(first_signup)


# ---------------------------------------------------------------------
# 7. Difficulty curve (attempts without boost, all players)
# ---------------------------------------------------------------------
egg_difficulty <- level_stats %>%
  filter(used_boost == 0, level_number <= 15) %>%
  group_by(level_number) %>%
  summarise(attempts = sum(attempts), success_rate = sum(successes) / sum(attempts)) %>%
  mutate(success_rate = round(success_rate, 4))


# ---------------------------------------------------------------------
# 8. Revenue concentration
# ---------------------------------------------------------------------
payer_rev <- sort(players$total_revenue[players$total_revenue > 0], decreasing = TRUE)
top_pct_share <- function(p) sum(payer_rev[seq_len(ceiling(p * length(payer_rev)))]) / sum(payer_rev)

egg_revenue <- tibble(
  payers          = length(payer_rev),
  top1_pct_share  = round(100 * top_pct_share(0.01), 2),
  top10_pct_share = round(100 * top_pct_share(0.10), 2),
  max_one_player  = max(payer_rev),
  median_payer    = median(payer_rev)
)


# ---------------------------------------------------------------------
# 9. Bulgaria: boost usage during the test (see 06_segments.R)
# ---------------------------------------------------------------------
egg_bulgaria <- player_period %>%
  filter(country == "Bulgaria") %>%
  group_by(period, test_group) %>%
  summarise(players = n(), boost_usage = sum(boost_attempts) / sum(attempts),
            conversion = mean(payer)) %>%
  ungroup() %>%
  mutate(across(c(boost_usage, conversion), ~ round(.x, 4)))

bg <- function(p, g, v) egg_bulgaria[[v]][egg_bulgaria$period == p & egg_bulgaria$test_group == g]


# ---------------------------------------------------------------------
# 10. Summary: every finding, the evidence and what we did about it.
#     Numbers of the SQL-only rows: output of sql/04_easter_eggs.sql.
# ---------------------------------------------------------------------
pct_txt <- function(x, d = 1) paste0(formatC(x, format = "f", digits = d), "%")
nb <- egg_no_sessions
ret <- egg_retention

egg_summary <- tribble(
  ~finding, ~evidence, ~impact, ~source,
  "Column names stored as a data row",
  "The first row of users, sessions and transactions repeats the header (dates 0000-00-00, ids 0)",
  "Removed in the cleaning step",
  "sql/04_easter_eggs.sql (1)",

  "The same person registered twice",
  "Users 340 and 4240 share name and e-mail but have different age and country (both group B)",
  "Kept: two rows do not change any result; shows there is no unique-user check",
  "sql/04_easter_eggs.sql (2)",

  "Referral system never used",
  "Invided_By_ID (misspelled) is -1 for all 13,940 players",
  "Column ignored",
  "sql/04_easter_eggs.sql (3)",

  "Players who signed up but never played",
  sprintf("%d players without sessions (A %d, B %d; difference p = %.2f)",
          sum(nb$never_played), nb$never_played[nb$test_group == "A"],
          nb$never_played[nb$test_group == "B"], p_no_sessions),
  "Outside the A/B comparison, which only uses players active in the test; balanced between groups",
  "R 07 (1), sql (4)",

  "Players still split into A / B after the test",
  sprintf("%s players who joined after the reset still got group A or B",
          fmt_num(sum(egg_groups_after_test$group_A[egg_groups_after_test$join_period == "post"],
                      egg_groups_after_test$group_B[egg_groups_after_test$join_period == "post"]), 0)),
  "Not part of the test; used as a placebo group (A = B as expected, 05_time_effects.R)",
  "R 07 (2), sql (5)",

  "Level attempts of 0 seconds",
  "7,545 attempts last 0 s and 1,621 of them are a Success",
  "Kept (0.5% of attempts); logging problem, it does not depend on the group",
  "sql/04_easter_eggs.sql (6)",

  "Sessions of 0 seconds and overlapping sessions",
  "596 sessions of 0 s; 100 sessions start before the previous session of the same player ended",
  "Kept; too few to change the KPIs",
  "sql/04_easter_eggs.sql (7)",

  "Players skipping levels or going back",
  "11,303 attempts jump over levels and 6,943 go back to a lower level",
  "Progression measured with levels cleared and the highest level, not with consecutive levels",
  "sql/04_easter_eggs.sql (8)",

  "Purchases after the session ended",
  sprintf("%s of purchases (%s) have a time after the end of their session, up to 18 min later",
          pct_txt(egg_after_session$pct[egg_after_session$test_group == "All"], 2),
          fmt_num(egg_after_session$after_session_end[egg_after_session$test_group == "All"], 0)),
  "Every purchase is dated by its session, so periods and days are consistent",
  "R 07 (3), sql (9)",

  "Boosts used much more than bought",
  "69,182 sessions use a boost but only 26,029 have a purchase; every session with a purchase uses a boost",
  "Players keep boosts between sessions: basis of the stockpiling analysis in 05_time_effects.R",
  "sql/04_easter_eggs.sql (10)",

  "No daily or weekly rhythm",
  sprintf("Purchases per hour between %s and %s of the total (uniform = 4.2%%, chi-square p = %.2f); active players per weekday within %s of the weekly average",
          pct_txt(min(egg_hours$pct)), pct_txt(max(egg_hours$pct)), hours_test$p.value,
          pct_txt(100 * max(abs(egg_weekday$dau_index - 1)))),
  "Data are very likely simulated; no conclusions about time of day or weekends",
  "R 07 (4), sql (11)",

  "Retention does not decay",
  sprintf("Active 1, 7 and 30 days after sign-up: %s, %s and %s",
          pct_txt(100 * ret$rate[ret$day == "D1"]), pct_txt(100 * ret$rate[ret$day == "D7"]),
          pct_txt(100 * ret$rate[ret$day == "D30"])),
  "D1 / D7 / D30 are not informative; retention measured as activity in the next period",
  "R 07 (5)",

  "Irregular difficulty curve",
  sprintf("Success without boost: level 1 %s, level 2 %s, level 3 %s, level 13 %s",
          pct_txt(100 * egg_difficulty$success_rate[egg_difficulty$level_number == 1], 0),
          pct_txt(100 * egg_difficulty$success_rate[egg_difficulty$level_number == 2], 0),
          pct_txt(100 * egg_difficulty$success_rate[egg_difficulty$level_number == 3], 0),
          pct_txt(100 * egg_difficulty$success_rate[egg_difficulty$level_number == 13], 0)),
  "Design insight: levels 3 and 13 are walls where the boost matters most",
  "R 03 / 07 (7), sql (12)",

  "Staggered launch",
  sprintf("Italy starts on %s and Greece on %s; no players there in January",
          format(egg_launch$first_signup[egg_launch$country == "Italy"]),
          format(egg_launch$first_signup[egg_launch$country == "Greece"])),
  "Player mix changes over time; effect also checked by country (06_segments.R)",
  "R 07 (6), sql (13)",

  "Revenue concentrated in few players",
  sprintf("Top 1%% of payers = %s of revenue, top 10%% = %s; one player spent %s",
          pct_txt(egg_revenue$top1_pct_share, 1), pct_txt(egg_revenue$top10_pct_share, 1),
          fmt_num(egg_revenue$max_one_player, 2)),
  "Revenue tests use bootstrap CIs and Mann-Whitney as robust check",
  "R 03 / 07 (8), sql (14)",

  "Bulgaria: group B almost does not use boosts in the test",
  sprintf("Boost usage in Bulgaria during the test: A %s vs B %s (before the test %s vs %s)",
          pct_txt(100 * bg("test", "A", "boost_usage")), pct_txt(100 * bg("test", "B", "boost_usage")),
          pct_txt(100 * bg("pre", "A", "boost_usage")), pct_txt(100 * bg("pre", "B", "boost_usage"))),
  "Most of the increase in boost usage comes from Bulgaria; other results hold without it (06_segments.R)",
  "R 06 / 07 (9)"
) %>%
  mutate(id = row_number(), .before = 1)


# ---------------------------------------------------------------------
# Figure: signs of simulated data
# ---------------------------------------------------------------------
p_hours <- ggplot(egg_hours, aes(x = hour, y = pct / 100)) +
  geom_col(fill = neutral_color, width = 0.75) +
  geom_hline(yintercept = 1 / 24, linetype = "dashed", colour = text_light, linewidth = 0.4) +
  scale_x_continuous(breaks = seq(0, 23, 6)) +
  scale_y_continuous(labels = label_percent(accuracy = 1), expand = expansion(mult = c(0, 0.1))) +
  labs(title = "Purchases by hour of the day", subtitle = "Dashed line: same share every hour",
       x = "Hour", y = NULL) +
  theme(plot.title = element_text(size = 10.5), plot.subtitle = element_text(size = 8.5))

p_weekday <- ggplot(egg_weekday, aes(x = weekday, y = dau_index - 1)) +
  geom_hline(yintercept = 0, colour = text_light, linewidth = 0.4) +
  geom_col(fill = neutral_color, width = 0.65) +
  scale_y_continuous(labels = label_percent(accuracy = 1), limits = c(-0.05, 0.05)) +
  labs(title = "Active players by weekday", subtitle = "Difference from the 7-day average",
       x = NULL, y = NULL) +
  theme(plot.title = element_text(size = 10.5), plot.subtitle = element_text(size = 8.5))

p_retention <- ggplot(egg_retention, aes(x = day, y = rate)) +
  geom_col(fill = neutral_color, width = 0.6) +
  geom_errorbar(aes(ymin = ci_low, ymax = ci_high), width = 0.12, colour = text_dark, linewidth = 0.4) +
  geom_text(aes(y = ci_high, label = fmt_pct(rate)), vjust = -0.6, size = 3, colour = text_dark) +
  scale_y_continuous(labels = label_percent(accuracy = 1), limits = c(0, 0.5)) +
  labs(title = "Retention after sign-up", subtitle = "Share of players active that day, 95% CI",
       x = NULL, y = NULL) +
  theme(plot.title = element_text(size = 10.5), plot.subtitle = element_text(size = 8.5))

p_patterns <- (p_hours | p_weekday | p_retention) +
  plot_annotation(title = "Signs of simulated data: no daily or weekly rhythm, and retention that does not decay",
                  subtitle = "Whole year, both groups")
save_plot(p_patterns, "egg_simulated_patterns", width = 9, height = 3.8)


# ---------------------------------------------------------------------
# Save and print
# ---------------------------------------------------------------------
save_table(egg_summary, "egg_summary")
save_table(egg_no_sessions, "egg_no_sessions")
save_table(egg_groups_after_test, "egg_groups_after_test")
save_table(egg_after_session, "egg_after_session")
save_table(mutate(egg_hours, pct = round(pct, 2)), "egg_hours")
save_table(mutate(egg_weekday, across(c(dau_index, signups_index), ~ round(.x, 4))), "egg_weekday")
save_table(mutate(egg_retention, across(c(rate, ci_low, ci_high), ~ round(.x, 4))), "egg_retention")
save_table(egg_launch, "egg_launch")
save_table(egg_difficulty, "egg_difficulty")
save_table(egg_revenue, "egg_revenue")
save_table(egg_bulgaria, "egg_bulgaria")

cat(sprintf("\nPurchases per hour vs uniform: chi-square = %.1f, p = %s\n", hours_test$statistic, fmt_p(hours_test$p.value)))
cat(sprintf("Active players by weekday (Kruskal-Wallis): p = %s\n", fmt_p(weekday_test$p.value)))
cat(sprintf("Retention D1 vs D30 (McNemar): p = %s\n\n", fmt_p(retention_test$p.value)))
print(as.data.frame(egg_weekday), digits = 3)
print(as.data.frame(egg_retention), digits = 3)
cat("\n")
for (i in seq_len(nrow(egg_summary))) {
  cat(sprintf("%2d. %s\n    %s\n    -> %s\n", egg_summary$id[i], egg_summary$finding[i],
              egg_summary$evidence[i], egg_summary$impact[i]))
}
