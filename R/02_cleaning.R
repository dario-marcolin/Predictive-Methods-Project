#' ---
#' title: "02 - Data cleaning"
#' author: "Predictive Methods group"
#' date: "`r Sys.Date()`"
#' output:
#'   html_document:
#'     toc: true
#' ---
#' 
#' This notebook contains **only the cleaning decisions**. It goes from the raw
#' combined file `infodengue_dengue.rds` to the modelling dataset `dengue_clean`,
#' saved as `data/processed/dengue_clean.rds`.
#' 
#' The diagnostics that motivate each decision (missing values, extreme values,
#' coverage, ...) are in `analysis/eda.Rmd`.
#' 
#' The script version is regenerated with:
#' 
#' ```r
#' knitr::purl("analysis/02_cleaning.Rmd", output = "R/02_cleaning.R", documentation = 2)
#' ```
#' 
#' Pipeline:
#' 
#' 1. Drop empty, technical, leakage and constant columns.
#' 2. Drop the last provisional weeks and epidemiological week 53.
#' 3. Out-of-range and inconsistent climate values -> NA.
#' 4. Flag the rows whose climate will be imputed.
#' 5. Impute climate using **past information only** (no look-ahead bias):
#'    short gaps (LOCF), climatology of earlier years, state mean, national mean.
#' 6. Checks and save.
#' 
#' ### Decisions agreed with the professor (December 2026)
#' 
#' The four cleaning points left open in the devlog of 2026-11-18 were discussed
#' with the professor. Only the first one changes the data.
#' 
#' | Open point | Decision | Where |
#' |---|---|---|
#' | Epidemiological week 53 (2014, 2020, 2025) | **drop it**, so every year has 52 weeks (`ts(frequency = 52)`) | section 2 |
#' | Population jumps in 2023 (481 municipalities, 2022 census) | **keep `pop` as published** for now | no change |
#' | Order min <= mean <= max broken after imputation (~0.9% of rows) | **leave it**, only reported | section 6 |
#' | Extreme incidence (max 7,103 per 100k, 2023-2024) | **keep them**: real epidemics, not errors | no change |
#' 
## ----setup, message = FALSE, warning = FALSE--------------------------------------------------------
library(tidyverse)
library(here)
library(zoo)         # na.locf()
library(data.table)  # fast grouped operations for the imputation

#' 
#' ## Parameters
#' 
## ----parameters-------------------------------------------------------------------------------------
climate_vars <- c("tempmin", "tempmed", "tempmax", "umidmin", "umidmed", "umidmax")
temp_vars    <- c("tempmin", "tempmed", "tempmax")
humid_vars   <- c("umidmin", "umidmed", "umidmax")

TEMP_RANGE          <- c(-5, 45)   # Brazil: record high ~45 °C, lows just below 0 in the South
HUMID_RANGE         <- c(0, 100)   # relative humidity, percent
N_PROVISIONAL_WEEKS <- 4           # most recent weeks, late notifications still arriving
MAX_GAP_WEEKS       <- 4           # longest gap filled by last observation carried forward

#' 
#' ## Import
#' 
## ----import-----------------------------------------------------------------------------------------
dengue_raw <- readRDS(here("data", "processed", "infodengue_dengue.rds"))
dim(dengue_raw)

#' 
#' ## 1. Column selection
#' 
#' | Group | Columns | Decision |
#' |---|---|---|
#' | Entirely empty | `casprov_est`, `casprov_est_min`, `casprov_est_max`, `casconf` | drop |
#' | Technical | `id`, `Localidade_id`, `versao_modelo`, `tweet`, `municipio_geocodigo` | drop |
#' | Derived from cases (leakage) | `Rt`, `p_rt1`, `nivel`, `nivel_inc`, `transmissao`, `notif_accum_year`, `casos_est`, `casos_est_min/max` | drop |
#' | Constant | `disease` | drop |
#' | Climate receptivity | `receptivo` | **kept** (re-added on 2026-12-18): 0/1 dummy derived from temperature, not leakage; candidate regressor or regime transition variable for the time series |
#' 
#' Instead of listing what to drop, we keep the columns we need: anything new
#' returned by the API is ignored. Helper columns are added for later use.
#' 
## ----columns----------------------------------------------------------------------------------------
dengue_clean <- dengue_raw |>
  select(geocode, municipio_nome, SE, data_iniSE, casos, pop, all_of(climate_vars), receptivo) |>
  mutate(
    receptivo = as.integer(receptivo),         # raw values are 0/1, sometimes written 0.0/1.0
    uf_code = as.integer(geocode %/% 100000),  # first 2 digits of the IBGE code = state
    year    = as.integer(SE %/% 100),          # SE is YYYYWW
    week    = as.integer(SE %% 100)
  ) |>
  arrange(geocode, SE)

