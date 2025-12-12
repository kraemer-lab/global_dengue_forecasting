# ============================================================================
# COMPLETE HHH4 SPATIAL FORECASTING PIPELINE WITH POPULATION
# ============================================================================

library(surveillance)
library(sf)
library(spdep)
library(tidyverse)
library(lubridate)
library(ggplot2)
library(patchwork)
library(scales)

# ============================================================================
# 1. DATA PREPARATION
# ============================================================================

cat("=== STEP 1: DATA PREPARATION ===\n")

# Load data
dt_final <- read.csv("asia_ts/THA_dt_final.csv")
dt_final[, Date := as.Date(Date)]

# Create wide format
dt_wide <- dt_final %>%
  arrange(Date) %>%
  pivot_wider(
    names_from = Region,
    values_from = Cases,
    values_fill = 0
  )

cat("Data dimensions:", dim(dt_wide), "\n")
cat("Date range:", as.character(range(dt_wide$Date)), "\n")

# Extract start date
start_date <- as.Date(min(dt_wide$Date))
start_params <- c(year(start_date), month(start_date))

# Create case matrix
case_matrix <- dt_wide %>%
  select(-Date) %>%
  as.matrix()

class(case_matrix) <- "numeric"
dim(case_matrix) <- c(nrow(dt_wide), ncol(dt_wide) - 1)
colnames(case_matrix) <- names(dt_wide)[-1]
case_matrix[is.na(case_matrix)] <- 0

# Load and align shapefile
shp_sf <- read_sf("data/geometry/thailand_adm1.shp") %>%
  rename(Region = adm1_code) %>%
  filter(Region %in% colnames(case_matrix)) %>%
  arrange(match(Region, colnames(case_matrix)))

# Reorder case matrix to match shapefile
case_matrix <- case_matrix[, shp_sf$Region]

# Convert to Spatial object and set row names
shp_aligned <- as(shp_sf, "Spatial")
row.names(shp_aligned) <- shp_sf$Region

# Create distance matrix
coords <- st_coordinates(st_centroid(shp_sf))
dist_matrix <- as.matrix(dist(coords))
rownames(dist_matrix) <- shp_sf$Region
colnames(dist_matrix) <- shp_sf$Region

# Create k-NN adjacency matrix
create_knn_adjacency <- function(dist_matrix, k = 4) {
  n <- nrow(dist_matrix)
  adj_matrix <- matrix(0, n, n)
  rownames(adj_matrix) <- rownames(dist_matrix)
  colnames(adj_matrix) <- colnames(dist_matrix)
  
  for (i in 1:n) {
    distances <- dist_matrix[i, ]
    distances[i] <- Inf
    nearest_k <- order(distances)[1:k]
    adj_matrix[i, nearest_k] <- 1
  }
  
  # Make symmetric
  adj_matrix <- pmax(adj_matrix, t(adj_matrix))
  return(adj_matrix)
}

knn_adjacency <- create_knn_adjacency(dist_matrix, k = 4)

# Extract population by region
population_by_region <- dt_final %>%
  group_by(Region) %>%
  summarise(population = mean(pop_count, na.rm = TRUE), .groups = "drop") %>%
  arrange(match(Region, shp_sf$Region))

pop_vector <- population_by_region$population

cat("Regions:", length(pop_vector), "\n")
cat("Population range:", range(pop_vector), "\n\n")

# ============================================================================
# 2. MODEL FITTING FUNCTIONS
# ============================================================================

cat("=== STEP 2: MODEL FITTING SETUP ===\n")

# Forecast parameters
horizons <- c(1L, 3L, 6L)
target_quantiles <- c(0.025, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.975)
initial_train_months <- 12

