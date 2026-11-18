# Predictive Methods Project: InfoDengue (dengue in Brazilian municipalities)

Context file for Claude Code. Summarises the project, the repository, the data
and every cleaning decision taken so far.

## Project

- Group project for the **Predictive Methods** course (Aix-Marseille University, AMSE).
- Two required exercises on the same topic:
  1. a **cross-section prediction**;
  2. a **time series forecast**.
- Data: weekly dengue surveillance from **InfoDengue** for all Brazilian
  municipalities, 2010 to today.
- The professor's guidelines ("Organization of Applied Tasks for Predictions",
  C. Muller) structure the work as: background, prediction aims, data diagnostics,
  predictive variables, estimation, several competing predictors (including simple
  baselines), comparison, cross-validation, interpretation, **iteration**, report.
  Dropping observations with missing values is acceptable "only if they are only few".

## Conventions

- Language: **R**, in **RStudio**, always opened through the `.Rproj`.
- **Everything in the repository is in English**: code, comments, file names, report.
- Paths with `here::here()` (needed because Knit uses the Rmd folder as working directory).
- Workflow: develop in **R Markdown**, then convert to a script with
  `knitr::purl("analysis/02_cleaning.Rmd", output = "R/02_cleaning.R", documentation = 2)`.
  The Rmd is the source; the `.R` file is regenerated, never edited by hand.
- Data are saved as **`.rds`** (keeps column types, compressed, fast);
  `.parquet` via `arrow` only if someone outside R needs the data.
- Strategy agreed by the group: **simple cleaning first, model, then iterate**
  (guidelines, section 13). Cleaning is not the core of the project; its
  simplifications go in the limitations section of the report.

## Repository structure

```
Predictive-Methods-Project/
├── Predictive-Methods-Project.Rproj
├── README.md
├── .gitignore                 # data/ and output/models/ are ignored
├── R/
│   ├── 01_download_infodengue.R   # done
│   ├── 02_cleaning.R              # generated with purl from the Rmd
│   ├── 03_cross_section.R         # to create
│   └── 04_time_series.R           # to create
├── analysis/
│   ├── eda.Rmd                    # diagnostics only (NA, extremes, coverage)
│   └── 02_cleaning.Rmd            # cleaning notebook -> dengue_clean
├── drafts/                        # test / reference Rmds, not part of the pipeline
│   ├── demo.Rmd                   # original exploratory notebook
│   └── climate_imputation_section.Rmd  # advanced 3-tier imputation
├── devlogs/YYYY-MM-DD.md          # daily log of decisions
├── report/report.Rmd              # final report, at the end
├── data/
│   ├── raw/infodengue/dengue/<geocode>.csv
│   ├── raw/municipios_coords.csv  # kelvins/municipios-brasileiros (lat/lon)
│   └── processed/
└── output/figures/, output/models/
```

## Data

- Download: `R/01_download_infodengue.R`, InfoDengue `alertcity` API
  (`https://info.dengue.mat.br/api/alertcity`, params `geocode`, `disease`,
  `format=csv`, `ew_start=1`, `ew_end=53`, `ey_start`, `ey_end`; no key).
  Municipality list from IBGE, fallback on
  `https://raw.githubusercontent.com/kelvins/municipios-brasileiros/main/csv/municipios.csv`
  (IBGE often times out from outside Brazil). Resumable, one CSV per municipality.
- Combined file: `data/processed/infodengue_dengue.rds`
  - **4,884,890 rows**, 32 columns, one row per **municipality-week**
  - key: `geocode` (int, 7 digits, first 2 = state/UF) + `SE` (epi week, `YYYYWW`)
  - range: SE 201001 to 202642 (2010-01-03 to 2026-10-18)
  - **5,570** municipalities in the data (5,571 downloaded: one to check)
- Main columns: `casos` (target), `pop`, climate `tempmin/tempmed/tempmax`,
  `umidmin/umidmed/umidmax`, `municipio_nome`, `data_iniSE`.

## Column decisions

| Group | Columns | Decision |
|---|---|---|
| Entirely empty | `casprov_est`, `casprov_est_min`, `casprov_est_max`, `casconf` | drop |
| Technical | `id`, `Localidade_id`, `versao_modelo`, `tweet`, `municipio_geocodigo` | drop |
| Derived from cases (**leakage**) | `Rt`, `p_rt1`, `nivel`, `nivel_inc`, `transmissao`, `notif_accum_year`, `casos_est_min/max` | drop as predictors; could return as **lagged** features or as a classification target |
| Constant | `disease` | drop |
| Climate receptivity (from temperature, not leakage) | `receptivo` | dropped from the baseline for simplicity (0.05% NA) |

## Missing data diagnostics (on the cleaned columns)

- `casos` and `pop`: **0 NA**.
- Climate: 4 to 8% NA per variable (`umidmed` 8.14%, `tempmed`/`tempmax` 8.11%,
  `umidmin` 7.83%, `umidmax` 6.75%, `tempmin` 4.15%).
- **Missing together**: `gg_miss_upset(nsets = 6)` shows the largest pattern is
  all six variables missing at once (190,541 rows), then all except `tempmin`
  (123,425). Whole weather records are missing, not single variables.
