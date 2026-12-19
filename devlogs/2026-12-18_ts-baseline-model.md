# Devlog: 2026-12-18, time series Phases 2 and 4 (diagnostics and baseline)

## Summary

Diagnostics done and baseline estimated. The baseline beats both reference forecasts, especially at h = 4. Results read on 2026-12-19.

## Files

-   `analysis/04c_ts_diagnostics.Rmd`: diagnostics (needs `install.packages("urca")`).
-   `analysis/04d_ts_models.Rmd`, section 2: baseline and its evaluation.

## Diagnostics

We checked, and corrected where needed, seasonality and stationarity, and looked for the number of lags:

-   **Seasonality**: handled with week-of-year dummies, as suggested by the professor.
-   **Stationarity**: ADF rejects the unit root in every series, so `y` stays in levels.
-   **Lags**: AIC/BIC suggest 1 to 7; p = 2 and p = 6 compared in the CV.

## Baseline

-   OLS regression of `y` on week-of-year dummies and lags of `y`, one regression per horizon. No external variables.
-   **p = 2 kept**: forecasts as well as p = 6.
-   MASE at h = 4: Brazil 0.41 vs naive 0.85. Better than naive in Brazil, Sao Paulo and Belo Horizonte; about equal in Fortaleza.
-   Weak point: much larger errors in high-incidence weeks (slow to follow an exploding epidemic).
-   Residuals: no autocorrelation left (Ljung-Box).

## Open points

-   04d: switch the plot and the residual check to p = 2; write the interpretation.
-   Sao Paulo: keep it, or replace it with Rio de Janeiro or Brasilia.

## Next steps

-   Diagnostics notebook: add nonlinearity tests on the baseline residuals and climate cross-correlations.
-   Complex model: add other variables (lagged climate, `share_receptive`); candidate STAR.
-   Evaluate it with the same functions, then the final comparison on the out-of-sample period.