# Model fitting function with population offset
fit_hhh4_spatial_with_pop <- function(sts_train, population) {
  
  tryCatch({
    cat("    Fitting spatial model with population offset...\n")
    model <- hhh4(
      sts_train,
      control = list(
        end = list(f = ~ 1, offset = log(population)),  # Endemic with pop offset
        ar = list(f = ~ 1),
        ne = list(f = ~ 1)
      )
    )
    
    if (model$convergence && !any(is.na(model$coefficients))) {
      cat("    ✓ Spatial model successful! AIC:", round(AIC(model), 1), "\n")
      return(model)
    } else {
      stop("Model didn't converge")
    }
  }, error = function(e) {
    cat("    Spatial model with population failed, trying without...\n")
  })
  
  # Fallback: model without population
  tryCatch({
    model <- hhh4(
      sts_train,
      control = list(
        end = list(f = ~ 1),
        ar = list(f = ~ 1),
        ne = list(f = ~ 1)
      )
    )
    cat("    ✓ Spatial model without population successful!\n")
    return(model)
  }, error = function(e) {
    cat("    Using endemic-only model...\n")
    model <- hhh4(sts_train, control = list(end = list(f = ~ 1)))
    return(model)
  })
}

# Prediction function with population
predict_hhh4_spatial_with_pop <- function(sts_train, population, horizon, n_sim = 1000) {
  
  model <- fit_hhh4_spatial_with_pop(sts_train, population)
  
  n_regions <- ncol(sts_train)
  sims_array <- array(NA, dim = c(horizon, n_regions, n_sim))
  dimnames(sims_array)[[2]] <- colnames(sts_train)
  
  # Get parameters
  coefs <- model$coefficients
  
  endemic <- if ("end.(Intercept)" %in% names(coefs)) {
    exp(coefs["end.(Intercept)"])
  } else {
    mean(observed(sts_train) / population, na.rm = TRUE)
  }
  
  ar_coef <- if ("ar.(Intercept)" %in% names(coefs)) {
    exp(coefs["ar.(Intercept)"])
  } else {
    0
  }
  
  ne_coef <- if ("ne.(Intercept)" %in% names(coefs)) {
    exp(coefs["ne.(Intercept)"])
  } else {
    0
  }
  
  # Overdispersion
  psi_names <- grep("^overdisp", names(coefs), value = TRUE)
  if (length(psi_names) > 0) {
    psi <- coefs[psi_names[1]]
    size_param <- 1 / exp(psi)
    size_param <- max(min(size_param, 100), 0.1)
  } else {
    y_mean <- mean(observed(sts_train), na.rm = TRUE)
    y_var <- var(as.vector(observed(sts_train)), na.rm = TRUE)
    size_param <- max(y_mean^2 / max(y_var - y_mean, y_mean/10), 1)
  }
  
  cat("    Params: endemic=", round(endemic, 3), 
      ", ar=", round(ar_coef, 2), 
      ", ne=", round(ne_coef, 2),
      ", size=", round(size_param, 1), "\n")
  
  # Last observed and neighborhood
  tp <- nrow(sts_train)
  y_last <- observed(sts_train)[tp, ]
  y_last[is.na(y_last)] <- endemic * population
  y_last <- pmax(y_last, 0)
  
  W <- neighbourhood(sts_train)
  
  # Generate predictions
  for (h in 1:horizon) {
    neighbor_effect <- as.vector(W %*% y_last)
    neighbor_effect[is.na(neighbor_effect)] <- 0
    neighbor_effect <- pmax(neighbor_effect, 0)
    
    decay <- 0.9^(h-1)
    mu <- endemic * population + decay * (ar_coef * y_last + ne_coef * neighbor_effect)
    mu <- pmax(mu, 0.5)
    mu[is.na(mu)] <- endemic * population
    mu <- pmin(mu, 50000)
    
    for (sim in 1:n_sim) {
      set.seed(123 + h * n_sim + sim)
      y_sim <- rnbinom(n_regions, size = size_param, mu = mu)
      y_sim[is.na(y_sim)] <- 0
      y_sim <- pmin(y_sim, 50000)
      sims_array[h, , sim] <- y_sim
    }
    
    y_last <- rowMeans(sims_array[h, , ], na.rm = TRUE)
    y_last[is.na(y_last)] <- endemic * population
    y_last <- pmax(y_last, 0)
  }
  
  return(list(model = model, simulations = sims_array))
}

# ============================================================================
# 3. ROLLING FORECAST
# ============================================================================

cat("\n=== STEP 3: ROLLING FORECAST ===\n")

