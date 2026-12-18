---
editor_options: 
  markdown: 
    wrap: 72
---

# Devlog: 2026-11-18

## Summary

Data cleaning and data diagnostics for the InfoDengue dataset are now
finished and split into two files: a cleaning notebook that produces the
modelling dataset `dengue_clean`, and an EDA notebook with all the
diagnostics behind each decision. Before today everything lived in one
exploratory notebook (`demo.Rmd`).

## Starting point

-   Raw combined file `data/processed/infodengue_dengue.rds`: 4,884,890
    rows, 32 columns, one row per municipality-week, SE 201001 to
    202642, 5,570 municipalities.
-   Target `casos`; predictors `pop` and six weekly climate variables
    (`tempmin/med/max`, `umidmin/med/max`).

## What was done

### 1. Column selection

Kept: `geocode`, `municipio_nome`, `SE`, `data_iniSE`, `casos`, `pop`
and the six climate variables. Dropped:

-   entirely empty columns (`casprov_est*`, `casconf`);
-   technical columns (`id`, `Localidade_id`, `versao_modelo`, `tweet`,
    `municipio_geocodigo`);
-   columns derived from case counts (`Rt`, `p_rt1`, `nivel`,
    `nivel_inc`, `transmissao`, `notif_accum_year`, `casos_est*`),
    because using them would be **leakage**. They may come back as
    lagged features or as a classification target;
-   `disease` (constant) and `receptivo` (dropped from the baseline to
    keep it simple).

Added helper columns: `uf_code` (state), `year`, `week`.

### 2. Missing data diagnostics

-   `casos` and `pop` have no NAs; the climate variables have 4 to 8%
    NAs.
-   Whole weather records go missing together: the largest
    `gg_miss_upset` pattern is all six variables missing at once.
-   By year: 4 to 12% until 2023, with a peak in **2017 (\~28%)**, and
    almost nothing from 2024 onwards.
-   By municipality: no municipality is entirely missing, but 201 have
    more than half of their series missing, and **190 of them are in
    Piaui**. A state mean alone cannot fill them.

### 3. Sanity checks

-   Impossible values: `tempmax` up to 69.9 °C, humidity up to 14,025%.
    Rule: temperature in [-5, 45] °C, humidity in [0, 100] %; values
    outside become NA (6,744 values).
-   Internal consistency (min \<= mean \<= max): 0 inconsistent records
    in the raw data. The rule stays in the pipeline as a safeguard.

### 4. Missing data strategy: decision

Three options were considered:

1.  Three-tier imputation (interpolation, spatial k-nearest neighbours,
    climatology), in `climate_imputation_section.Rmd`. Kept as the
    "advanced" option for a later iteration. Note that it uses
    interpolation and a full-sample climatology, so it looks at future
    values.
2.  `drop_na()` on the climate columns. **Rejected**: it drops about 8%
    of the rows, which is not "few" under the course guidelines, and it
    breaks the continuity of the weekly series (lags, ARIMA).
3.  **Adopted**: simple imputation using **only past information**, so
    there is no look-ahead bias and the dataset works for both the
    cross-section and the forecast.

### 5. Final pipeline (`analysis/02_cleaning.Rmd`)

1.  Column selection (above).
2.  Drop the last 4 provisional weeks (last week kept: SE 202638).
3.  Out-of-range and inconsistent climate values become NA.
4.  Flag `climate_imputed = TRUE` on rows with at least one climate NA.
5.  Imputation, each step filling only what is still missing:
    -   short gaps (up to 4 weeks): last observation carried forward
        (`zoo::na.locf`), within municipality;
    -   climatology: mean of the same municipality and week of the year
        over the **earlier** years, computed on observed values only;
    -   backup: state mean in the same week;
    -   last backup: national mean in the same week (mainly for 2010).
6.  Checks, then save `data/processed/dengue_clean.rds`.

The imputation uses `data.table` (`shift(cumsum())` by `geocode, week`).
It runs in seconds, where the `dplyr` version took several minutes.

### 6. Result

|  |  |
|------------------------------------|------------------------------------|
| Rows | 4,862,610 |
| Municipalities | 5,570 |
| Weeks | 873 (SE 201001 to 202638) |
| Columns | 16 |
| NAs left | 0 in all columns |
| Rows with imputed climate | 8.30% |
| Duplicates on `geocode` + `SE` | 0 |
| Climate ranges after imputation | temperature -0.5 to 42 °C, humidity 4.6 to 100 % |

## File reorganisation

