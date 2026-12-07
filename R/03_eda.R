# =====================================================================
# 03_eda.R
# Exploratory analysis of the whole game (both groups together): who the
# players are, how the game grew, how hard the levels are and where the
# revenue comes from. It gives the context for the A/B test.
#
#   1. Players: country, sex, age and sign-up period
#   2. Growth: sign-ups per day and country, active players per day
#   3. Difficulty curve: success rate per level and how far players get
#   4. Revenue: price points and concentration in the top payers
#
# Output: output/tables/eda_*.csv, output/figures/eda_*.png
# =====================================================================

source("R/00_setup.R")
source("R/01_load_data.R")


# ---------------------------------------------------------------------
# 1. Players
# ---------------------------------------------------------------------
player_dims <- list(
  "Country"        = as.character(players$country),
  "Sex"            = if_else(players$sex == "F", "Female", "Male"),
  "Age group"      = as.character(players$age_group),
  "Sign-up period" = unname(period_labels[as.character(players$join_period)])
)

eda_players <- lapply(names(player_dims), function(d) {
  tibble(dimension = d, value = player_dims[[d]]) %>%
    count(dimension, value, name = "players")
}) %>%
  bind_rows() %>%
  group_by(dimension) %>%
  mutate(pct = round(100 * players / sum(players), 1)) %>%
  ungroup()

# Who actually plays: players with at least one session
eda_activity <- players %>%
  summarise(
    players              = n(),
    never_played         = sum(total_sessions == 0),
    median_active_days   = median(total_active_days[total_sessions > 0]),
    median_sessions      = median(total_sessions[total_sessions > 0]),
    median_max_level     = median(max_level, na.rm = TRUE),
    payers               = sum(payer),
    conversion_pct       = round(100 * mean(payer), 2),
    revenue              = round(sum(total_revenue), 2),
    arppu                = round(sum(total_revenue) / sum(payer), 2)
  )


# ---------------------------------------------------------------------
# 2. Growth
#    Sign-ups per day and country: the game was launched country by
#    country, so the pre-test months do not have the same player mix as
#    the test months. 7-day moving average to read the trend.
# ---------------------------------------------------------------------
all_days <- seq(min(players$date_created), max(players$date_created), by = "day")

signups_daily <- players %>%
  count(country, day = date_created, name = "signups") %>%
  complete(country, day = all_days, fill = list(signups = 0)) %>%
  arrange(country, day) %>%
  group_by(country) %>%
  mutate(signups_7d = as.numeric(stats::filter(signups, rep(1 / 7, 7), sides = 2))) %>%
  ungroup()

eda_launch <- players %>%
  group_by(country) %>%
  summarise(first_signup        = min(date_created),
            players             = n(),
            players_before_test = sum(join_period == "pre"),
            players_during_test = sum(join_period == "test"),
            players_after_test  = sum(join_period == "post")) %>%
  arrange(first_signup)

# Active players per day, both groups together (days with sessions)
dau_total <- daily %>%
  filter(dau > 0) %>%
  group_by(day) %>%
  summarise(dau = sum(dau), signups = sum(new_players)) %>%
  arrange(day) %>%
  mutate(dau_7d = as.numeric(stats::filter(dau, rep(1 / 7, 7), sides = 2)))


# ---------------------------------------------------------------------
# 3. Difficulty curve
#    Success rate per level WITHOUT boost (the boost changes the success
#    rate, attempts without boost show the real difficulty of the level).
#    The no-boost success rate is the same in A and B (see 04_ab_test.R),
#    so both groups and all periods are pooled.
#    Funnel: share of the players who played that reached each level.
# ---------------------------------------------------------------------
played <- players %>% filter(total_sessions > 0, !is.na(max_level))

eda_levels <- level_stats %>%
  group_by(level_number) %>%
  # split by boost first: inside summarise() a new `attempts` column would
  # hide the original one
  summarise(
    boost_attempts    = sum(attempts[used_boost == 1]),
    no_boost_attempts = sum(attempts[used_boost == 0]),
    no_boost_success  = sum(successes[used_boost == 0]),
    abandons          = sum(abandons),
    attempts          = sum(attempts)
  ) %>%
  relocate(attempts, .after = level_number) %>%
  mutate(
    success_rate_no_boost = no_boost_success / no_boost_attempts,
    boost_usage           = boost_attempts / attempts,
    abandon_rate          = abandons / attempts,
    pct_players_reached   = sapply(level_number, function(l) mean(played$max_level >= l))
  )

# Levels with enough attempts to give a stable rate
levels_plot <- eda_levels %>% filter(no_boost_attempts >= 500)