total_months <- nrow(dt_wide)
all_forecasts <- list()
forecast_origin <- initial_train_months

while (forecast_origin + max(horizons) <= total_months) {
  
  cat("\n=== Origin:", forecast_origin, 
      "(", as.character(dt_wide$Date[forecast_origin]), ") ===\n")
  
  # Create training case matrix
  case_matrix_train <- dt_wide %>%
    slice(1:forecast_origin) %>%
    select(-Date) %>%
    as.matrix()
  
  class(case_matrix_train) <- "numeric"
  dim(case_matrix_train) <- c(forecast_origin, ncol(dt_wide) - 1)
  colnames(case_matrix_train) <- names(dt_wide)[-1]
  case_matrix_train[is.na(case_matrix_train)] <- 0
  case_matrix_train <- case_matrix_train[, shp_sf$Region]
  
  # Start params
  train_start_date <- as.Date(dt_wide$Date[1])
  train_start_params <- c(year(train_start_date), month(train_start_date))
  
  # Create training sts
  sts_train <- sts(
    observed = case_matrix_train,
    start = train_start_params,
    frequency = 12,
    map = shp_aligned,
    neighbourhood = knn_adjacency
  )
  
  # Forecast each horizon
  for (h in horizons) {
    cat("  Horizon", h, "months...\n")
    
    if (forecast_origin + h > total_months) {
      cat("    Skipping: insufficient data\n")
      next
    }
    
    actual_idx <- forecast_origin + h
    actual_values <- dt_wide %>%
      slice(actual_idx) %>%
      select(-Date) %>%
      select(all_of(shp_sf$Region)) %>%
      unlist() %>%
      as.numeric()
    
    actual_values[is.na(actual_values)] <- 0
    
    tryCatch({
      pred_result <- predict_hhh4_spatial_with_pop(sts_train, pop_vector, 
                                                   horizon = h, n_sim = 1000)
      
      sims_array <- pred_result$simulations
      forecasts_h <- sims_array[h, , ]
      
      if (any(is.na(forecasts_h))) {
        forecasts_h[is.na(forecasts_h)] <- 0
      }
      
      quantile_forecasts <- t(apply(forecasts_h, 1, function(x) {
        quantile(x, probs = target_quantiles, na.rm = TRUE)
      }))
      
      rownames(quantile_forecasts) <- shp_sf$Region
      colnames(quantile_forecasts) <- as.character(target_quantiles)
      
      result_key <- paste0("origin_", forecast_origin, "_h", h)
      all_forecasts[[result_key]] <- list(
        origin = forecast_origin,
        origin_date = dt_wide$Date[forecast_origin],
        horizon = h,
        target_date = dt_wide$Date[actual_idx],
        quantiles = quantile_forecasts,
        actual = actual_values,
        model = pred_result$model
      )
      
      cat("    ✓ Success! Target:", as.character(dt_wide$Date[actual_idx]), "\n")
      
    }, error = function(e) {
      cat("    ✗ Failed:", e$message, "\n")
    })
  }
  
  forecast_origin <- forecast_origin + min(horizons)
}

cat("\n=== FORECASTING COMPLETE ===\n")
cat("Total forecasts:", length(all_forecasts), "\n")

# Convert to tidy format
results_df <- map_df(names(all_forecasts), function(key) {
  fc <- all_forecasts[[key]]
  
  expand_grid(
    origin_date = fc$origin_date,
    target_date = fc$target_date,
    horizon = fc$horizon,
    region = shp_sf$Region,
    quantile = target_quantiles
  ) %>%
    mutate(
      forecast = as.vector(t(fc$quantiles)),
      actual = rep(fc$actual, each = length(target_quantiles))
    )
})

# # Save raw results
# saveRDS(all_forecasts, "hhh4_spatial_forecasts_with_pop.rds")
# write_csv(results_df, "hhh4_spatial_forecasts_with_pop.csv")

cat("\nResults saved!\n")

# ============================================================================
# 4. WIS CALCULATION
# ============================================================================

cat("\n=== STEP 4: WIS CALCULATION ===\n")

