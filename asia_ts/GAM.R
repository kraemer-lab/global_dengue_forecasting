library(mgcv)
library(tidyverse)
library(sf)

# Load and prepare data
dt_final <- read.csv("asia_ts/Thailand/THA_dt_final.csv")
shp_sf <- read_sf("data/geometry/thailand_adm1.shp")

coords <- st_coordinates(st_centroid(shp_sf))
coords <- coords %>%
  as.data.frame() %>%
  mutate(Region = shp_sf$adm1_code) %>%
  rename(Longitude = X, Latitude = Y)

dt_final <- dt_final %>%
  left_join(coords, by = "Region") %>%
  mutate(
    Date = as.Date(Date),
    Year = lubridate::year(Date),
    Month = lubridate::month(Date),
    Region = as.factor(Region)
  ) %>%
  arrange(Date) %>%
  group_by(Date) %>%
  mutate(t_idx = cur_group_id()) %>%
  ungroup()


dt_final <- dt_final %>%
  arrange(Region, Date) %>%
  group_by(Region) %>%
  mutate(
    Cases_lag1 = lag(Cases, 1),
    Cases_lag2 = lag(Cases, 2),
    Cases_lag3 = lag(Cases, 3),
    log_cases_lag1 = log(Cases_lag1 + 1),
    log_cases_lag2 = log(Cases_lag2 + 1),
    log_cases_lag3 = log(Cases_lag3 + 1)
  ) %>%
  ungroup()

dt_final <- dt_final %>%
  mutate(covid_period = ifelse(Date >= as.Date("2020-03-01"), 1, 0))



# Initialize storage
all_forecasts <- list()

# Define forecast origins (last day of each month)
start_date <- as.Date("2017-01-01")
end_date <- max(dt_final$Date)
forecast_origins <- seq(start_date, end_date, by = "month")
forecast_origins <- ceiling_date(forecast_origins, "month") - days(1)

# Define horizons
horizons <- c(1, 3, 6)

