library(here)
library(tidyverse)

# ---- 1. Load the clean data ----
dengue_clean <- readRDS(here("data", "processed", "dengue_clean.rds"))

# ---- 2. Build the cross-section: one row per municipality and year ----
# Drop 2026 because it is an incomplete year
cs <- dengue_clean |>
  filter(year < 2026) |>
  group_by(geocode, municipio_nome, uf_code, year) |>
  summarise(
    cases    = sum(casos),
    pop      = median(pop),
    tempmin  = mean(tempmin),
    tempmed  = mean(tempmed),
    tempmax  = mean(tempmax),
    umidmin  = mean(umidmin),
    umidmed  = mean(umidmed),
    umidmax  = mean(umidmax),
    share_imputed = mean(climate_imputed),
    .groups = "drop"
  ) |>
  mutate(
    log_cases = log1p(cases),            # target (log(1 + cases))
    log_pop   = log(pop),
    uf        = factor(uf_code)
  )

dim(cs)
summary(cs$cases)

# ---- 3. Train / test split by year ----
# Train on the past, test on the most recent full year
train <- filter(cs, year <= 2024)
test  <- filter(cs, year == 2025)

# Make sure the test set has no state level unseen in training
test <- filter(test, uf %in% unique(train$uf))

mse <- function(y, pred) mean((y - pred)^2)

# ---- 4. Models ----
# Baseline 1: predict the training mean
pred_mean <- rep(mean(train$log_cases), nrow(test))

# Baseline 2: only population
m_pop <- lm(log_cases ~ log_pop, data = train)

# Model 3: population + climate
m_clim <- lm(log_cases ~ log_pop + tempmin + tempmed + tempmax +
               umidmin + umidmed + umidmax, data = train)

# Model 4: population + climate + state
m_full <- lm(log_cases ~ log_pop + tempmin + tempmed + tempmax +
               umidmin + umidmed + umidmax + uf, data = train)

# ---- 5. Compare the models on the test set ----
results <- tibble(
  model = c("Mean", "Population", "Pop + climate", "Pop + climate + state"),
  mse = c(
    mse(test$log_cases, pred_mean),
    mse(test$log_cases, predict(m_pop,  test)),
    mse(test$log_cases, predict(m_clim, test)),
    mse(test$log_cases, predict(m_full, test))
  )
) |>
  mutate(rmse = sqrt(mse))

print(results)

# ---- 6. Is the model worse where climate was imputed? ----
imputed_check <- test |>
  mutate(error2   = (log_cases - predict(m_full, test))^2,
         imputed  = share_imputed > 0.5) |>
  group_by(imputed) |>
  summarise(n = n(), mse = mean(error2))
print(imputed_check)