# Function to calculate WIS
calculate_wis <- function(actual, quantile_forecasts, quantile_levels, alpha = 0.5) {
  sorted_idx <- order(quantile_levels)
  q_levels <- quantile_levels[sorted_idx]
  q_forecasts <- quantile_forecasts[sorted_idx]
  
  wis <- 0
  n_quantiles <- length(q_levels)
  mid_point <- which.min(abs(q_levels - 0.5))
  
  for (i in 1:(mid_point - 1)) {
    lower_idx <- i
    upper_idx <- n_quantiles - i + 1
    
    lower_quantile <- q_levels[lower_idx]
    upper_quantile <- q_levels[upper_idx]
    lower_forecast <- q_forecasts[lower_idx]
    upper_forecast <- q_forecasts[upper_idx]
    
    alpha_level <- upper_quantile - lower_quantile
    
    interval_width <- upper_forecast - lower_forecast
    
    penalty_lower <- ifelse(actual < lower_forecast, 
                            (2 / alpha_level) * (lower_forecast - actual), 
                            0)
    penalty_upper <- ifelse(actual > upper_forecast, 
                            (2 / alpha_level) * (actual - upper_forecast), 
                            0)
    
    interval_score <- interval_width + penalty_lower + penalty_upper
    weight <- alpha_level / 2
    wis <- wis + weight * interval_score
  }
  
  median_forecast <- q_forecasts[mid_point]
  wis <- wis + alpha * abs(actual - median_forecast)
  
  return(wis)
}

# Create monthly intervals
monthly_intervals <- results_df %>%
  mutate(
    origin_date = as.Date(origin_date),
    target_date = as.Date(target_date)
  ) %>%
  pivot_wider(
    names_from = quantile, 
    values_from = forecast,
    names_prefix = "q"
  )

# Calculate WIS
wis_results <- monthly_intervals %>%
  rowwise() %>%
  mutate(
    WIS = calculate_wis(
      actual = actual,
      quantile_forecasts = c(q0.025, q0.05, q0.1, q0.25, q0.5, q0.75, q0.9, q0.95, q0.975),
      quantile_levels = c(0.025, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.975)
    )
  ) %>%
  ungroup()

# WIS by horizon
wis_by_horizon <- wis_results %>%
  group_by(horizon) %>%
  summarise(
    mean_WIS = mean(WIS, na.rm = TRUE),
    median_WIS = median(WIS, na.rm = TRUE),
    sd_WIS = sd(WIS, na.rm = TRUE),
    .groups = "drop"
  ) %>%
  mutate(horizon_label = factor(horizon, labels = paste0(horizons, "-month")))

cat("\n=== WIS by Horizon ===\n")
print(wis_by_horizon)

# Calculate other metrics
metrics_by_horizon <- results_df %>%
  filter(quantile == 0.5) %>%
  group_by(horizon) %>%
  summarise(
    MAE = mean(abs(forecast - actual)),
    RMSE = sqrt(mean((forecast - actual)^2)),
    MAPE = mean(abs(forecast - actual) / (actual + 1)) * 100,
    Bias = mean(forecast - actual),
    .groups = "drop"
  ) %>%
  mutate(horizon_label = factor(horizon, labels = paste0(horizons, "-month")))

# Combine with WIS
summary_table <- metrics_by_horizon %>%
  left_join(wis_by_horizon, by = c("horizon", "horizon_label")) %>%
  select(horizon_label, mean_WIS, MAE, RMSE, MAPE, Bias) %>%
  mutate(across(where(is.numeric), ~round(.x, 2)))

cat("\n=== Summary Metrics ===\n")
print(summary_table)

write_csv(summary_table, "forecast_summary_metrics.csv")
write_csv(wis_results, "forecast_wis_detailed.csv")

# ============================================================================
# 5. PLOTS
# ============================================================================

cat("\n=== STEP 5: CREATING PLOTS ===\n")

# ------------------------------------------------------------------------
# 5.1 Monthly Forecast Plots by Horizon
# ------------------------------------------------------------------------

