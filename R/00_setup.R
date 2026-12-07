# =====================================================================
# 00_setup.R
# Packages, paths, test dates, plot style and helper functions shared by
# all the R scripts.
#
# Every script starts with:
#   source("R/00_setup.R")
#   source("R/01_load_data.R")
# The working directory must be the root of the repo (open
# data-analysis-D2.Rproj in RStudio and it is set automatically).
# =====================================================================

# ---------------------------------------------------------------------
# Packages (installed automatically the first time)
# ---------------------------------------------------------------------
packages <- c("dplyr", "tidyr", "readr", "ggplot2", "scales",
              "broom", "sandwich", "lmtest", "patchwork")

missing_packages <- packages[!packages %in% rownames(installed.packages())]
if (length(missing_packages) > 0) {
  install.packages(missing_packages, repos = "https://cloud.r-project.org")
}
suppressWarnings(suppressPackageStartupMessages(
  invisible(lapply(packages, library, character.only = TRUE))
))

options(dplyr.summarise.inform = FALSE, scipen = 999, width = 120)
# English month names in date axes, whatever the language of the computer
invisible(Sys.setlocale("LC_TIME", "C"))
set.seed(2020)


# ---------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------
data_dir <- file.path("data", "processed")
fig_dir  <- file.path("output", "figures")
tab_dir  <- file.path("output", "tables")

if (!dir.exists(data_dir)) {
  stop("data/processed not found. Set the working directory to the repo root.")
}
dir.create(fig_dir, showWarnings = FALSE, recursive = TRUE)
dir.create(tab_dir, showWarnings = FALSE, recursive = TRUE)


# ---------------------------------------------------------------------
# Test dates and labels
# ---------------------------------------------------------------------
launch_date <- as.Date("2020-01-01")
test_start  <- as.Date("2020-06-01")
test_end    <- as.Date("2020-09-30")
reset_date  <- as.Date("2020-10-01")
last_day    <- as.Date("2020-12-30")

period_levels <- c("pre", "test", "post")
period_labels <- c(pre  = "Pre-test (Jan-May)",
                   test = "Test (Jun-Sep)",
                   post = "Post-test (Oct-Dec)")

group_labels <- c(A = "A - stronger boost", B = "B - control")


# ---------------------------------------------------------------------
# Plot style
# Two-colour palette checked for colour-blind safety. The orange is a bit
# light on white, so plots always keep a legend or direct labels.
# ---------------------------------------------------------------------
group_colors <- c(A = "#257de0", B = "#f47230")
text_dark    <- "#191919"
text_light   <- "#666666"
grid_color   <- "#e6e6e6"
band_color   <- "#efefef"
# Plots of the whole game (not split by group) use one neutral colour, so
# blue and orange always mean group A and group B
neutral_color <- "#4d5b6a"

theme_set(
  theme_minimal(base_size = 11) +
    theme(
      text             = element_text(colour = text_dark),
      axis.text        = element_text(colour = text_light),
      plot.title       = element_text(face = "bold", size = 12),
      plot.subtitle    = element_text(colour = text_light),
      plot.caption     = element_text(colour = text_light, size = 8, hjust = 0),
      panel.grid.minor = element_blank(),
      panel.grid.major = element_line(colour = grid_color, linewidth = 0.3),
      legend.position  = "top",
      legend.title     = element_blank(),
      strip.text       = element_text(face = "bold")
    )
)

scale_color_group <- function(...) {
  scale_color_manual(values = group_colors, labels = group_labels, ...)
}
scale_fill_group <- function(...) {
  scale_fill_manual(values = group_colors, labels = group_labels, ...)
}

# Grey band marking the test period in time-series plots (x axis = Date)
test_period_band <- function(label = TRUE) {
  layers <- list(
    annotate("rect", xmin = test_start, xmax = test_end,
             ymin = -Inf, ymax = Inf, fill = band_color)
  )
  if (label) {
    layers <- c(layers, list(
      annotate("text", x = test_start + (test_end - test_start) / 2, y = Inf,
               label = "Test period", vjust = 1.5, size = 3, colour = text_light)
    ))
  }
  layers
}


# ---------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------
save_plot <- function(plot, name, width = 7, height = 4.5) {
  ggsave(file.path(fig_dir, paste0(name, ".png")), plot,
         width = width, height = height, dpi = 300, bg = "white")
  invisible(plot)
}

save_table <- function(df, name) {
  write_csv(df, file.path(tab_dir, paste0(name, ".csv")), na = "")
  invisible(df)
}

# Division that returns NA instead of Inf / NaN when the denominator is 0
safe_div <- function(num, den) ifelse(den > 0, num / den, NA_real_)

# Rounds halves away from zero, like MySQL. R's round() sends an exact half
# to the even digit (round(25.985, 2) = 25.98, MySQL gives 25.99), so the
# tables that are compared with SQL use this one.
round_sql <- function(x, digits = 0) {
  m <- 10^digits
  sign(x) * floor(abs(x) * m + 0.5 + 1e-9) / m
}

# Formatting for printed results and report tables
fmt_p   <- function(p) ifelse(p < 0.001, "< 0.001", formatC(p, format = "f", digits = 3))
fmt_pct <- function(x, digits = 1) paste0(formatC(100 * x, format = "f", digits = digits), "%")
fmt_num <- function(x, digits = 2) formatC(x, format = "f", digits = digits, big.mark = ",")

# Label a period vector with the fixed order pre -> test -> post
as_period <- function(x) factor(x, levels = period_levels)
