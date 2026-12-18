---
title: "devlogs/2026-11-30_cross-section-first-models.md"
output: html_document
date: "2026-11-30"
---

# Devlog: 2026-11-30

## Summary

Ran the full pipeline on my computer (download, cleaning) and built a first
cross-section model. These are **first trial results**, before the open
cleaning decisions are settled.

## What was done

- Cloned the repo, ran `01_download_infodengue.R` and `02_cleaning.R`.
- Added `Modeling/03_cross_section.R`:
  - one row per municipality and year (2010-2025);
  - target: `log(1 + yearly cases)`;
  - train on 2010-2024, test on 2025.

## Results (test MSE, 2025)

| Model | MSE | RMSE |
|---|---|---|
| Mean | 6.22 | 2.49 |
| Population | 4.50 | 2.12 |
| Pop + climate | 3.39 | 1.84 |
| Pop + climate + state | 2.80 | 1.67 |

- Each group of predictors reduces the error.
- Only 3 municipalities have more than 50% imputed climate in 2025
  (MSE 4.28 vs 2.80), too few to conclude anything.

## Next steps

- Settle the open cleaning decisions (week 53, population, extreme values).
- Try cross-validation over several years and other models.
- Add lagged cases as a predictor?