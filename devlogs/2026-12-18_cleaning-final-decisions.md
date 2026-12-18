---
editor_options: 
  markdown: 
    wrap: 72
---

# Devlog: 2026-12-18

## Summary

The four cleaning points left open on 2026-11-18 were settled with the
professor and implemented in `analysis/02_cleaning.Rmd`. Only one of
them changes the data: epidemiological week 53 is dropped.
`dengue_clean.rds` and `R/02_cleaning.R` were regenerated. This closes
Phase 0 of the time series roadmap.

## Decisions agreed with the professor

| Open point | Decision | Effect on the data |
|------------------------|------------------------|------------------------|
| Epidemiological week 53 (2014, 2020, 2025) | **drop it**, so every year has 52 weeks (`ts(frequency = 52)`) | 16,710 rows dropped |
| Population jumps in 2023 (481 municipalities, 2022 census) | **keep `pop` as published** for now | none |
| Order min \<= mean \<= max broken after imputation (\~0.9% of rows) | **leave it**, only reported | none |
| Extreme incidence (max 7,103 per 100k, 2023-2024) | **keep them**: real epidemics, not errors | none |

Week 53 is dropped right after the provisional weeks and **before** the
imputation, so the climatology and the carried-forward values are
computed on 52-week years only.

## Result

|   | Before (2026-11-18) | Now |
|------------------------|------------------------|------------------------|
| Rows | 4,862,610 | **4,845,900** |
| Municipalities | 5,570 | 5,570 |
| Weeks | 873 (SE 201001 to 202638) | **870** (no week 53) |
| Week 53 rows / cases dropped |  | 16,710 rows, 33,905 cases (2014, 2020, 2025) |
| NAs left | 0 | 0 |
| Duplicates on `geocode` + `SE` | 0 | 0 |
| Rows with imputed climate | 8.30% | 8.30% |
| Climate ranges |  | temperature -0.5 to 42 °C, humidity 4.57 to 100 % |
| Rows breaking min \<= mean \<= max | 44,130 temp / 9,514 humid | 44,072 temp / 9,497 humid (left as is) |

A new check, `stopifnot(!any(dengue_clean$week == 53))`, stops the
notebook if week 53 is still present.

## `receptivo` re-added

`receptivo` (InfoDengue climate receptivity, a 0/1 dummy derived from
temperature) was dropped on 2026-11-18 only for simplicity: it is not leakage.
It is now kept in `dengue_clean`, so that the time series can use it later as a
lagged regressor or as the transition variable of a regime model (STAR). Its few
NAs (~0.05%) are filled with past information only: last value of the
municipality, then the majority value of the state, then of the country, in the
same week. In `ts_series` it becomes `share_receptive`, the population share of
the area with receptive climate.

## Notes for the group

-   `data/` is gitignored, so the new dataset does not come with
    `git pull`. After pulling, **re-run `R/02_cleaning.R`** (or knit the
    notebook) to regenerate `data/processed/dengue_clean.rds`. No new
    download is needed.
-   The yearly totals of 2014, 2020 and 2025 now cover 52 weeks instead
    of 53. This slightly lowers those years in the cross-section, which
    aggregates by year (`Modeling/03_cross_section.R`).
-   Scripts that read `dengue_clean.rds` can start with
    `stopifnot(!any(dengue_clean$week == 53))` to catch an old version
    of the file.

## Limitations to report (added)

-   The cases of week 53 (33,905 in three years) are not in the data.
-   The 2023 population break is kept: incidence series (`casos / pop`)
    have a level shift in 2023.

## Next steps

Time series roadmap, Phase 1: build the national and area series
(`analysis/04a_ts_data.Rmd`), choose the areas and the target variable.