# Sequential forecasting loop
for (i in seq_along(forecast_origins)) {
  
  forecast_origin <- forecast_origins[i]
  cat("\nForecast origin:", as.character(forecast_origin), "\n")
  
  # Training data
  dt_train <- dt_final %>%
    filter(Date < forecast_origin) %>%
    group_by(Year) %>%
    mutate(
      year_total = sum(Cases),
      is_outbreak = year_total > 70000  # Threshold for outbreak
    ) %>%
    ungroup() %>%
    mutate(
      weight = ifelse(is_outbreak, 0.3, 1.0)  # Downweight outbreak years
    )
  
  
  if (nrow(dt_train) < 100) {
    cat("  Insufficient training data, skipping...\n")
    next
  }
  
  # Adaptive k values
  # n_time_points <- n_distinct(dt_train$t_idx)
  n_months <- n_distinct(dt_train$Month)
  # k_t_idx <- max(3, min(15, floor(n_time_points / 4)))
  k_month <- max(3, min(12, n_months))
  
  n_time_points <- n_distinct(dt_train$t_idx)
  k_t_idx <- max(3, min(8, floor(n_time_points / 8)))
  
  cat("  Training data: n =", nrow(dt_train), 
      ", k_t_idx =", k_t_idx, ", k_month =", k_month, "\n")
  
  # Fit GAM with Negative Binomial family
  gam_model <- tryCatch({
    gam(Cases ~
          # s(t_idx, k = k_t_idx) + 
           s(log_cases_lag1, k = 5) +
           # s(log_cases_lag2, k = 5) +
           # s(log_cases_lag3, k = 5) +
          s(Month, bs = "cc", k = k_month) + 
          # covid_period +  # Step change for COVID period
          s(Longitude, Latitude, bs = "gp", k = 50) + 
          offset(log(pop_count)),
        data = dt_train,
        method = "REML",
          weights = weight, 
        select = TRUE,
        family = nb())
  }, error = function(e) {
    cat("  Error fitting model:", e$message, "\n")
    return(NULL)
  })
  
  if (is.null(gam_model)) next
  
  # Get theta parameter
  theta <- gam_model$family$getTheta(TRUE)
  
  # Generate forecasts for each horizon
  for (h in horizons) {
    
    target_date <- forecast_origin %m+% months(h)
    if (target_date > max(dt_final$Date)) next
    
    dt_pred <- dt_final %>%
      filter(Date == target_date)
    
    if (nrow(dt_pred) == 0) next
    
    # Make predictions on response scale (counts)
    preds_response <- predict(gam_model, newdata = dt_pred, se.fit = TRUE, type = "response")
    preds_link <- predict(gam_model, newdata = dt_pred, se.fit = TRUE, type = "link")
    
    # Define quantiles
    quantiles <- c(0.025, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.975)
    
    # Generate NB quantiles directly for each region
    quantile_forecasts_cases <- sapply(1:length(preds_response$fit), function(i) {
      mu <- preds_response$fit[i]
      # Use negative binomial quantile function
      sapply(quantiles, function(q) {
        qnbinom(q, mu = mu, size = theta)
      })
    })
    
    # Transpose to get regions as rows, quantiles as columns
    quantile_forecasts_cases <- t(quantile_forecasts_cases)
    
    # Ensure non-negative
    quantile_forecasts_cases <- pmax(quantile_forecasts_cases, 0)
    
    # Create log versions
    quantile_forecasts_log <- log(quantile_forecasts_cases + 1)
    
    # Create forecast data frame
    df_forecast <- dt_pred %>%
      dplyr::select(Region, Date, Cases, pop_count, Longitude, Latitude) %>%
      mutate(
        forecast_origin = forecast_origin,
        target_date = Date,
        horizon = h,
        observed_cases = Cases,
        observed_log_cases = log(Cases + 1)
      )
    
    # Add quantile forecasts
    for (j in seq_along(quantiles)) {
      q_name_log <- paste0("q", sprintf("%.3f", quantiles[j]), "_log")
      q_name_cases <- paste0("q", sprintf("%.3f", quantiles[j]), "_cases")
      df_forecast[[q_name_log]] <- quantile_forecasts_log[, j]
      df_forecast[[q_name_cases]] <- quantile_forecasts_cases[, j]
    }
    
    all_forecasts[[length(all_forecasts) + 1]] <- df_forecast
    
    cat("  Horizon", h, "months: target_date =", as.character(target_date), 
        ", n_regions =", nrow(df_forecast), "\n")
  }
}

# ========== COMBINE RESULTS ==========
df_forecasts <- bind_rows(all_forecasts)

cat("\nTotal forecasts generated:", nrow(df_forecasts), "\n")
cat("Forecast origins:", n_distinct(df_forecasts$forecast_origin), "\n")
cat("Horizons:", paste(sort(unique(df_forecasts$horizon)), collapse = ", "), "\n")

# Check prediction scale by horizon
cat("\nPrediction check by horizon:\n")
df_forecasts %>%
  group_by(horizon) %>%
  summarise(
    total_observed = sum(observed_cases),
    total_predicted = sum(q0.500_cases),
    ratio = total_predicted / total_observed
  ) %>%
  print()

# Overall check
cat("\nOverall prediction check:\n")
df_forecasts %>%
  summarise(
    total_observed = sum(observed_cases),
    total_predicted = sum(q0.500_cases),
    mean_observed = mean(observed_cases),
    mean_predicted = mean(q0.500_cases)
  ) %>%
  print()