# ---------------------------------------------------------------------
# 4. Revenue
# ---------------------------------------------------------------------
eda_items <- transactions %>%
  group_by(item_id, price) %>%
  summarise(purchases = n(), revenue = sum(price)) %>%
  ungroup() %>%
  mutate(pct_purchases = round(100 * purchases / sum(purchases), 1),
         pct_revenue   = round(100 * revenue / sum(revenue), 1),
         revenue       = round(revenue, 2))

# Cumulative share of revenue, payers sorted from the biggest spender
payer_revenue <- players %>%
  filter(total_revenue > 0) %>%
  arrange(desc(total_revenue)) %>%
  mutate(rank_share    = row_number() / n(),
         revenue_share = cumsum(total_revenue) / sum(total_revenue))

top_share <- function(p) {
  k <- ceiling(p * nrow(payer_revenue))
  sum(payer_revenue$total_revenue[seq_len(k)]) / sum(payer_revenue$total_revenue)
}

eda_revenue_concentration <- tibble(top_payers_pct = c(1, 5, 10, 20, 50)) %>%
  mutate(payers        = ceiling(top_payers_pct / 100 * nrow(payer_revenue)),
         revenue_share = round(100 * sapply(top_payers_pct / 100, top_share), 2))


# ---------------------------------------------------------------------
# Figures
# ---------------------------------------------------------------------
# Players by dimension (order of the bars: countries by size, then the
# natural order of each dimension)
value_order <- unique(c(as.character(eda_launch$country[order(-eda_launch$players)]), "Female", "Male",
                        levels(players$age_group), period_labels))
players_plot_df <- eda_players %>%
  mutate(dimension = factor(dimension, levels = names(player_dims)),
         value = factor(value, levels = rev(value_order)))

p_players <- ggplot(players_plot_df, aes(x = players, y = value)) +
  geom_col(fill = neutral_color, width = 0.65) +
  geom_text(aes(label = paste0(fmt_num(players, 0), " (", pct, "%)")),
            hjust = -0.08, size = 2.9, colour = text_dark) +
  facet_wrap(~ dimension, scales = "free", ncol = 2) +
  scale_x_continuous(expand = expansion(mult = c(0, 0.45)), labels = label_comma()) +
  labs(title = "Who plays: 13,940 players",
       subtitle = "Players by country, sex, age and sign-up period",
       x = NULL, y = NULL) +
  theme(panel.grid.major.y = element_blank(), plot.margin = margin(5.5, 18, 5.5, 5.5))
save_plot(p_players, "eda_players", width = 8, height = 5)

# Growth: active players per day and sign-ups per day by country
p_dau <- ggplot(dau_total, aes(x = day)) +
  test_period_band() +
  geom_line(aes(y = dau), colour = neutral_color, linewidth = 0.25, alpha = 0.5) +
  geom_line(aes(y = dau_7d), colour = neutral_color, linewidth = 0.8, na.rm = TRUE) +
  scale_x_date(date_breaks = "2 months", date_labels = "%b") +
  scale_y_continuous(labels = label_comma()) +
  labs(title = "Daily active players, both groups", x = NULL, y = NULL) +
  theme(plot.title = element_text(size = 10.5))

p_signups <- ggplot(signups_daily, aes(x = day)) +
  test_period_band(label = FALSE) +
  geom_col(aes(y = signups), fill = neutral_color, alpha = 0.3, width = 1) +
  geom_line(aes(y = signups_7d), colour = neutral_color, linewidth = 0.6, na.rm = TRUE) +
  facet_wrap(~ country, nrow = 1) +
  scale_x_date(breaks = as.Date(c("2020-02-01", "2020-06-01", "2020-10-01")), date_labels = "%b") +
  labs(title = "Sign-ups per day by country (launch dates differ)", x = NULL, y = NULL) +
  theme(plot.title = element_text(size = 10.5), strip.text = element_text(size = 9))

p_growth <- (p_dau / p_signups) +
  plot_layout(heights = c(1.1, 1)) +
  plot_annotation(title = "The game grows all year and reached each country at a different time",
                  subtitle = "Thin line or bars: value of each day. Thick line: 7-day moving average")
save_plot(p_growth, "eda_growth", width = 8, height = 6)

# Difficulty curve. The top panel zooms on the first 40 levels, where
# the irregular levels are; label position set by hand for each level.
spike <- levels_plot %>%
  filter(level_number %in% c(1, 2, 3, 13)) %>%
  mutate(label = paste0("Level ", level_number, ": ", fmt_pct(success_rate_no_boost, 0)),
         hjust = c(0.5, -0.15, -0.15, 0.5),
         vjust = c(1.9, -0.6, 1.4, 1.8))

