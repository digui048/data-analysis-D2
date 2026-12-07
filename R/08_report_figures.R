# =====================================================================
# 08_report_figures.R
# Compact versions of two figures for the written report, where space is
# limited to about 5 pages:
#
#   1. Daily evolution of active players, conversion and ARPU in one
#      figure (05 splits them in two tall figures)
#   2. Bulgaria vs the other countries with the two KPIs that tell the
#      story (06 shows three)
#
# They are built from the tables saved by 05_time_effects.R and
# 06_segments.R, so run those first. No test is repeated here.
#
# Output: output/figures/report_*.png
# =====================================================================

source("R/00_setup.R")
source("R/functions_stats.R")


# ---------------------------------------------------------------------
# 1. Daily evolution
# ---------------------------------------------------------------------
time_daily <- read_csv(file.path(tab_dir, "time_daily.csv"), show_col_types = FALSE)

report_daily_plot <- function(var, title, labels, show_x = TRUE) {
  p <- ggplot(time_daily, aes(x = day, colour = test_group)) +
    test_period_band(label = var == "dau") +
    geom_line(aes(y = .data[[var]]), linewidth = 0.2, alpha = 0.35) +
    geom_line(aes(y = .data[[paste0(var, "_7d")]]), linewidth = 0.7, na.rm = TRUE) +
    scale_color_group() +
    scale_x_date(breaks = seq(as.Date("2020-03-01"), as.Date("2020-12-01"), by = "month"),
                 date_labels = "%b") +
    scale_y_continuous(labels = labels) +
    labs(title = title, x = NULL, y = NULL) +
    theme(plot.title = element_text(size = 9.5, face = "bold"))
  if (!show_x) p <- p + theme(axis.text.x = element_blank())
  p
}

p_report_daily <- (
  report_daily_plot("dau", "Daily active players (DAU)", label_comma(), show_x = FALSE) /
    report_daily_plot("conversion", "Conversion rate (payers / DAU)",
                      label_percent(accuracy = 1), show_x = FALSE) /
    report_daily_plot("arpu", "ARPU (revenue / DAU)", label_number(accuracy = 0.1))
) +
  plot_layout(guides = "collect") +
  plot_annotation(
    title = "A earns much more per player during the test, but its player base stops growing",
    subtitle = "Thin line: each day. Thick line: 7-day moving average within each period"
  ) &
  theme(legend.position = "bottom")
save_plot(p_report_daily, "report_daily", width = 7.5, height = 6)


# ---------------------------------------------------------------------
# 2. Bulgaria vs the other countries
# ---------------------------------------------------------------------
seg_bulgaria <- read_csv(file.path(tab_dir, "seg_bulgaria.csv"), show_col_types = FALSE)

bg_long <- seg_bulgaria %>%
  filter(kpi %in% c("Boost usage rate", "ARPU")) %>%
  groups_long(period, region, kpi) %>%
  mutate(period = factor(period, levels = period_levels),
         kpi    = factor(kpi, levels = c("Boost usage rate", "ARPU")))

bg_format <- function(x) ifelse(x < 1, paste0(round(100 * x), "%"), sprintf("%.1f", x))

p_report_bulgaria <- ggplot(bg_long, aes(x = period, y = value, fill = test_group)) +
  geom_col(position = position_dodge(width = 0.75), width = 0.65) +
  geom_errorbar(aes(ymin = low, ymax = high), position = position_dodge(width = 0.75),
                width = 0.15, colour = text_dark, linewidth = 0.3) +
  geom_text(aes(y = high, label = bg_format(value)), position = position_dodge(width = 0.75),
            vjust = -0.5, size = 2.5, colour = text_dark) +
  facet_grid(kpi ~ region, scales = "free_y", switch = "y") +
  scale_fill_group() +
  scale_x_discrete(labels = c(pre = "Pre-test", test = "Test", post = "Post-test")) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.2)), labels = NULL) +
  labs(title = "Bulgaria, the biggest and lowest-spending market, explains most of the extra boost use",
       subtitle = "Players active in each period, 95% CI. Before the test both groups behaved the same",
       x = NULL, y = NULL) +
  theme(strip.placement = "outside", strip.text.y.left = element_text(angle = 90),
        panel.grid.major = element_blank())
save_plot(p_report_bulgaria, "report_bulgaria", width = 7.5, height = 4.2)

cat("Report figures saved in", fig_dir, "\n")