# ========== CALCULATE WIS ==========
calculate_wis <- function(observed, quantile_forecasts, quantile_levels) {
  n_quantiles <- length(quantile_levels)
  wis_components <- numeric(n_quantiles)
  
  for (i in 1:n_quantiles) {
    alpha <- abs(quantile_levels[i] - 0.5) * 2
    forecast <- quantile_forecasts[i]
    
    if (observed < forecast) {
      wis_components[i] <- (alpha / 2) * (forecast - observed)
    } else {
      wis_components[i] <- ((2 - alpha) / 2) * (observed - forecast)
    }
  }
  
  return(mean(wis_components))
}

quantile_cols_log <- paste0("q", sprintf("%.3f", c(0.025, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.975)), "_log")
quantile_cols_cases <- paste0("q", sprintf("%.3f", c(0.025, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.975)), "_cases")
quantile_levels <- c(0.025, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.975)

df_wis_region <- df_forecasts %>%
  rowwise() %>%
  mutate(
    wis_log = calculate_wis(
      observed_log_cases,
      c_across(all_of(quantile_cols_log)),
      quantile_levels
    ),
    wis_cases = calculate_wis(
      observed_cases,
      c_across(all_of(quantile_cols_cases)),
      quantile_levels
    )
  ) %>%
  ungroup() %>%
  dplyr::select(Region, forecast_origin, target_date, horizon, 
                observed_cases, observed_log_cases, wis_log, wis_cases)

cat("\nWIS scores calculated for", nrow(df_wis_region), "region-level forecasts\n")

# ========== AGGREGATE ACROSS REGIONS ==========
df_forecasts_agg <- df_forecasts %>%
  group_by(forecast_origin, target_date, horizon) %>%
  summarise(
    observed_cases = sum(observed_cases),
    observed_log_cases = log(observed_cases + 1),
    across(starts_with("q") & ends_with("_cases"), 
           ~sum(pmax(., 0)), .names = "{.col}"),
    .groups = "drop"
  )

# Create log versions of aggregated forecasts
case_quantile_cols <- names(df_forecasts_agg)[grepl("^q.*_cases$", names(df_forecasts_agg))]
for(col in case_quantile_cols) {
  log_col_name <- sub("_cases$", "_log", col)
  df_forecasts_agg[[log_col_name]] <- log(df_forecasts_agg[[col]] + 1)
}

df_forecasts_agg <- df_forecasts_agg %>%
  dplyr::select(forecast_origin, target_date, horizon, 
                observed_cases, observed_log_cases, everything())

# Aggregate WIS scores
df_wis_agg <- df_wis_region %>%
  group_by(forecast_origin, target_date, horizon) %>%
  summarise(
    mean_wis_log = mean(wis_log),
    mean_wis_cases = mean(wis_cases),
    sum_wis_log = sum(wis_log),
    sum_wis_cases = sum(wis_cases),
    .groups = "drop"
  )

# ========== SAVE RESULTS ==========
# write.csv(df_forecasts, "forecasts_by_region_nb.csv", row.names = FALSE)
# write.csv(df_wis_region, "wis_scores_by_region_nb.csv", row.names = FALSE)
# write.csv(df_forecasts_agg, "forecasts_aggregated_nb.csv", row.names = FALSE)
# write.csv(df_wis_agg, "wis_scores_aggregated_nb.csv", row.names = FALSE)

# cat("\nResults saved!\n")

# ========== SUMMARY STATISTICS ==========
wis_summary <- df_wis_region %>%
  group_by(horizon) %>%
  summarise(
    mean_wis_log = mean(wis_log),
    median_wis_log = median(wis_log),
    mean_wis_cases = mean(wis_cases),
    median_wis_cases = median(wis_cases),
    .groups = "drop"
  )

cat("\nWIS Summary by Horizon:\n")
print(wis_summary)

# ========== PLOT AGGREGATED FORECASTS ==========
# Get ALL observed data (entire time series)
# ========== PLOT AGGREGATED FORECASTS ==========
# Get ALL observed data (entire time series)
all_observed_data <- dt_final %>%
  group_by(Date) %>%
  summarise(observed_cases = sum(Cases), .groups = "drop")

