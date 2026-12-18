#' ---
#' title: "04a - Time series: building the weekly series"
#' author: "Predictive Methods group"
#' date: "`r Sys.Date()`"
#' output:
#'   html_document:
#'     toc: true
#' ---
#' 
#' Phase 1 of the time series roadmap. This notebook goes from the municipality-week
#' dataset `dengue_clean` to the weekly series we forecast, saved as
#' `data/processed/ts_series.rds`.
#' 
#' - **Every candidate series** is built and saved: Brazil, the 5 macro-regions and
#'   a few large cities. The choice of the 3 to 4 areas we model is made from the
#'   table in section 5 and applied later with a `filter()`, so changing our mind
#'   does not require rebuilding the file.
#' - The file stores the building blocks (raw weekly cases, population, climate),
#'   the **target** `y = log(1 + casos)` and the **in-sample / out-of-sample** flag
#'   `sample` (section 6). Climate lags depend on the forecast horizon and are
#'   computed in the model notebooks.
#' 
#' The script version is regenerated with:
#' 
#' ```r
#' knitr::purl("analysis/04a_ts_series.Rmd", output = "R/04a_ts_series.R", documentation = 2)
#' ```
#' 
## ----setup, message = FALSE, warning = FALSE------------------------------------------------------------
library(tidyverse)
library(here)

#' 
#' ## 1. Data and checks
#' 
## ----import---------------------------------------------------------------------------------------------
dengue_clean <- readRDS(here("data", "processed", "dengue_clean.rds"))

# Stops if the cleaned data are an old version (week 53 was dropped on 2026-12-18)
stopifnot(!any(dengue_clean$week == 53))

climate_vars <- c("tempmin", "tempmed", "tempmax", "umidmin", "umidmed", "umidmax")

cat("Rows:", nrow(dengue_clean),
    "| municipalities:", n_distinct(dengue_clean$geocode),
    "| weeks:", n_distinct(dengue_clean$SE),
    "| SE", min(dengue_clean$SE), "to", max(dengue_clean$SE), "\n")

#' 
#' ## 2. Candidate areas
#' 
#' **Macro-regions** come from the first digit of the IBGE code (`geocode`).
#' National = sum of the 5 regions.
#' 
#' **Large cities**: the five proposed in the roadmap, plus Fortaleza and Manaus so
#' that the Northeast and the equatorial North also have a candidate city.
#' 
## ----areas----------------------------------------------------------------------------------------------
region_names <- c(
  "1" = "North", "2" = "Northeast", "3" = "Southeast",
  "4" = "South", "5" = "Centre-West"
)

city_codes <- c(
  "Sao Paulo"      = 3550308,
  "Rio de Janeiro" = 3304557,
  "Belo Horizonte" = 3106200,
  "Brasilia"       = 5300108,
  "Goiania"        = 5208707,
  "Fortaleza"      = 2304400,
  "Manaus"         = 1302603
)

# Every city code must exist in the data
stopifnot(all(city_codes %in% dengue_clean$geocode))

dengue_clean |>
  filter(geocode %in% city_codes) |>
  distinct(geocode, municipio_nome)

dengue_clean <- dengue_clean |>
  mutate(region = unname(region_names[as.character(geocode %/% 1000000)]))

stopifnot(!anyNA(dengue_clean$region))

#' 
#' ## 3. Building the series
#' 
#' For each area and week:
#' 
#' - `casos` and `pop`: sum over the municipalities of the area;
#' - climate: **population-weighted mean** over the municipalities, so that the
#'   climate reflects where people (and cases) are;
#' - `share_receptive`: population share of the area where the climate is
#'   favourable to transmission that week (`receptivo` = 1). For a city it is the
#'   original 0/1 dummy;
#' - `share_imputed`: population share of the area whose climate was imputed that
#'   week (from the `climate_imputed` flag of the cleaning);
#' - `n_municipalities`: number of municipalities in the sum.
#' 
#' The climate is computed **before** `pop` is replaced by its sum inside
#' `summarise()`, otherwise the weights would be the area total.
#' 
## ----aggregation-function-------------------------------------------------------------------------------
aggregate_series <- function(df) {
  df |>
    summarise(
      date             = min(as.Date(data_iniSE)),
      across(all_of(climate_vars), ~ weighted.mean(.x, w = pop)),
      share_receptive  = weighted.mean(receptivo, w = pop),
      share_imputed    = weighted.mean(climate_imputed, w = pop),
      n_municipalities = n(),
      casos            = sum(casos),
      pop              = sum(pop),
      .groups = "drop"
    )
}

#' 
## ----build-series---------------------------------------------------------------------------------------
national <- dengue_clean |>
  group_by(SE) |>
  aggregate_series() |>
  mutate(series = "Brazil", level = "national")

regions <- dengue_clean |>
  group_by(series = region, SE) |>
  aggregate_series() |>
  mutate(level = "region")

