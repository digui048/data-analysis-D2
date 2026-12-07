# =====================================================================
# 06_segments.R
# Is the effect of the stronger boost the same for every type of player?
#
#   1. A vs B during the test inside each segment: country, sex, age
#      group and when the player joined (before or during the test)
#   2. Heterogeneity test: does the effect really differ between the
#      segments of a dimension? (interaction group x segment)
#   3. Bulgaria: the boost effect is much bigger there. Pre / test / post
#      comparison and the main results without Bulgaria
#   4. Effect by level difficulty (level bands)
#
# Unit of analysis: player active during the test (test_players), as in
# 04_ab_test.R, except section 4 (level_stats only has attempts).
#
# Output: output/tables/seg_*.csv, output/figures/seg_*.png
# =====================================================================

source("R/00_setup.R")
source("R/01_load_data.R")
source("R/functions_stats.R")

seg_pop <- test_players %>%
  mutate(sex       = factor(if_else(sex == "F", "Female", "Male")),
         country   = droplevels(country),
         age_group = droplevels(age_group),
         joined    = factor(if_else(join_period == "pre", "Before the test", "During the test"),
                            levels = c("Before the test", "During the test")))

seg_dims <- c(country = "Country", sex = "Sex", age_group = "Age group", joined = "Joined")

# KPIs compared in every segment (same tests as 04_ab_test.R)
seg_kpis <- list(
  list(kpi = "Boost usage rate",             type = "ratio", num = "boost_attempts",  den = "attempts"),
  list(kpi = "Boost success rate",           type = "ratio", num = "boost_successes", den = "boost_attempts"),
  list(kpi = "Conversion (share of payers)", type = "prop",  var = "payer"),
  list(kpi = "ARPU",                         type = "mean",  var = "revenue"),
  list(kpi = "Active days",                  type = "mean",  var = "active_days")
)
kpi_names <- sapply(seg_kpis, `[[`, "kpi")

run_kpi <- function(df, s) {
  switch(s$type,
         ratio = compare_ratio(df, s$num, s$den, s$kpi),
         prop  = compare_props(df, s$var, s$kpi),
         mean  = compare_means(df, s$var, s$kpi))
}

run_all_kpis <- function(df) bind_rows(lapply(seg_kpis, function(s) run_kpi(df, s)))


# ---------------------------------------------------------------------
# 1. A vs B inside each segment
#    Holm correction within each KPI over the 13 segments.
# ---------------------------------------------------------------------
seg_overall <- run_all_kpis(seg_pop)

seg_results <- lapply(names(seg_dims), function(dim) {
  lapply(levels(seg_pop[[dim]]), function(v) {
    run_all_kpis(seg_pop[seg_pop[[dim]] == v, ]) %>%
      mutate(dimension = seg_dims[[dim]], segment = v, .before = 1)
  }) %>% bind_rows()
}) %>%
  bind_rows() %>%
  group_by(kpi) %>%
  mutate(p_holm = p.adjust(p_value, method = "holm"), significant = p_holm < 0.05) %>%
  ungroup()


# ---------------------------------------------------------------------
# 2. Heterogeneity: model with and without the interaction group x
#    segment, Wald test with robust (sandwich) standard errors. A small
#    p-value means the effect of the stronger boost is not the same in
#    all the segments of that dimension.
# ---------------------------------------------------------------------
heterogeneity <- function(dim, s) {
  d <- seg_pop %>% mutate(group = relevel(factor(test_group), ref = "B"), seg = .data[[dim]])
  if (s$type == "ratio") {
    d <- d[d[[s$den]] > 0, ]
    d$yes <- d[[s$num]]
    d$no  <- d[[s$den]] - d[[s$num]]
    full       <- glm(cbind(yes, no) ~ group * seg, family = binomial, data = d)
    restricted <- glm(cbind(yes, no) ~ group + seg, family = binomial, data = d)
  } else {
    d$y <- d[[s$var]]
    full       <- lm(y ~ group * seg, data = d)
    restricted <- lm(y ~ group + seg, data = d)
  }
  w <- waldtest(full, restricted, vcov = function(m) vcovHC(m, type = "HC0"), test = "Chisq")
  tibble(dimension = seg_dims[[dim]], kpi = s$kpi,
         chi2 = w$Chisq[2], df = abs(w$Df[2]), p_value = w$`Pr(>Chisq)`[2])
}

seg_heterogeneity <- lapply(names(seg_dims), function(dim) {
  bind_rows(lapply(seg_kpis, function(s) heterogeneity(dim, s)))
}) %>%
  bind_rows() %>%
  mutate(p_holm = p.adjust(p_value, method = "holm"))


# ---------------------------------------------------------------------
# 3. Bulgaria
#    Bulgaria is the biggest country (40% of the players) and the one
#    that spends least. Before the test A and B behave the same there;
#    during the test group B almost does not use boosts while group A
#    uses them like the other countries. We compare both regions in
#    every period, and repeat the main test without Bulgaria to see if
#    the conclusions depend on it.
# ---------------------------------------------------------------------
region_pop <- player_period %>%
  mutate(region = factor(if_else(country == "Bulgaria", "Bulgaria", "Other countries"),
                         levels = c("Bulgaria", "Other countries")))