for (h in sort(unique(df_forecasts_agg$horizon))) {
  
  forecast_subset <- df_forecasts_agg %>%
    filter(horizon == h)
  
  p <- ggplot() +
    # All observed data in gray
    geom_line(data = all_observed_data, 
              aes(x = Date, y = observed_cases), 
              color = "gray40", linewidth = 0.8) +
    geom_point(data = all_observed_data,
               aes(x = Date, y = observed_cases),
               color = "gray40", size = 1.5, alpha = 0.6) +
    # 95% prediction interval
    geom_ribbon(data = forecast_subset,
                aes(x = target_date, ymin = q0.025_cases, ymax = q0.975_cases),
                fill = "steelblue", alpha = 0.2) +
    # 90% prediction interval
    geom_ribbon(data = forecast_subset,
                aes(x = target_date, ymin = q0.050_cases, ymax = q0.950_cases),
                fill = "steelblue", alpha = 0.3) +
    # 80% prediction interval
    geom_ribbon(data = forecast_subset,
                aes(x = target_date, ymin = q0.100_cases, ymax = q0.900_cases),
                fill = "steelblue", alpha = 0.4) +
    # Median forecast
    geom_line(data = forecast_subset,
              aes(x = target_date, y = q0.500_cases),
              color = "steelblue", linewidth = 1.2) +
    geom_point(data = forecast_subset,
               aes(x = target_date, y = q0.500_cases),
               color = "steelblue", size = 2) +
    labs(
      title = paste0("Thailand Aggregated Cases: ", h, "-Month Ahead Forecasts (NB)"),
      subtitle = "Gray = Observed cases | Blue = Median forecast with 80%, 90%, 95% prediction intervals",
      x = "Date",
      y = "Total Cases"
    ) +
    theme_minimal() +
    theme(
      plot.title = element_text(size = 14, face = "bold"),
      plot.subtitle = element_text(size = 10),
      axis.text = element_text(size = 10),
      axis.title = element_text(size = 11)
    )
  
  print(p)
}
# ========== WIS PLOTS ==========
wis_summary_full <- df_wis_region %>%
  group_by(horizon) %>%
  summarise(
    mean_wis_log = mean(wis_log),
    median_wis_log = median(wis_log),
    sd_wis_log = sd(wis_log),
    mean_wis_cases = mean(wis_cases),
    median_wis_cases = median(wis_cases),
    sd_wis_cases = sd(wis_cases),
    .groups = "drop"
  )

# Plot 1: Mean WIS by horizon (both scales)
p1 <- wis_summary_full %>%
  dplyr::select(horizon, mean_wis_log, mean_wis_cases) %>%
  pivot_longer(cols = c(mean_wis_log, mean_wis_cases),
               names_to = "scale",
               values_to = "wis") %>%
  mutate(scale = ifelse(scale == "mean_wis_log", "Log Scale", "Case Scale")) %>%
  ggplot(aes(x = factor(horizon), y = wis, fill = scale)) +
  geom_col(position = "dodge", width = 0.7) +
  geom_text(aes(label = round(wis, 2)), 
            position = position_dodge(width = 0.7),
            vjust = -0.5, size = 3.5) +
  labs(
    title = "Mean WIS by Forecast Horizon (Negative Binomial)",
    x = "Forecast Horizon (months)",
    y = "Mean WIS",
    fill = "Scale"
  ) +
  theme_minimal() +
  theme(
    plot.title = element_text(size = 14, face = "bold"),
    legend.position = "top"
  )

print(p1)
# ggsave("wis_by_horizon_mean_nb.png", p1, width = 8, height = 6, dpi = 300)

