# Devlog: 2026-12-18, time series Phase 3 (evaluation functions)

## Summary

Hand-written functions that evaluate every forecasting model in the same way. Checked on the naive and seasonal naive forecasts.

## Files

-   `R/ts_eval_functions.R`: the functions, loaded with `source()`.
-   `analysis/04d_ts_models.Rmd`, section 1: the check.

## Decisions

-   **Rolling-origin CV** with an expanding window, inside the in-sample period only. First origin SE 202001, step 4 weeks, h = 1, 2, 4 (71 forecasts per series and horizon).
-   **Every model** is a function `fc_fun(train, h, target)` returning forecast and 95% interval on the log scale, so all models go through the same CV.
-   **Metrics** in cases: RMSE, MAE, MASE (scale = in-sample seasonal naive), interval coverage and width. On all weeks and on high-incidence weeks (top 10% of in-sample cases).

## Check

-   Passed: same number of forecasts everywhere, out-of-sample never used, naive forecasts correct.
-   Naive is much better than seasonal naive: short-term persistence matters more than the calendar.

## Next steps

Baseline model (`2026-12-18_ts-baseline-model.md`).