bulgaria_kpis <- seg_kpis[c(1, 3, 4)]   # boost usage, conversion, ARPU

combos <- expand_grid(period = levels(region_pop$period), region = levels(region_pop$region))

seg_bulgaria <- lapply(seq_len(nrow(combos)), function(i) {
  p <- combos$period[i]; r <- combos$region[i]
  d <- region_pop[region_pop$period == p & region_pop$region == r, ]
  bind_rows(lapply(bulgaria_kpis, function(s) run_kpi(d, s))) %>%
    mutate(period = p, region = r, .before = 1)
}) %>%
  bind_rows() %>%
  mutate(period = as_period(period), region = factor(region, levels = levels(region_pop$region)))

seg_without_bulgaria <- bind_rows(
  seg_overall %>% mutate(population = "All players in the test", .before = 1),
  run_all_kpis(filter(seg_pop, country != "Bulgaria")) %>%
    mutate(population = "Without Bulgaria", .before = 1)
) %>%
  group_by(population) %>%
  mutate(p_holm = p.adjust(p_value, method = "holm")) %>%
  ungroup()


# ---------------------------------------------------------------------
# 4. Level difficulty
#    Success rate of A and B by level band during the test, with and
#    without boost. level_stats only has attempts (not players), so here
#    the unit is the attempt and the p-values are optimistic; the point
#    is to see if the boost effect is present at every difficulty.
# ---------------------------------------------------------------------
band_breaks <- c(-1, 2, 3, 10, 25, 50, Inf)
band_labels <- c("0-2", "3", "4-10", "11-25", "26-50", "51+")

seg_levels <- level_stats %>%
  filter(period == "test") %>%
  mutate(band  = cut(level_number, breaks = band_breaks, labels = band_labels),
         boost = factor(if_else(used_boost == 1, "With boost", "Without boost"),
                        levels = c("With boost", "Without boost"))) %>%
  group_by(band, boost, test_group) %>%
  summarise(attempts = sum(attempts), successes = sum(successes)) %>%
  ungroup() %>%
  pivot_wider(names_from = test_group, values_from = c(attempts, successes)) %>%
  rowwise() %>%
  mutate(
    value_a = successes_A / attempts_A,
    value_b = successes_B / attempts_B,
    value_a_low  = prop.test(successes_A, attempts_A, correct = FALSE)$conf.int[1],
    value_a_high = prop.test(successes_A, attempts_A, correct = FALSE)$conf.int[2],
    value_b_low  = prop.test(successes_B, attempts_B, correct = FALSE)$conf.int[1],
    value_b_high = prop.test(successes_B, attempts_B, correct = FALSE)$conf.int[2],
    diff     = value_a - value_b,
    p_value  = prop.test(c(successes_A, successes_B), c(attempts_A, attempts_B), correct = FALSE)$p.value,
    lift_pct = 100 * diff / value_b
  ) %>%
  ungroup()


# ---------------------------------------------------------------------
# Figures
# ---------------------------------------------------------------------
# Forest plot of the lift of A over B in every segment. Dashed line =
# lift for all the players of the test.
forest_plot <- function(kpis, title) {
  d <- seg_results %>%
    filter(kpi %in% kpis) %>%
    mutate(kpi       = factor(kpi, levels = kpis),
           dimension = factor(dimension, levels = seg_dims),
           segment   = factor(segment, levels = rev(unique(segment))),
           status    = ifelse(significant, "Significant (Holm p < 0.05)", "Not significant"),
           label     = sprintf("%+.0f%%", lift_pct),
           label_x   = ifelse(lift_pct < 0, lift_ci_low, lift_ci_high),
           label_just = ifelse(lift_pct < 0, 1.2, -0.2))
  overall <- seg_overall %>% filter(kpi %in% kpis) %>% mutate(kpi = factor(kpi, levels = kpis))

  ggplot(d, aes(x = lift_pct, y = segment, colour = status)) +
    geom_vline(xintercept = 0, colour = text_light, linewidth = 0.4) +
    geom_vline(data = overall, aes(xintercept = lift_pct), colour = text_light,
               linewidth = 0.4, linetype = "dashed") +
    geom_linerange(aes(xmin = lift_ci_low, xmax = lift_ci_high), linewidth = 0.8) +
    geom_point(size = 2) +
    geom_text(aes(x = label_x, label = label, hjust = label_just), size = 2.6,
              colour = text_dark, show.legend = FALSE) +
    facet_grid(dimension ~ kpi, scales = "free", space = "free_y") +
    scale_colour_manual(values = c("Significant (Holm p < 0.05)" = group_colors[["A"]],
                                   "Not significant" = "#9c9c9c")) +
    scale_x_continuous(labels = function(x) paste0(x, "%"), expand = expansion(mult = c(0.25, 0.3))) +
    labs(title = title,
         subtitle = "Relative difference of A against B during the test, 95% CI. Dashed line: all players",
         x = NULL, y = NULL,
         caption = "Unit of analysis: player active in the test. Holm correction within each KPI over the 13 segments.") +
    theme(strip.text.y = element_text(angle = 0, hjust = 0),
          panel.grid.major.y = element_blank())
}