# Plot 2: Distribution of WIS by horizon (boxplot) - Log scale
p2 <- df_wis_region %>%
  ggplot(aes(x = factor(horizon), y = wis_log, fill = factor(horizon))) +
  geom_boxplot(alpha = 0.7) +
  geom_jitter(width = 0.2, alpha = 0.1, size = 0.5) +
  labs(
    title = "Distribution of WIS by Forecast Horizon (Log Scale, NB)",
    x = "Forecast Horizon (months)",
    y = "WIS (Log Scale)",
    fill = "Horizon"
  ) +
  theme_minimal() +
  theme(
    plot.title = element_text(size = 14, face = "bold"),
    legend.position = "none"
  )

print(p2)
# ggsave("wis_by_horizon_boxplot_log_nb.png", p2, width = 8, height = 6, dpi = 300)

# Plot 3: Distribution of WIS by horizon (boxplot) - Case scale
p3 <- df_wis_region %>%
  ggplot(aes(x = factor(horizon), y = wis_cases, fill = factor(horizon))) +
  geom_boxplot(alpha = 0.7) +
  geom_jitter(width = 0.2, alpha = 0.1, size = 0.5) +
  labs(
    title = "Distribution of WIS by Forecast Horizon (Case Scale, NB)",
    x = "Forecast Horizon (months)",
    y = "WIS (Case Scale)",
    fill = "Horizon"
  ) +
  theme_minimal() +
  theme(
    plot.title = element_text(size = 14, face = "bold"),
    legend.position = "none"
  )

print(p3)
# ggsave("wis_by_horizon_boxplot_cases_nb.png", p3, width = 8, height = 6, dpi = 300)

# Plot 4: WIS over time by horizon (aggregated)
p4 <- df_wis_agg %>%
  ggplot(aes(x = target_date, y = mean_wis_cases, color = factor(horizon))) +
  geom_line(linewidth = 1) +
  geom_point(size = 2, alpha = 0.6) +
  labs(
    title = "Mean WIS Over Time by Forecast Horizon (NB)",
    x = "Target Date",
    y = "Mean WIS (Case Scale)",
    color = "Horizon (months)"
  ) +
  theme_minimal() +
  theme(
    plot.title = element_text(size = 14, face = "bold"),
    legend.position = "top"
  )

print(p4)
# ggsave("wis_over_time_by_horizon_nb.png", p4, width = 10, height 6, dpi = 300)

cat("\nAll Negative Binomial forecasts and plots complete!\n")

# For aggregated (national) forecasts:
df_forecasts_agg %>%
  mutate(
    in_50 = observed_cases >= q0.250_cases & observed_cases <= q0.750_cases,
    in_80 = observed_cases >= q0.100_cases & observed_cases <= q0.900_cases,
    in_90 = observed_cases >= q0.050_cases & observed_cases <= q0.950_cases,
    in_95 = observed_cases >= q0.025_cases & observed_cases <= q0.975_cases
  ) %>%
  summarise(
    coverage_50 = mean(in_50),
    coverage_80 = mean(in_80),
    coverage_90 = mean(in_90),
    coverage_95 = mean(in_95)
  )

# For regional forecasts:
df_forecasts %>%
  mutate(
    in_50 = observed_cases >= q0.250_cases & observed_cases <= q0.750_cases,
    in_80 = observed_cases >= q0.100_cases & observed_cases <= q0.900_cases,
    in_90 = observed_cases >= q0.050_cases & observed_cases <= q0.950_cases,
    in_95 = observed_cases >= q0.025_cases & observed_cases <= q0.975_cases
  ) %>%
  summarise(
    coverage_50 = mean(in_50),
    coverage_80 = mean(in_80),
    coverage_90 = mean(in_90),
    coverage_95 = mean(in_95)
  )

# By horizon (to see if coverage varies by forecast length):
df_forecasts %>%
  mutate(
    in_95 = observed_cases >= q0.025_cases & observed_cases <= q0.975_cases
  ) %>%
  group_by(horizon) %>%
  summarise(
    coverage_95 = mean(in_95),
    n = n()
  )
