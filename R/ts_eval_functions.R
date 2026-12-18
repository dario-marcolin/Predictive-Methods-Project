# =============================================================================
# ts_eval_functions.R
# Shared evaluation tools for the time series forecasts (Phase 3).
#
# This file is written by hand (it is NOT generated with purl).
# Load it at the top of a notebook with:
#   source(here::here("R", "ts_eval_functions.R"))
#
# Contents
#   1. make_origins()          the forecast origins of the cross-validation
#   2. rolling_cv()            rolling-origin cross-validation on ONE series
#      cv_by_series()          the same, repeated on several series
#   3. fc_naive(), fc_snaive() reference forecasts (not competing models)
#   4. eval_metrics()          RMSE, MAE, MASE, interval coverage and width
#
# -----------------------------------------------------------------------------
# The rule every forecasting function must follow
# -----------------------------------------------------------------------------
# A forecasting function (the baseline, the complex model, the references)
# must have exactly these three arguments:
#
#     my_forecast <- function(train, h, target) { ... }
#
#   train  : the rows of ONE series from the first week up to the origin
#            (the only data the model is allowed to use);
#   h      : the horizon, in weeks (1, 2 or 4);
#   target : the row of the week to forecast. Only its SE, date and week can
#            be used (e.g. to know which week-of-year dummy applies).
#
# and must return a one-row tibble with three columns, on the LOG scale:
#
#     tibble(pred = ..., lower = ..., upper = ...)
#
#   pred         : the forecast of y = log(1 + cases);
#   lower, upper : the 95% prediction interval (NA if the model has none).
#
# Forecasts are made on the log scale and evaluated on cases:
# exp(pred) - 1 is a MEDIAN forecast of the cases, not a mean.
# =============================================================================

library(dplyr)
library(tibble)


# =============================================================================
# 1. Forecast origins
# =============================================================================
#
# Expanding window: at the origin in row i, the model is estimated on rows
# 1 to i and forecasts row i + h. The first origin is the first week on or
# after `first_se`; the next ones move forward by `step` weeks. The last origin
# leaves room for the longest horizon `max_h` inside the data.
#
# `df` must contain one series only, sorted by SE, and only the in-sample
# period (the out-of-sample period is never used in the cross-validation).
#
# Returns the ROW NUMBERS of the origins.

make_origins <- function(df, first_se, step = 4, max_h = 4) {
  first_row <- which(df$SE >= first_se)[1]   # first week on or after first_se
  last_row  <- nrow(df) - max_h              # last origin that can still be scored

  if (is.na(first_row) || first_row > last_row) {
    stop("first_se is outside the data or too close to its end")
  }

  origins <- seq(from = first_row, to = last_row, by = step)
  return(origins)
}


# =============================================================================
# 2. Rolling-origin cross-validation
# =============================================================================
#
# For every origin and every horizon:
#   1. keep only the weeks up to the origin (train);
#   2. ask the forecasting function for the forecast of origin + h;
#   3. store the forecast next to the true value.
#
# Returns one row per origin and horizon.

rolling_cv <- function(df, fc_fun, origins, horizons = c(1, 2, 4), model = "model") {
  df <- arrange(df, SE)
  results <- list()

  for (i in origins) {
    train <- df[1:i, ]                      # data available at the origin

    for (h in horizons) {
      j <- i + h                            # row of the week to forecast
      if (j > nrow(df)) next

      target   <- df[j, c("SE", "date", "week")]
      forecast <- fc_fun(train, h, target)

      results[[length(results) + 1]] <- tibble(
        model      = model,
        origin_SE  = df$SE[i],
        h          = h,
        target_SE  = df$SE[j],
        date       = df$date[j],
        y_true     = df$y[j],               # true value, log scale
        casos_true = df$casos[j],           # true value, cases
        pred       = forecast$pred,
        lower      = forecast$lower,
        upper      = forecast$upper
      )
    }
  }

  return(bind_rows(results))
}


# The same cross-validation, repeated on each series of a long tibble
# (e.g. ts_series filtered on the in-sample period and on the kept series).

cv_by_series <- function(data, fc_fun, first_se, step = 4,
                         horizons = c(1, 2, 4), model = "model") {
  series_names <- unique(as.character(data$series))
  results <- list()

  for (s in series_names) {
    one_series <- data |>
      filter(series == s) |>
      arrange(SE)

    origins <- make_origins(one_series, first_se, step = step, max_h = max(horizons))
    cv      <- rolling_cv(one_series, fc_fun, origins, horizons, model)

    cv$series <- s
    results[[s]] <- cv
  }

  all_results <- bind_rows(results) |>
    relocate(series, .after = model)
  return(all_results)
}