- **By year**: 4 to 12% per year in 2010-2023, peak in **2017 (~28%)**, 2020 ~13%,
  **~0.1% from 2024**.
- **By municipality** (share of weeks with `tempmed` missing):
  0%: 7 · (0,10]%: 4,770 · (10,50]%: 592 · (50,99.9]%: 201 · none at 100%.
- The 201 worst municipalities: **190 in Piaui (UF 22)**, 9 in Santa Catarina (42),
  2 in Minas Gerais (31). A state-level mean therefore cannot fill Piaui.
- Plots for the report (from the professor's C2E1 exercise): `vis_miss()` on a
  50,000-row sample sorted by `SE`; `gg_miss_fct()` by year and by state.

## Sanity checks (from `summary()`)

| Variable | Observed range | Assessment |
|---|---|---|
| `tempmin` | -0.5 to 38.0 | max implausible |
| `tempmax` | 3.4 to **69.9** | impossible above ~45 °C |
| `umidmin` / `umidmed` / `umidmax` | max **162.9 / 1155.2 / 14025.8** | impossible above 100% |
| `pop` | 776 to 12.3 M | plausible (Serra da Saudade to Sao Paulo), no zeros |
| `casos` | 0 to 85,389 per week | max to verify (sort by incidence per 100k) |

Rules adopted: temperature in **[-5, 45] °C**, humidity in **[0, 100] %**;
values outside become NA; records with min > mean > max inconsistencies get the
whole climate record set to NA. These NAs are then imputed like the others.

## Missing data strategy: history of the decision

1. Full three-tier version (temporal interpolation, k-nearest-neighbour spatial
   mean across states, climatology) written in `climate_imputation_section.Rmd`.
   Kept as the "advanced" option, to use if baseline models perform poorly
   (e.g. worse errors in Piaui). Chunks can stay with `eval=FALSE`.
2. `dengue_simple` = `drop_na()` on climate columns (4,487,273 rows, ~8% dropped).
   **Rejected as main dataset**: dropping weekly rows breaks the continuity of the
   series (lags, ARIMA) and 8% is not "few" by the guidelines.
3. **Adopted: simple imputation using only past information** (no look-ahead bias,
   valid for both the cross-section and the forecast).

## Adopted pipeline: raw -> `dengue_clean` (analysis/02_cleaning.Rmd)

1. Drop empty, technical, leakage and constant columns (table above).
2. Drop the last **4 provisional weeks** (late notifications still arriving).
3. Out-of-range and inconsistent climate values -> NA.
4. Flag `climate_imputed = TRUE` for every row with at least one climate NA.
5. **Step 1, short gaps**: `zoo::na.locf(maxgap = 4)` within each municipality
   (last observation carried forward, past only).
6. **Step 2, climatology from previous years only**: mean of the same municipality
   in the same week of the year over the **earlier** years
   (`group_by(geocode, week)`, `lag(cumsum())`).
7. **Backup**: state mean in the same week (`group_by(uf_code, SE)`).
8. Optional last backup if NAs remain: national mean in the same week
   (`group_by(SE)`), mainly for 2010, which has no previous year.
9. Save to `data/processed/dengue_clean.rds` (replaces the old `dengue_model.rds`).

Performance: step 6 with dplyr runs on ~295,000 groups and takes several minutes;
a `data.table` version (`shift(cumsum())` by `geocode, week`) does it in seconds.
Use `cache=TRUE` on the chunk and load the saved `.rds` in later scripts.

## To verify / open items

- [ ] Run the final pipeline and confirm **0 NA** in all columns
      (`summarise(across(everything(), ~ sum(is.na(.x))))`); add the national
      backup only if needed.
- [ ] Climate min/max inside the plausible ranges after imputation.
- [ ] Duplicates on `geocode` + `SE` (should be 0).
- [ ] **Implicit missing weeks** (absent rows): count weeks per municipality;
      if needed `tidyr::complete(geocode, SE)` and decide zero vs NA for `casos`.
- [ ] Largest values of incidence per 100k (`1e5 * casos / pop`): real epidemics or errors.
- [ ] Population jumps > 20% per year within a municipality (likely 2022 census).
- [ ] Which municipality is missing (5,570 vs 5,571).
- [ ] Epidemiological **week 53**: merge into week 52 or drop for `ts(frequency = 52)`.
- [ ] Save the missingness heatmaps to `output/figures/`.

## Limitations to report

- About 8% of climate values imputed, concentrated in **Piaui** and in **2017**.
- For long gaps the past-years climatology replaces real anomalies with typical
  values: extreme years (often epidemic years, e.g. El Nino) look more ordinary.
- 2010 has no previous years, so its gaps rely on the state or national mean.
- Results for Piaui are less reliable; missingness may be related to remoteness
  or to the quality of local surveillance (not missing at random).
- After modelling: compare errors on rows with `climate_imputed = TRUE` vs FALSE.

## Next steps (modelling, not cleaning)

- **Cross-section**: aggregate by municipality (season or year): total cases or
  incidence, mean climate, population, state dummies; target possibly `log(1 + casos)`.
- **Time series**: start univariate on `casos` (past values, trend, seasonality);
  add climate as **lagged** regressors in a second step; test set = most recent periods.
- Always include simple baseline predictors, then compare (MSE table),
  cross-validate, and iterate.