rm(dengue_raw)
names(dengue_clean)

#' 
#' ## 2. Drop the provisional weeks and week 53
#' 
#' The last weeks are still being updated with late notifications, so their case
#' counts are too low.
#' 
## ----provisional-weeks------------------------------------------------------------------------------
last_se <- sort(unique(dengue_clean$SE), decreasing = TRUE)[N_PROVISIONAL_WEEKS + 1]

dengue_clean <- dengue_clean |> filter(SE <= last_se)

cat("Last week kept: SE", last_se, "\n")

#' 
#' Epidemiological week 53 only exists in some years (2014, 2020 and 2025). It is
#' dropped, as agreed with the professor, so that every year has exactly 52 weeks
#' for the weekly time series. It is dropped **before** the imputation, so the
#' climatology (same week of the earlier years) and the carried-forward values are
#' computed on 52-week years only.
#' 
#' Consequence: the cases of week 53 are lost, so the yearly totals of 2014, 2020
#' and 2025 cover 52 weeks instead of 53 (relevant for the cross-section, which
#' aggregates by year).
#' 
## ----drop-week-53-----------------------------------------------------------------------------------
week53 <- dengue_clean |> filter(week == 53)

cat("Week 53 rows dropped:", nrow(week53),
    "| years:", paste(sort(unique(week53$year)), collapse = ", "),
    "| cases dropped:", sum(week53$casos), "\n")

dengue_clean <- dengue_clean |> filter(week != 53)
rm(week53)

#' 
#' ## 3. Impossible climate values -> NA
#' 
#' Rules (see the sanity checks in `eda.Rmd`):
#' 
#' - temperature outside [-5, 45] °C -> NA;
#' - relative humidity outside [0, 100] % -> NA;
#' - if the record is internally inconsistent (min > mean or mean > max), the
#'   whole climate record of that row is set to NA.
#' 
#' These NAs are then imputed like the original ones.
#' 
## ----impossible-values------------------------------------------------------------------------------
n_na_before <- sum(is.na(dengue_clean[climate_vars]))

dengue_clean <- dengue_clean |>
  mutate(
    across(all_of(temp_vars),
           ~ if_else(between(.x, TEMP_RANGE[1], TEMP_RANGE[2]), .x, NA_real_)),
    across(all_of(humid_vars),
           ~ if_else(between(.x, HUMID_RANGE[1], HUMID_RANGE[2]), .x, NA_real_))
  )

bad_record <- with(
  dengue_clean,
  (tempmin > tempmed | tempmed > tempmax | umidmin > umidmed | umidmed > umidmax) %in% TRUE
)
dengue_clean[bad_record, climate_vars] <- NA

cat("Inconsistent records set to NA:", sum(bad_record), "\n")
cat("New climate NAs created:", sum(is.na(dengue_clean[climate_vars])) - n_na_before, "\n")

#' 
#' ## 4. Flag imputed rows
#' 
#' `climate_imputed = TRUE` for every row with at least one missing climate value.
#' It is used later to compare prediction errors on imputed vs observed rows.
#' 
## ----flag-------------------------------------------------------------------------------------------
dengue_clean <- dengue_clean |>
  mutate(climate_imputed = if_any(all_of(climate_vars), is.na))

dengue_clean |>
  summarise(share_imputed = mean(climate_imputed))

#' 
#' ## 5. Imputation (past information only)
#' 
#' Each step only fills what is still missing. Nothing uses information from the
#' future, so the same dataset is valid both for the cross-section and for the
#' forecast.
#' 
#' The grouped operations run on ~5,500 municipalities and ~295,000
#' municipality x week-of-year groups: `data.table` does them in seconds, where
#' `dplyr` takes several minutes.
#' 
## ----to-data-table----------------------------------------------------------------------------------
dt <- as.data.table(dengue_clean)
setorder(dt, geocode, SE)

#' 
#' ### Step 2 is computed first: climatology of the earlier years
#' 
#' For each municipality and week of the year, the mean of the **observed**
#' values in the same week of the **previous** years. It is computed before step 1
#' so that the values carried forward do not enter the climatology.
#' 
#' Inside a `geocode x week` group the rows are ordered by year, so
#' `shift(cumsum())` gives the sum over the earlier years only.
#' 
## ----climatology------------------------------------------------------------------------------------
past_mean <- function(x) {
  past_sum <- shift(cumsum(fcoalesce(x, 0)), fill = 0)
  past_n   <- shift(cumsum(!is.na(x)),       fill = 0)
  fifelse(past_n > 0, past_sum / past_n, NA_real_)
}

