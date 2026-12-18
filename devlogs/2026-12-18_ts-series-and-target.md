# Devlog: 2026-12-18, time series Phase 1 (series, target, split)

## Summary

Phase 1 of the time series roadmap is done: the weekly series are built, the target is chosen and the in-sample / out-of-sample split is fixed.

## Files

-   `analysis/04a_ts_series.Rmd` (script `R/04a_ts_series.R`): builds `data/processed/ts_series.rds`, one row per series-week.
-   `analysis/04b_ts_target.Rmd`: analysis behind the choice of the target, no data saved, no script.
-   Pipeline from scratch: `01_download_infodengue.R` → `02_cleaning.R` → `04a_ts_series.R`. 04a stops if `dengue_clean.rds` still has week 53.

## `ts_series.rds`

-   13 series × 870 weeks: Brazil, the 5 macro-regions, 7 large cities (Sao Paulo, Rio de Janeiro, Belo Horizonte, Brasilia, Goiania, Fortaleza, Manaus). All candidates are kept; the analysis selects with `filter()`.
-   Cases and population summed over the municipalities; climate and `share_receptive` as population-weighted means; `share_imputed` = population share with imputed climate.
-   `y = log1p(casos)` (target) and `sample` (in-sample / out-of-sample).
-   Checks: 870 weeks per series, no NA, regions sum to Brazil, no zero week in the national series.

## Decisions

-   **Prediction aim**: forecast weekly dengue cases in Brazil at h = 1, 2, 4 weeks. At h = 1 persistence dominates; longer horizons matter for early warning. Climate lags must satisfy j \>= h.
-   **Series**: Brazil is the main series (full analysis and iterations). Sao Paulo, Belo Horizonte and Fortaleza are robustness series (same two models, key tests, no iteration). Climate = our population-weighted aggregation.
-   **Target**: `log(1 + casos)` for all series. The log stabilises the variance (yearly sd roughly proportional to the yearly mean). Incidence rejected: InfoDengue's `pop` has one value for 2010-2022 and one from 2023, so it adds an artificial jump and removes no real growth.
-   **Split**: in-sample SE 201001-202526 (2024 included; rolling-origin CV happens inside it); out-of-sample SE 202527-202638 (2026 season), used once at the end. Alternative scenario for Phase 5: 2024 out-of-sample.

## Findings to remember

-   End-of-year reporting artefact in every series: the last weeks of December drop, week 1 rebounds. Not corrected; deterministic seasonality would absorb it. One-offs: spike at the end of 2016, collapse at the end of 2021.
-   Seasonal peak in weeks 8-19 in Brazil, Sao Paulo and Belo Horizonte; Fortaleza about 5 weeks later. Belo Horizonte has epidemics about every 3 years.
-   2024 is a record (about 10.5 million cases in Brazil) except in Fortaleza. The level of the national series rises from 2022.
-   COVID 2020-2021: low years, but not lower than 2017-2018; under-notification possible, not provable.
-   Weeks with \> 50% imputed climate: two national outages (end of 2017, end of 2020), in the low season.

## Changes to the cleaning

-   `receptivo` re-added to `dengue_clean` (0/1, NAs filled with past information only); see `2026-12-18_cleaning-final-decisions.md`.

## Open points

-   Sao Paulo: almost no dengue until 2022, then a structural break. Keep it as a case study of the break, or replace it with Rio de Janeiro or Brasilia.
-   Seasonality: settled by the professor's message (time dummies in the model, or the residual of an ancillary regression on the dummies), so week-of-year dummies, not (1 - L\^52).

## Next steps

Phase 2, diagnostics on the in-sample period (`analysis/04c_ts_diagnostics.Rmd`).