p_success <- ggplot(filter(levels_plot, level_number <= 40),
                    aes(x = level_number, y = success_rate_no_boost)) +
  geom_line(colour = neutral_color, linewidth = 0.6) +
  geom_point(colour = neutral_color, size = 0.9) +
  geom_point(data = spike, colour = neutral_color, size = 2.2) +
  geom_text(data = spike, aes(label = label, hjust = hjust, vjust = vjust),
            size = 3, colour = text_dark) +
  scale_x_continuous(breaks = seq(0, 40, 5)) +
  scale_y_continuous(labels = label_percent(accuracy = 1), limits = c(0, NA)) +
  labs(title = "Success rate per level, attempts without boost (levels 0-40)", x = "Level", y = NULL) +
  theme(plot.title = element_text(size = 10.5))

p_funnel <- ggplot(levels_plot, aes(x = level_number, y = pct_players_reached)) +
  geom_step(colour = neutral_color, linewidth = 0.7) +
  scale_y_continuous(labels = label_percent(accuracy = 1), limits = c(0, 1)) +
  labs(title = "Share of players who reached each level", x = "Level", y = NULL) +
  theme(plot.title = element_text(size = 10.5))

p_difficulty <- (p_success / p_funnel) +
  plot_annotation(title = "Levels 3 and 13 are difficulty spikes, and level 1 is harder than level 2",
                  subtitle = "All players and periods. Levels with at least 500 attempts without boost")
save_plot(p_difficulty, "eda_difficulty", width = 8, height = 6)

# Revenue: price points and concentration
items_plot_df <- eda_items %>%
  mutate(item = factor(sprintf("%.2f", price), levels = sprintf("%.2f", sort(unique(price)))))

p_items <- ggplot(items_plot_df, aes(x = pct_revenue / 100, y = item)) +
  geom_col(fill = neutral_color, width = 0.65) +
  geom_text(aes(label = paste0(pct_revenue, "% (", pct_purchases, "% of purchases)")),
            hjust = -0.05, size = 2.8, colour = text_dark) +
  scale_x_continuous(labels = label_percent(accuracy = 1), expand = expansion(mult = c(0, 0.75))) +
  labs(title = "Share of revenue by price point", x = NULL, y = "Price") +
  theme(plot.title = element_text(size = 10.5), panel.grid.major.y = element_blank())

marks <- eda_revenue_concentration %>% filter(top_payers_pct %in% c(1, 10))

p_lorenz <- ggplot(payer_revenue, aes(x = rank_share, y = revenue_share)) +
  annotate("segment", x = 0, y = 0, xend = 1, yend = 1, colour = grid_color, linewidth = 0.6) +
  annotate("text", x = 0.84, y = 0.77, label = "Equal spending", angle = 30, size = 2.8, colour = text_light) +
  geom_line(colour = neutral_color, linewidth = 0.8) +
  geom_point(data = marks, aes(x = top_payers_pct / 100, y = revenue_share / 100),
             colour = neutral_color, size = 2) +
  geom_text(data = marks, aes(x = top_payers_pct / 100, y = revenue_share / 100,
                              label = paste0("Top ", top_payers_pct, "%: ", revenue_share, "% of revenue")),
            hjust = -0.1, vjust = 1.2, size = 2.9, colour = text_dark) +
  scale_x_continuous(labels = label_percent(accuracy = 1)) +
  scale_y_continuous(labels = label_percent(accuracy = 1)) +
  labs(title = "Cumulative share of revenue", x = "Payers, from the biggest spender", y = NULL) +
  theme(plot.title = element_text(size = 10.5))

p_revenue <- (p_items | p_lorenz) +
  plot_annotation(title = sprintf("%s payers bring %s in revenue, very concentrated in a few players",
                                  fmt_num(nrow(payer_revenue), 0), fmt_num(sum(payer_revenue$total_revenue), 0)),
                  subtitle = "Whole year, both groups")
save_plot(p_revenue, "eda_revenue", width = 9, height = 4.2)


# ---------------------------------------------------------------------
# Save and print
# ---------------------------------------------------------------------
save_table(eda_players, "eda_players")
save_table(eda_activity, "eda_activity")
save_table(eda_launch, "eda_launch")
save_table(eda_levels %>% mutate(across(c(success_rate_no_boost, boost_usage, abandon_rate,
                                          pct_players_reached), ~ round(.x, 4))), "eda_levels")
save_table(eda_items, "eda_items")
save_table(eda_revenue_concentration, "eda_revenue_concentration")

print(as.data.frame(eda_activity))
print(as.data.frame(eda_launch))
print(as.data.frame(eda_levels %>% filter(level_number <= 10) %>%
                      transmute(level_number, attempts, success_no_boost = fmt_pct(success_rate_no_boost),
                                reached = fmt_pct(pct_players_reached))))
print(as.data.frame(eda_items))
print(as.data.frame(eda_revenue_concentration))