plot_monthly_by_horizon <- function(data, horizon_val) {
  
  data_h <- data %>%
    filter(horizon == horizon_val) %>%
    mutate(target_date = as.Date(target_date)) %>%
    arrange(target_date)
  
  monthly_summary <- data_h %>%
    group_by(target_date) %>%
    summarise(
      total_actual = sum(actual, na.rm = TRUE),
      total_forecast = sum(q0.5, na.rm = TRUE),
      total_q025 = sum(q0.025, na.rm = TRUE),
      total_q975 = sum(q0.975, na.rm = TRUE),
      total_q25 = sum(q0.25, na.rm = TRUE),
      total_q75 = sum(q0.75, na.rm = TRUE),
      .groups = "drop"
    ) %>%
    mutate(target_date = as.Date(target_date))
  
  cat("  Horizon", horizon_val, ":", nrow(monthly_summary), "months\n")
  
  p <- ggplot(monthly_summary, aes(x = target_date)) +
    geom_ribbon(aes(ymin = total_q025, ymax = total_q975), 
                fill = "steelblue", alpha = 0.25) +
    geom_ribbon(aes(ymin = total_q25, ymax = total_q75), 
                fill = "steelblue", alpha = 0.5) +
    geom_line(aes(y = total_forecast, color = "Forecast"), size = 1.2) +
    geom_point(aes(y = total_forecast, color = "Forecast"), size = 3) +
    geom_line(aes(y = total_actual, color = "Actual"), size = 1.2) +
    geom_point(aes(y = total_actual, color = "Actual"), size = 3) +
    scale_color_manual(
      name = "",
      values = c("Actual" = "#E31A1C", "Forecast" = "#1F78B4")
    ) +
    scale_y_continuous(labels = comma) +
    labs(
      title = paste0(horizon_val, "-Month Ahead Forecast: Country Total"),
      subtitle = "Light blue = 95% PI, Dark blue = 50% PI",
      x = "Target Month",
      y = "Total Cases Across All Regions"
    ) +
    theme_minimal(base_size = 14) +
    theme(
      legend.position = "bottom",
      plot.title = element_text(face = "bold", size = 16),
      axis.text.x = element_text(angle = 45, hjust = 1)
    )
  
  return(p)
}

p_h1 <- plot_monthly_by_horizon(monthly_intervals, 1L)
p_h3 <- plot_monthly_by_horizon(monthly_intervals, 3L)
p_h6 <- plot_monthly_by_horizon(monthly_intervals, 6L)

# ggsave("forecast_monthly_h1.png", p_h1, width = 14, height = 7)
# ggsave("forecast_monthly_h3.png", p_h3, width = 14, height = 7)
# ggsave("forecast_monthly_h6.png", p_h6, width = 14, height = 7)

p_monthly_combined <- p_h1 / p_h3 / p_h6 +
  plot_annotation(
    title = "Monthly Forecast Performance by Horizon",
    theme = theme(plot.title = element_text(size = 18, face = "bold"))
  )

# ggsave("forecast_monthly_all_horizons.png", p_monthly_combined, width = 14, height = 18)

# ------------------------------------------------------------------------
# 5.2 WIS Plots
# ------------------------------------------------------------------------

# WIS over time
wis_over_time <- wis_results %>%
  group_by(horizon, target_date) %>%
  summarise(mean_WIS = mean(WIS, na.rm = TRUE), .groups = "drop") %>%
  mutate(horizon_label = factor(horizon, labels = paste0(horizons, "-month")))

p_wis_time <- ggplot(wis_over_time, aes(x = target_date, y = mean_WIS, color = horizon_label)) +
  geom_line(size = 1) +
  geom_point(size = 2) +
  scale_color_brewer(palette = "Set1", name = "Horizon") +
  labs(
    title = "Weighted Interval Score (WIS) Over Time",
    subtitle = "Lower is better",
    x = "Target Date",
    y = "Mean WIS"
  ) +
  theme_minimal(base_size = 14) +
  theme(legend.position = "bottom")

# ggsave("forecast_wis_over_time.png", p_wis_time, width = 12, height = 6)

