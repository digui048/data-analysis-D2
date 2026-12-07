# =====================================================================
# functions_stats.R
# Helpers to compare group A (stronger boost) against group B (control).
#
# The unit of analysis is always the PLAYER: level attempts of the same
# player are not independent, so tests on attempts would overstate the
# evidence. Three kinds of KPI:
#
#   compare_props()  share of players with a 0/1 outcome (e.g. payer)
#                    -> two-proportion z-test, CI of the difference,
#                       Cohen's h
#   compare_means()  per-player value (e.g. revenue)
#                    -> Welch t-test, Mann-Whitney U as a robust check,
#                       bootstrap CI of the difference (revenue is very
#                       skewed), Cohen's d
#   compare_ratio()  pooled rate num / den (e.g. boosted successes /
#                    boosted attempts)
#                    -> binomial GLM on player counts with robust
#                       (sandwich) standard errors, bootstrap CI
#                       resampling players, odds ratio, Cohen's h
#
# All of them return one row with the same columns, so results can be
# stacked into one table and corrected for multiple testing (Holm).
# =====================================================================

if (!exists("data_dir")) source("R/00_setup.R")

n_boot <- 2000

effect_magnitude <- function(es) {
  a <- abs(es)
  case_when(is.na(a) ~ NA_character_,
            a < 0.2 ~ "negligible",
            a < 0.5 ~ "small",
            a < 0.8 ~ "medium",
            TRUE ~ "large")
}

result_row <- function(kpi, family, test, n_a, n_b, value_a, value_b,
                       a_low, a_high, b_low, b_high, diff, ci_low, ci_high,
                       p_value, p_robust, effect_size, effect_measure,
                       odds_ratio = NA_real_) {
  tibble(
    family = family, kpi = kpi, test = test,
    n_a = n_a, n_b = n_b,
    value_a = value_a, value_a_low = a_low, value_a_high = a_high,
    value_b = value_b, value_b_low = b_low, value_b_high = b_high,
    diff = diff, ci_low = ci_low, ci_high = ci_high,
    lift_pct = 100 * diff / value_b,
    lift_ci_low = 100 * ci_low / value_b,
    lift_ci_high = 100 * ci_high / value_b,
    p_value = p_value, p_robust = p_robust,
    odds_ratio = odds_ratio,
    effect_size = effect_size, effect_measure = effect_measure,
    magnitude = effect_magnitude(effect_size)
  )
}


# ---------------------------------------------------------------------
# 0/1 outcome per player
# ---------------------------------------------------------------------
compare_props <- function(df, var, kpi = var, family = NA_character_) {
  df <- df[!is.na(df[[var]]), ]
  a <- df[[var]][df$test_group == "A"]
  b <- df[[var]][df$test_group == "B"]
  pa <- mean(a); pb <- mean(b)
  test <- prop.test(c(sum(a), sum(b)), c(length(a), length(b)), correct = FALSE)
  ci_a <- prop.test(sum(a), length(a), correct = FALSE)$conf.int
  ci_b <- prop.test(sum(b), length(b), correct = FALSE)$conf.int
  result_row(kpi, family, "Two-proportion z-test",
             length(a), length(b), pa, pb, ci_a[1], ci_a[2], ci_b[1], ci_b[2],
             pa - pb, test$conf.int[1], test$conf.int[2],
             test$p.value, NA_real_,
             2 * asin(sqrt(pa)) - 2 * asin(sqrt(pb)), "Cohen's h",
             odds_ratio = (pa / (1 - pa)) / (pb / (1 - pb)))
}


# ---------------------------------------------------------------------
# Mean of a per-player value
# ---------------------------------------------------------------------
boot_mean_diff <- function(a, b, reps = n_boot) {
  replicate(reps, mean(sample(a, replace = TRUE)) - mean(sample(b, replace = TRUE)))
}