# =============================================================================
# 3. Reference forecasts
# =============================================================================
# Not competing models: they show what "common sense" achieves.
# Their 95% intervals use the spread of the past changes in the training data.

# Naive: the week to forecast will be like the last observed week.
fc_naive <- function(train, h, target) {
  y <- train$y
  n <- length(y)

  pred <- y[n]                                  # last observed value

  changes_h <- y[(h + 1):n] - y[1:(n - h)]      # past changes over h weeks
  spread    <- sd(changes_h)

  return(tibble(pred  = pred,
                lower = pred - 1.96 * spread,
                upper = pred + 1.96 * spread))
}

# Seasonal naive: the week to forecast will be like the same week one year
# earlier. The target is row n + h, so the same week one year earlier is row
# n + h - 52, which is always in the training data for h <= 52.
fc_snaive <- function(train, h, target) {
  y <- train$y
  n <- length(y)

  pred <- y[n + h - 52]                         # same week, previous year

  changes_52 <- y[53:n] - y[1:(n - 52)]         # past year-on-year changes
  spread     <- sd(changes_52)

  return(tibble(pred  = pred,
                lower = pred - 1.96 * spread,
                upper = pred + 1.96 * spread))
}


# =============================================================================
# 4. Metrics
# =============================================================================
#
# cv        : output of cv_by_series() (several models can be stacked with
#             bind_rows() and compared in the same table).
# in_sample : the in-sample data of the same series. Used for:
#   - the MASE scale: mean absolute error, in cases, of the seasonal naive
#     forecast over the in-sample period, 1/(T-52) * sum |casos_t - casos_{t-52}|;
#   - the "high-incidence" weeks: the weeks whose true cases are in the top
#     `high_share` (10%) of the in-sample weekly cases of the series.
#
# All errors are computed on the scale of the cases (exp(log forecast) - 1),
# for all weeks and for the high-incidence weeks only (missing an epidemic is
# the costly error for dengue).
#
# Metrics, by model, series and horizon:
#   rmse     root mean squared error: quadratic loss, punishes large misses
#   mae      mean absolute error: absolute loss, whose optimal predictor is
#            the median (consistent with exp(pred) - 1)
#   mase     mae / in-sample seasonal naive mae: below 1 = beats
#            "same week last year"
#   coverage share of true values inside the 95% interval (target: 0.95)
#   width    mean width of the 95% interval, in cases

eval_metrics <- function(cv, in_sample, high_share = 0.10) {

  # Step 1: one scale and one threshold per series, from the in-sample data
  series_info <- in_sample |>
    mutate(series = as.character(series)) |>
    arrange(series, SE) |>
    group_by(series) |>
    summarise(
      mase_scale     = mean(abs(casos - lag(casos, 52)), na.rm = TRUE),
      high_threshold = quantile(casos, 1 - high_share),
      .groups = "drop"
    )

  # Step 2: back to cases, errors, interval check, high-incidence flag
  scored <- cv |>
    mutate(series = as.character(series)) |>
    left_join(series_info, by = "series") |>
    mutate(
      pred_cases  = expm1(pred),
      lower_cases = expm1(lower),
      upper_cases = expm1(upper),
      error       = casos_true - pred_cases,
      inside      = casos_true >= lower_cases & casos_true <= upper_cases,
      high_week   = casos_true >= high_threshold
    )

  # Step 3: metrics on all weeks
  metrics_all <- scored |>
    group_by(model, series, h) |>
    summarise(
      n        = n(),
      rmse     = sqrt(mean(error^2)),
      mae      = mean(abs(error)),
      mase     = mean(abs(error)) / first(mase_scale),
      coverage = mean(inside),
      width    = mean(upper_cases - lower_cases),
      .groups  = "drop"
    ) |>
    mutate(weeks = "all")

  # Step 4: the same metrics on the high-incidence weeks only
  metrics_high <- scored |>
    filter(high_week) |>
    group_by(model, series, h) |>
    summarise(
      n        = n(),
      rmse     = sqrt(mean(error^2)),
      mae      = mean(abs(error)),
      mase     = mean(abs(error)) / first(mase_scale),
      coverage = mean(inside),
      width    = mean(upper_cases - lower_cases),
      .groups  = "drop"
    ) |>
    mutate(weeks = "high incidence")

  # Step 5: one table, sorted so that models are next to each other
  metrics <- bind_rows(metrics_all, metrics_high) |>
    relocate(weeks, .after = h) |>
    arrange(series, h, weeks, model)
  return(metrics)
}