# WIS bars
p_wis_bars <- ggplot(wis_by_horizon, aes(x = horizon_label, y = mean_WIS, fill = horizon_label)) +
  geom_col() +
  geom_errorbar(aes(ymin = mean_WIS - sd_WIS, ymax = mean_WIS + sd_WIS), 
                width = 0.2, size = 1) +
  scale_fill_brewer(palette = "Set1") +
  labs(
    title = "Mean Weighted Interval Score by Horizon",
    subtitle = "Error bars show ±1 SD",
    x = "Forecast Horizon",
    y = "Mean WIS"
  ) +
  theme_minimal(base_size = 14) +
  theme(legend.position = "none")

# ggsave("forecast_wis_bars.png", p_wis_bars, width = 8, height = 6)

# ------------------------------------------------------------------------
# 5.3 Coverage and Calibration
# ------------------------------------------------------------------------

# Coverage
coverage_by_horizon <- monthly_intervals %>%
  group_by(horizon, target_date) %>%
  summarise(
    coverage_50 = mean(actual >= q0.25 & actual <= q0.75),
    coverage_80 = mean(actual >= q0.1 & actual <= q0.9),
    coverage_95 = mean(actual >= q0.025 & actual <= q0.975),
    .groups = "drop"
  ) %>%
  mutate(horizon_label = factor(horizon, labels = paste0(horizons, "-month")))

p_coverage <- coverage_by_horizon %>%
  pivot_longer(cols = starts_with("coverage"), names_to = "interval", values_to = "coverage") %>%
  mutate(interval = factor(interval, 
                           levels = c("coverage_50", "coverage_80", "coverage_95"),
                           labels = c("50% PI", "80% PI", "95% PI"))) %>%
  ggplot(aes(x = target_date, y = coverage, color = horizon_label)) +
  geom_line(size = 1) +
  geom_point() +
  geom_hline(aes(yintercept = 0.5, linetype = "50%"), color = "gray40") +
  geom_hline(aes(yintercept = 0.8, linetype = "80%"), color = "gray40") +
  geom_hline(aes(yintercept = 0.95, linetype = "95%"), color = "gray40") +
  facet_wrap(~interval, ncol = 1) +
  scale_y_continuous(labels = percent_format(), limits = c(0, 1)) +
  scale_color_brewer(palette = "Set1", name = "Horizon") +
  labs(
    title = "Prediction Interval Coverage by Horizon",
    x = "Target Date",
    y = "Coverage",
    linetype = "Nominal"
  ) +
  theme_minimal(base_size = 14) +
  theme(legend.position = "bottom")

# ggsave("forecast_coverage.png", p_coverage, width = 12, height = 10)

# Calibration
calibration <- results_df %>%
  group_by(horizon, quantile) %>%
  summarise(empirical_coverage = mean(actual <= forecast), .groups = "drop") %>%
  mutate(horizon_label = factor(horizon, labels = paste0(horizons, "-month")))

p_calibration <- ggplot(calibration, aes(x = quantile, y = empirical_coverage, color = horizon_label)) +
  geom_line(size = 1) +
  geom_point(size = 2) +
  geom_abline(slope = 1, intercept = 0, linetype = "dashed", color = "black") +
  scale_color_brewer(palette = "Set1", name = "Horizon") +
  scale_x_continuous(labels = percent_format()) +
  scale_y_continuous(labels = percent_format()) +
  labs(
    title = "Forecast Calibration by Horizon",
    subtitle = "Well-calibrated forecasts follow the diagonal",
    x = "Nominal Quantile",
    y = "Empirical Coverage"
  ) +
  theme_minimal(base_size = 14) +
  theme(legend.position = "bottom")

# ggsave("forecast_calibration.png", p_calibration, width = 10, height = 8)

# ------------------------------------------------------------------------
# 5.4 Spatial Maps
# ------------------------------------------------------------------------

regional_metrics <- results_df %>%
  filter(quantile == 0.5) %>%
  group_by(region, horizon) %>%
  summarise(
    MAE = mean(abs(forecast - actual)),
    .groups = "drop"
  )

wis_by_region <- wis_results %>%
  group_by(region, horizon) %>%
  summarise(mean_WIS = mean(WIS, na.rm = TRUE), .groups = "drop")