compare_means <- function(df, var, kpi = var, family = NA_character_) {
  df <- df[!is.na(df[[var]]), ]
  a <- df[[var]][df$test_group == "A"]
  b <- df[[var]][df$test_group == "B"]
  welch <- t.test(a, b)
  mw <- wilcox.test(a, b, exact = FALSE)
  boot <- boot_mean_diff(a, b)
  ci <- quantile(boot, c(0.025, 0.975), names = FALSE)
  ci_a <- t.test(a)$conf.int
  ci_b <- t.test(b)$conf.int
  sd_pooled <- sqrt(((length(a) - 1) * var(a) + (length(b) - 1) * var(b)) /
                      (length(a) + length(b) - 2))
  result_row(kpi, family, "Welch t-test (bootstrap CI)",
             length(a), length(b), mean(a), mean(b), ci_a[1], ci_a[2], ci_b[1], ci_b[2],
             mean(a) - mean(b), ci[1], ci[2],
             welch$p.value, mw$p.value,
             (mean(a) - mean(b)) / sd_pooled, "Cohen's d")
}


# ---------------------------------------------------------------------
# Pooled rate sum(num) / sum(den), players with den > 0
# ---------------------------------------------------------------------
boot_ratio <- function(num, den, reps = n_boot) {
  n <- length(num)
  replicate(reps, {
    i <- sample.int(n, n, replace = TRUE)
    sum(num[i]) / sum(den[i])
  })
}

compare_ratio <- function(df, num, den, kpi, family = NA_character_) {
  df <- df[df[[den]] > 0, ]
  is_a <- df$test_group == "A"
  na_ <- df[[num]][is_a];  da <- df[[den]][is_a]
  nb_ <- df[[num]][!is_a]; db <- df[[den]][!is_a]
  ra <- sum(na_) / sum(da); rb <- sum(nb_) / sum(db)

  boot_a <- boot_ratio(na_, da)
  boot_b <- boot_ratio(nb_, db)
  ci <- quantile(boot_a - boot_b, c(0.025, 0.975), names = FALSE)

  # Binomial GLM on the counts of each player, robust (sandwich) errors to
  # account for players being more or less skilled (overdispersion)
  model_df <- tibble(group = relevel(factor(df$test_group), ref = "B"),
                     yes = df[[num]], no = df[[den]] - df[[num]])
  model <- glm(cbind(yes, no) ~ group, family = binomial, data = model_df)
  robust <- coeftest(model, vcov. = vcovHC(model, type = "HC0"))

  result_row(kpi, family, "Binomial GLM, robust SE (bootstrap CI)",
             length(na_), length(nb_), ra, rb,
             quantile(boot_a, 0.025, names = FALSE), quantile(boot_a, 0.975, names = FALSE),
             quantile(boot_b, 0.025, names = FALSE), quantile(boot_b, 0.975, names = FALSE),
             ra - rb, ci[1], ci[2],
             robust["groupA", "Pr(>|z|)"], NA_real_,
             2 * asin(sqrt(ra)) - 2 * asin(sqrt(rb)), "Cohen's h",
             odds_ratio = exp(coef(model)[["groupA"]]))
}


# ---------------------------------------------------------------------
# One row per group (A / B) with value and CI, for plotting. `...` are the
# columns of the results table to keep (e.g. kpi, month_date).
# ---------------------------------------------------------------------
groups_long <- function(results, ...) {
  bind_rows(
    transmute(results, ..., test_group = "A", value = value_a, low = value_a_low, high = value_a_high),
    transmute(results, ..., test_group = "B", value = value_b, low = value_b_low, high = value_b_high)
  ) %>%
    mutate(test_group = factor(test_group, levels = c("A", "B")))
}


# ---------------------------------------------------------------------
# Holm correction over a table of results + readable version
# ---------------------------------------------------------------------
add_holm <- function(results) {
  results %>% mutate(p_holm = p.adjust(p_value, method = "holm"),
                     significant = p_holm < 0.05)
}

readable_results <- function(results, digits = 4) {
  results %>%
    mutate(across(any_of(c("value_a", "value_a_low", "value_a_high", "value_b", "value_b_low",
                           "value_b_high", "diff", "ci_low", "ci_high", "odds_ratio",
                           "effect_size")), ~ round(.x, digits)),
           across(any_of(c("lift_pct", "lift_ci_low", "lift_ci_high")), ~ round(.x, 1)),
           across(any_of(c("p_value", "p_robust", "p_holm")), ~ signif(.x, 3)))
}