clim_vars <- paste0(climate_vars, "_clim")
dt[, (clim_vars) := lapply(.SD, past_mean), by = .(geocode, week), .SDcols = climate_vars]

#' 
#' ### Step 1: short gaps, last observation carried forward
#' 
#' Within each municipality, gaps of at most `MAX_GAP_WEEKS` weeks take the last
#' observed value.
#' 
## ----locf-------------------------------------------------------------------------------------------
dt[, (climate_vars) := lapply(.SD, na.locf, maxgap = MAX_GAP_WEEKS, na.rm = FALSE),
   by = geocode, .SDcols = climate_vars]

#' 
#' ### Step 2: climatology
#' 
## ----fill-climatology-------------------------------------------------------------------------------
for (v in climate_vars) {
  set(dt, j = v, value = fcoalesce(dt[[v]], dt[[paste0(v, "_clim")]]))
}
dt[, (clim_vars) := NULL]

#' 
#' ### Backups: state mean, then national mean, in the same week
#' 
#' Mainly for 2010 (no earlier year available) and for municipalities whose whole
#' week-of-year history is missing. Mean over the other municipalities in the same
#' week: contemporaneous, not future, information.
#' 
## ----fill-backups-----------------------------------------------------------------------------------
same_week_mean <- function(x) {
  m <- mean(x, na.rm = TRUE)
  fcoalesce(x, if (is.nan(m)) NA_real_ else m)
}

dt[, (climate_vars) := lapply(.SD, same_week_mean), by = .(uf_code, SE), .SDcols = climate_vars]
dt[, (climate_vars) := lapply(.SD, same_week_mean), by = SE,             .SDcols = climate_vars]

#' 
#' ### Climate receptivity (`receptivo`)
#' 
#' `receptivo` is a 0/1 dummy computed by InfoDengue from temperature (1 = climate
#' favourable to transmission). It has very few NAs (about 0.05% of rows), so a
#' simple past-only rule is enough:
#' 
#' - last observed value of the same municipality (no gap limit);
#' - if still missing (start of a series), majority value of the state in the same
#'   week, then of the country.
#' 
#' These rows are not added to `climate_imputed`, which refers to the six climate
#' variables.
#' 
## ----fill-receptivo---------------------------------------------------------------------------------
cat("receptivo NAs before:", sum(is.na(dt$receptivo)), "\n")

same_week_majority <- function(x) {
  m <- mean(x, na.rm = TRUE)
  fcoalesce(x, if (is.nan(m)) NA_integer_ else as.integer(round(m)))
}

dt[, receptivo := na.locf(receptivo, na.rm = FALSE), by = geocode]
dt[, receptivo := same_week_majority(receptivo), by = .(uf_code, SE)]
dt[, receptivo := same_week_majority(receptivo), by = SE]

dengue_clean <- as_tibble(dt)
rm(dt)

#' 
#' ## 6. Checks
#' 
## ----checks-----------------------------------------------------------------------------------------
# No missing values left in any column
na_left <- dengue_clean |> summarise(across(everything(), ~ sum(is.na(.x))))
na_left
stopifnot(all(na_left == 0))

# Climate values inside the plausible ranges
dengue_clean |>
  summarise(across(all_of(climate_vars), list(min = min, max = max))) |>
  pivot_longer(everything())

# One row per municipality-week
stopifnot(anyDuplicated(dengue_clean[c("geocode", "SE")]) == 0)

# No epidemiological week 53: every year has weeks 1 to 52 only
stopifnot(!any(dengue_clean$week == 53))

# receptivo is a 0/1 dummy
stopifnot(all(dengue_clean$receptivo %in% c(0L, 1L)))

# Size of the final dataset
cat("Rows:", nrow(dengue_clean),
    "| municipalities:", n_distinct(dengue_clean$geocode),
    "| weeks:", n_distinct(dengue_clean$SE),
    "| imputed climate rows:", sprintf("%.2f%%", 100 * mean(dengue_clean$climate_imputed)), "\n")

#' 
#' Imputation can break the min <= mean <= max order (each variable is filled on
#' its own). As agreed with the professor, this is only reported, not corrected:
#' it concerns about 0.9% of the rows, and it becomes minor once the climate is
#' aggregated to state or national level for the time series.
#' 
## ----consistency-after------------------------------------------------------------------------------
dengue_clean |>
  summarise(
    temp_inconsistent  = sum(tempmin > tempmed | tempmed > tempmax),
    humid_inconsistent = sum(umidmin > umidmed | umidmed > umidmax)
  )

#' 
#' ## Save
#' 
## ----save-------------------------------------------------------------------------------------------
saveRDS(dengue_clean, here("data", "processed", "dengue_clean.rds"))