cities <- dengue_clean |>
  filter(geocode %in% city_codes) |>
  mutate(series = names(city_codes)[match(geocode, city_codes)]) |>
  group_by(series, SE) |>
  aggregate_series() |>
  mutate(level = "city")

series_order <- c("Brazil", region_names, names(city_codes))

ts_series <- bind_rows(national, regions, cities) |>
  mutate(
    series = factor(series, levels = series_order),
    level  = factor(level, levels = c("national", "region", "city")),
    year   = as.integer(SE %/% 100),
    week   = as.integer(SE %% 100)
  ) |>
  select(series, level, SE, date, year, week, casos, pop,
         all_of(climate_vars), share_receptive, share_imputed, n_municipalities) |>
  arrange(series, SE)

rm(national, regions, cities)
glimpse(ts_series)

#' 
#' ## 4. Checks
#' 
## ----checks---------------------------------------------------------------------------------------------
n_weeks <- n_distinct(dengue_clean$SE)

# Every series has every week, once
weeks_per_series <- ts_series |> count(series)
weeks_per_series
stopifnot(all(weeks_per_series$n == n_weeks))
stopifnot(anyDuplicated(ts_series[c("series", "SE")]) == 0)

# No missing values
stopifnot(!anyNA(ts_series))

# National = sum of the 5 regions, every week
check_sum <- ts_series |>
  filter(level == "region") |>
  group_by(SE) |>
  summarise(casos_regions = sum(casos), pop_regions = sum(pop), .groups = "drop") |>
  inner_join(ts_series |> filter(series == "Brazil") |> select(SE, casos, pop), by = "SE")

stopifnot(nrow(check_sum) == n_weeks,
          all(check_sum$casos_regions == check_sum$casos),
          all(check_sum$pop_regions == check_sum$pop))

# One start date per week, 7 days apart
stopifnot(all(diff(sort(unique(ts_series$date))) %in% c(7, 14)))  # 14 where week 53 was dropped

# Zero weeks in the national series (none expected)
cat("National weeks with 0 cases:", sum(ts_series$casos[ts_series$series == "Brazil"] == 0), "\n")

#' 
#' ## 5. Choosing the areas
#' 
#' The roadmap asks for 3 to 4 areas with **many cases**, **little imputed climate**
#' and **different climate types**. The table gives, for every candidate:
#' 
#' - total and median weekly cases, share of weeks with 0 cases and with fewer
#'   than 10 cases (how smooth the series is);
#' - mean and maximum share of imputed climate;
#' - mean temperature and humidity, and the share of weeks with receptive climate
#'   (climate type);
#' - seasonal amplitude: ratio between the highest and the lowest mean
#'   `log(1 + cases)` by week of the year, as a rough measure of how strong the
#'   season is (equatorial areas are expected to have a weaker season).
#' 
## ----candidate-table------------------------------------------------------------------------------------
seasonal_amplitude <- ts_series |>
  group_by(series, week) |>
  summarise(m = mean(log1p(casos)), .groups = "drop") |>
  group_by(series) |>
  summarise(season_amplitude = max(m) - min(m), .groups = "drop")

candidate_table <- ts_series |>
  group_by(series, level) |>
  summarise(
    total_cases     = sum(casos),
    median_weekly   = median(casos),
    pct_zero_weeks  = 100 * mean(casos == 0),
    pct_under_10    = 100 * mean(casos < 10),
    pct_imputed     = 100 * mean(share_imputed),
    max_pct_imputed = 100 * max(share_imputed),
    mean_temp       = mean(tempmed),
    mean_humid      = mean(umidmed),
    pct_receptive   = 100 * mean(share_receptive),
    pop_last        = last(pop),
    .groups = "drop"
  ) |>
  left_join(seasonal_amplitude, by = "series")

candidate_table |>
  knitr::kable(digits = 1, format.args = list(big.mark = ","),
               caption = "Candidate series, SE 201001 to 202638")

#' 
#' Note: `season_amplitude` is a difference of log means, so a value of 2 means the
#' typical peak week has about exp(2) = 7 times more cases than the typical low week.
#' 
#' ### Time plots
#' 
## ----plot-series, fig.width = 10, fig.height = 9--------------------------------------------------------
ts_series |>
  ggplot(aes(date, log1p(casos))) +
  geom_line(linewidth = 0.3) +
  facet_wrap(~ series, ncol = 3) +
  labs(x = NULL, y = "log(1 + weekly cases)",
       title = "Weekly dengue cases by candidate series")

#' 
#' ### Average season
#' 
#' Mean `log(1 + cases)` by week of the year, centred on each series' own mean so
#' that the shapes of the seasons can be compared.
#' 
## ----plot-season, fig.width = 10, fig.height = 5--------------------------------------------------------
ts_series |>
  group_by(series, level, week) |>
  summarise(m = mean(log1p(casos)), .groups = "drop") |>
  group_by(series) |>
  mutate(m = m - mean(m)) |>
  ggplot(aes(week, m, colour = series)) +
  geom_line() +
  facet_wrap(~ level) +
  labs(x = "Epidemiological week", y = "Centred mean log(1 + cases)",
       colour = NULL, title = "Average seasonal profile")