save_plot(forest_plot(c("Boost usage rate", "Boost success rate"),
                      "The boost is stronger for everybody, but in Bulgaria its use jumps much more"),
          "seg_forest_boost", width = 8, height = 6.5)
save_plot(forest_plot(c("Conversion (share of payers)", "ARPU", "Active days"),
                      "More payers and less play in every segment"),
          "seg_forest_business", width = 9, height = 6.5)

# Bulgaria vs the other countries in every period
bg_long <- groups_long(seg_bulgaria, period, region, kpi) %>%
  mutate(kpi = factor(kpi, levels = sapply(bulgaria_kpis, `[[`, "kpi"),
                      labels = c("Boost usage rate", "Conversion", "ARPU")))

bg_format <- function(x) ifelse(x < 1, paste0(round(100 * x), "%"), sprintf("%.1f", x))

p_bulgaria <- ggplot(bg_long, aes(x = period, y = value, fill = test_group)) +
  geom_col(position = position_dodge(width = 0.75), width = 0.65) +
  geom_errorbar(aes(ymin = low, ymax = high), position = position_dodge(width = 0.75),
                width = 0.15, colour = text_dark, linewidth = 0.35) +
  geom_text(aes(y = high, label = bg_format(value)), position = position_dodge(width = 0.75),
            vjust = -0.5, size = 2.6, colour = text_dark) +
  facet_grid(kpi ~ region, scales = "free_y", switch = "y") +
  scale_fill_group() +
  scale_x_discrete(labels = c(pre = "Pre-test", test = "Test", post = "Post-test")) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.18)), labels = NULL) +
  labs(title = "In Bulgaria, group B hardly used boosts during the test",
       subtitle = "Before the test both groups behaved the same. 95% CI. Players active in each period",
       x = NULL, y = NULL) +
  theme(strip.placement = "outside", strip.text.y.left = element_text(angle = 90),
        panel.grid.major = element_blank())
save_plot(p_bulgaria, "seg_bulgaria", width = 8, height = 6.5)

# Success rate by level band, with and without boost
levels_long <- groups_long(seg_levels, band, boost)

p_levels <- ggplot(levels_long, aes(x = band, y = value, colour = test_group)) +
  geom_pointrange(aes(ymin = low, ymax = high), position = position_dodge(width = 0.5),
                  size = 0.35, linewidth = 0.6) +
  facet_wrap(~ boost) +
  scale_color_group() +
  scale_y_continuous(labels = label_percent(accuracy = 1), limits = c(0, NA)) +
  labs(title = "The stronger boost wins more at every difficulty; without boost A and B are almost equal",
       subtitle = "Success rate during the test by level band, 95% CI (unit: level attempt)",
       x = "Level", y = NULL)
save_plot(p_levels, "seg_levels", width = 8, height = 4.2)


# ---------------------------------------------------------------------
# Save and print
# ---------------------------------------------------------------------
save_table(readable_results(seg_results), "seg_results")
save_table(mutate(seg_heterogeneity, chi2 = round(chi2, 2),
                  across(c(p_value, p_holm), ~ signif(.x, 3))), "seg_heterogeneity")
save_table(readable_results(seg_bulgaria), "seg_bulgaria")
save_table(readable_results(seg_without_bulgaria), "seg_without_bulgaria")
save_table(seg_levels %>% mutate(across(c(starts_with("value_"), diff), ~ round(.x, 4)),
                                 lift_pct = round(lift_pct, 1), p_value = signif(p_value, 3)),
           "seg_levels")

show <- function(df) print(as.data.frame(df), digits = 4)
lift_text <- function(r) sprintf("%+.1f%% [%+.1f, %+.1f]", r$lift_pct, r$lift_ci_low, r$lift_ci_high)

cat("\n== A vs B by segment ==\n")
show(seg_results %>% transmute(dimension, segment, kpi, n_a, n_b, lift = lift_text(seg_results),
                               p_holm = fmt_p(p_holm)))
cat("\n== Heterogeneity (does the effect differ between segments?) ==\n")
show(seg_heterogeneity %>% transmute(dimension, kpi, chi2 = round(chi2, 1), df,
                                     p = fmt_p(p_value), p_holm = fmt_p(p_holm)))
cat("\n== Bulgaria vs other countries ==\n")
show(seg_bulgaria %>% transmute(period, region, kpi, A = signif(value_a, 3), B = signif(value_b, 3),
                                lift = lift_text(seg_bulgaria), p = fmt_p(p_value)))
cat("\n== Main results with and without Bulgaria ==\n")
show(seg_without_bulgaria %>% transmute(population, kpi, lift = lift_text(seg_without_bulgaria),
                                        p_holm = fmt_p(p_holm)))
cat("\n== Level bands ==\n")
show(seg_levels %>% transmute(band, boost, A = fmt_pct(value_a), B = fmt_pct(value_b),
                              lift = sprintf("%+.1f%%", lift_pct), p = fmt_p(p_value)))