| File | Content |
|------------------------------------|------------------------------------|
| `analysis/02_cleaning.Rmd` | cleaning decisions only, from raw data to `dengue_clean` |
| `R/02_cleaning.R` | generated with `knitr::purl()` from the Rmd; do not edit by hand |
| `analysis/eda.Rmd` | coverage, column diagnostics, missing values, rejected `drop_na`, sanity checks, extreme values, structural checks, check of the cleaned data |
| `output/figures/` | `missing_vis_miss.png`, `missing_by_year.png`, `missing_by_state.png` (written by `eda.Rmd`) |

`demo.Rmd` (the original exploratory notebook) and
`climate_imputation_section.Rmd` (the advanced three-tier imputation)
are not part of the pipeline. They have moved to `drafts/`, the folder
for test and reference R Markdown files.

## Open cleaning decisions

To be decided by the group, then implemented in
`analysis/02_cleaning.Rmd`.

1.  **Epidemiological week 53** (in 2014, 2020 and 2025). Needed for
    `ts(frequency = 52)`. Options:

    -   

        (a) merge it into week 52: sum `casos` and average the climate
            variables. All cases are kept;

    -   

        (b) drop it, which is simpler.

2.  **Population jumps in 2023**: 481 municipalities change by more than
    20% because of the 2022 census revision. Options:

    -   

        (a) keep `pop` as published: official, but it creates a break in
            the series;

    -   

        (b) interpolate between 2010 and 2022 to get a smooth series.

    It matters mostly if incidence (`casos / pop`) is the target.

3.  **Order min \<= mean \<= max after imputation**: broken in 44,130
    rows for temperature and 9,514 for humidity (each variable is filled
    on its own). Options:

    -   

        (a) leave it (about 0.9% of the rows; current choice);

    -   

        (b) when a record is partially missing, set the whole record to
            NA and impute it from one source;

    -   

        (c) sort the three values after imputation.

4.  **Extreme incidence values** (maximum 7,103 per 100k in one week).
    They look like real epidemics. Options:

    -   

        (a) keep them (proposed);

    -   

        (b) cap them or use a log transform, for models sensitive to
            outliers.

    This is closer to a modelling choice than a cleaning one.

Depending on the first model results:

5.  **`receptivo`**: excluded from the baseline. It could come back in a
    later iteration.
6.  **Advanced imputation** (spatial k-nearest neighbours,
    `drafts/climate_imputation_section.Rmd`): use it only if the errors
    in Piaui (68.6% imputed climate) are much worse than elsewhere.

## Open items

-   [ ] After imputation, 44,130 rows break
    `tempmin <= tempmed <= tempmax` and 9,514 break the humidity order.
    Each variable is filled on its own, and `tempmin` is missing less
    often than the others. Possible fix: impute the whole record from
    the same source.
-   [ ] Largest incidence per 100k: the maximum is 7,103 (Monjolos, MG,
    2024), and the top 20 are all small municipalities in 2023-2024 (the
    record epidemic years). They look like real epidemics, not errors.
    68.9% of the municipality-weeks have 0 cases.
-   [ ] Population: 481 jumps \> 20% in one year, **all in 2023** (2022
    census revision; maximum +312%, Japurá). Decide whether to smooth
    `pop` or to use it only as a scale variable.
-   [x] Implicit missing weeks: **none**. Every municipality has every
    week from its first week onwards.
-   [ ] Epidemiological week 53 occurs in 2014, 2020 and 2025: merge it
    into week 52 or drop it, for `ts(frequency = 52)`.
-   [x] Missing municipality: **Boa Esperança do Norte (MT, 5101837)**,
    created in 2023, so it has no InfoDengue series.
-   [ ] Piaui (UF 22): **68.6%** of rows have imputed climate (next
    highest: Santa Catarina 12.5%). Its results will be the least
    reliable.

## Limitations to report

-   About 8% of the climate values are imputed, concentrated in Piaui
    and in 2017.
-   For long gaps, the past-years climatology replaces real anomalies
    with typical values, so extreme years (often epidemic years) look
    more ordinary.
-   2010 has no earlier years, so its gaps rely on state or national
    means.
-   Missingness may be related to remoteness or to the quality of local
    surveillance, so it is probably not missing at random.

## Next steps

-   Cross-section: aggregate by municipality and season or year. Use
    total cases or incidence, mean climate, population and state
    dummies; the target may be `log(1 + casos)`.
-   Time series: start univariate on `casos`, then add climate as lagged
    regressors. The test set is the most recent periods.
-   Always compare against simple baselines (MSE table), cross-validate
    and iterate. Compare errors on `climate_imputed` TRUE vs FALSE.