#' 
#' ### Imputed climate over time
#' 
## ----plot-imputed, fig.width = 10, fig.height = 5-------------------------------------------------------
ts_series |>
  ggplot(aes(date, 100 * share_imputed)) +
  geom_line(linewidth = 0.3) +
  facet_wrap(~ series, ncol = 4) +
  labs(x = NULL, y = "% of population with imputed climate")

#' 
#' ### Decision: prediction aims and series (2026-12-18)
#' 
#' **Prediction aim.** Given the cases (and possibly the climate) observed up to
#' week t, forecast the number of dengue cases in Brazil in weeks **t + 1, t + 2
#' and t + 4**. Several horizons because at h = 1 persistence dominates and the
#' models are hard to tell apart, while an early-warning use needs a few weeks of
#' lead time. If climate is used, only lags j >= h are allowed.
#' 
#' **Main series: Brazil (national).** It carries the full analysis: diagnostics,
#' choice of the complex model, iterations. It is the smoothest series (median
#' about 20,000 cases per week, no zero week). Climate is the population-weighted
#' mean of the municipalities, i.e. the climate where people, and cases, are; its
#' limit is that it averages equatorial and subtropical seasons.
#' 
#' **Robustness series: three large cities**, only to give another perspective,
#' at a less aggregated level where the local climate is meaningful:
#' 
#' | City | Why |
#' |---|---|
#' | Sao Paulo | subtropical, largest city, most cases (2.2 million in total) |
#' | Belo Horizonte | strongest season among the cities (amplitude 2.5), receptive climate in 69% of the weeks: best chance for a climate effect |
#' | Fortaleza | tropical Northeast, a climate different from the other two |
#' 
#' All three have no zero week and about 2% imputed climate. Manaus (equatorial,
#' weak season, median 67 cases per week) is kept in the file as a possible fourth
#' contrast; Rio de Janeiro is left out (2.3% of weeks under 10 cases).
#' 
#' **Same predictors and evaluation on every series**: the ARIMA baseline and one
#' complex model chosen from the diagnostics on Brazil, with orders and parameters
#' estimated on each series; same rolling-origin folds, horizons and metrics
#' (RMSE, MAE, MASE). The cities get the key diagnostic tests but no iteration: if
#' their tests point to a different model, that is reported as a finding, not
#' acted on.
#' 
## ----selected-series------------------------------------------------------------------------------------
series_main       <- "Brazil"
series_robustness <- c("Sao Paulo", "Belo Horizonte", "Fortaleza")

#' 
#' ## 6. Target and in-sample / out-of-sample split
#' 
#' ### Target
#' 
#' The target is $y_t = \log(1 + casos_t)$ for every series. The reasons (variance
#' stabilisation, InfoDengue population with a single break in 2023) are in
#' `04b_ts_target.Rmd`, section 6. It is stored here so that every later notebook
#' uses the same definition.
#' 
#' ### Split (decision of 2026-12-18)
#' 
#' - **In-sample: SE 201001 to 202526.** Used to estimate the models; the
#'   rolling-origin cross-validation of Phase 3 (choice of orders, comparison of the
#'   models) happens **inside** it. 2010 is kept: for models on cases only, more
#'   years mean better estimates (the 2010 problem concerns imputed climate only;
#'   to revisit if the complex model uses climate). The 2024 record epidemic is
#'   in-sample, so the models see it while learning.
#' - **Out-of-sample: SE 202527 to 202638** (July 2025 to September 2026, about 64
#'   weeks). It holds one full season, the 2026 peak, and starts after the 2025
#'   season instead of cutting it in half. It is used **only once, at the end**, for
#'   the final evaluation: looking at it earlier to choose the models would make it
#'   no longer a real test.
#' - Alternative scenario for Phase 5, not the main split: 2024 out-of-sample
#'   ("can the models forecast the record epidemic?").
#' 
## ----target-split---------------------------------------------------------------------------------------
IN_SAMPLE_END <- 202526   # last week of the in-sample period

ts_series <- ts_series |>
  mutate(
    y      = log1p(casos),
    sample = factor(if_else(SE <= IN_SAMPLE_END, "in-sample", "out-of-sample"),
                    levels = c("in-sample", "out-of-sample"))
  ) |>
  relocate(y, sample, .after = casos)

stopifnot(!anyNA(ts_series$y), !anyNA(ts_series$sample))

ts_series |>
  filter(series == "Brazil") |>
  group_by(sample) |>
  summarise(first_SE = min(SE), last_SE = max(SE), weeks = n(), .groups = "drop")

#' 
#' ## 7. Save
#' 
## ----save-----------------------------------------------------------------------------------------------
saveRDS(ts_series, here("data", "processed", "ts_series.rds"))