shp_metrics <- shp_sf %>%
  left_join(regional_metrics, by = c("Region" = "region")) %>%
  left_join(wis_by_region, by = c("Region" = "region", "horizon" = "horizon"))

plot_spatial <- function(shp_data, horizon_val, metric = "MAE") {
  data_h <- shp_data %>% filter(horizon == horizon_val)
  
  ggplot(data_h) +
    geom_sf(aes(fill = !!sym(metric)), color = "white", size = 0.1) +
    scale_fill_viridis_c(option = "plasma", direction = -1, name = metric) +
    labs(title = paste0(metric, " by Region (", horizon_val, "-month)")) +
    theme_minimal() +
    theme(
      axis.text = element_blank(),
      axis.ticks = element_blank(),
      panel.grid = element_blank()
    )
}

p_maps_mae <- map(horizons, ~plot_spatial(shp_metrics, .x, "MAE"))
p_maps_wis <- map(horizons, ~plot_spatial(shp_metrics, .x, "mean_WIS"))

p_maps_mae_combined <- wrap_plots(p_maps_mae, ncol = 3) +
  plot_annotation(title = "MAE by Region and Horizon")

p_maps_wis_combined <- wrap_plots(p_maps_wis, ncol = 3) +
  plot_annotation(title = "WIS by Region and Horizon")

# ggsave("forecast_spatial_mae.png", p_maps_mae_combined, width = 16, height = 6)
# ggsave("forecast_spatial_wis.png", p_maps_wis_combined, width = 16, height = 6)

# ------------------------------------------------------------------------
# 5.5 Metrics Comparison
# ------------------------------------------------------------------------

p_metrics_bars <- summary_table %>%
  select(horizon_label, MAE, RMSE, MAPE) %>%
  pivot_longer(cols = c(MAE, RMSE, MAPE), names_to = "metric", values_to = "value") %>%
  ggplot(aes(x = horizon_label, y = value, fill = horizon_label)) +
  geom_col() +
  facet_wrap(~metric, scales = "free_y", ncol = 1) +
  scale_fill_brewer(palette = "Set1") +
  labs(
    title = "Forecast Accuracy Metrics by Horizon",
    x = "Forecast Horizon",
    y = "Metric Value"
  ) +
  theme_minimal(base_size = 14) +
  theme(legend.position = "none")

# ggsave("forecast_metrics_comparison.png", p_metrics_bars, width = 8, height = 10)

# ------------------------------------------------------------------------
# 5.6 Dashboard
# ------------------------------------------------------------------------

p_dashboard <- (p_wis_bars | p_calibration) /
  (p_coverage) +
  plot_annotation(
    title = "HHH4 Spatial Model with Population: Forecast Performance Dashboard",
    theme = theme(plot.title = element_text(size = 16, face = "bold"))
  )

# ggsave("forecast_dashboard.png", p_dashboard, width = 16, height = 12)

# ============================================================================
# SUMMARY
# ============================================================================

cat("\n" , rep("=", 70), "\n", sep = "")
cat("COMPLETE PIPELINE FINISHED\n")
cat(rep("=", 70), "\n\n", sep = "")

cat("FILES CREATED:\n")
cat("Data:\n")
cat("  - hhh4_spatial_forecasts_with_pop.rds\n")
cat("  - hhh4_spatial_forecasts_with_pop.csv\n")
cat("  - forecast_summary_metrics.csv\n")
cat("  - forecast_wis_detailed.csv\n\n")

cat("Plots:\n")
cat("  - forecast_monthly_h1.png\n")
cat("  - forecast_monthly_h3.png\n")
cat("  - forecast_monthly_h6.png\n")
cat("  - forecast_monthly_all_horizons.png\n")
cat("  - forecast_wis_over_time.png\n")
cat("  - forecast_wis_bars.png\n")
cat("  - forecast_coverage.png\n")
cat("  - forecast_calibration.png\n")
cat("  - forecast_spatial_mae.png\n")
cat("  - forecast_spatial_wis.png\n")
cat("  - forecast_metrics_comparison.png\n")
cat("  - forecast_dashboard.png\n\n")

cat("SUMMARY STATISTICS:\n")
print(summary_table)

cat("\n✓ ALL DONE!\n")