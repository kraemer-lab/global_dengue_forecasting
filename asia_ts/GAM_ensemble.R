library(data.table)
library(mgcv)
library(forecast)
library(lubridate)
library(ggplot2)
library(patchwork)


# Load data
dt_final <- fread("THA_dt_final.csv")
dt_final[, Date := as.Date(Date)]
dt_final[, t_idx := seq_len(.N), by = Region]
dt_final[, logy := log1p(Cases)]
dt_final[, month_num := month(Date)]

# Select region
dt_reg <- filter(dt_final, Region == "THA-416")

# =============================================================================
# ROBUST DATE FINDING
# =============================================================================

# Check what dates are available
cat("Date range in data:", as.character(min(dt_reg$Date)), "to", 
    as.character(max(dt_reg$Date)), "\n")
cat("Total months:", nrow(dt_reg), "\n\n")

# Show some dates around July 2021
cat("Dates around July 2019:\n")
print(dt_reg[Date >= "2019-06-01" & Date <= "2019-08-31", .(Date, t_idx, Cases)])

# Find the closest date to 2021-07-01 (last training month)
train_cutoff_date <- as.Date("2019-07-01")

class(train_cutoff_date)

# Use %between% or find closest date
if (nrow(dt_reg[Date == train_cutoff_date]) == 0) {
  # Date doesn't exist, find closest
  dt_reg[, date_diff := abs(as.numeric(Date - train_cutoff_date))]
  train_cutoff_date <- dt_reg[date_diff == min(date_diff), Date]
  dt_reg[, date_diff := NULL]
  cat("\nExact date 2019-07-01 not found. Using closest date:", 
      as.character(train_cutoff_date), "\n")
}

# Now get indices
cutoff_idx <- dt_reg[Date == train_cutoff_date, t_idx]

# Define forecast period
forecast_start_date <- train_cutoff_date + 31  # Approximately next month
forecast_end_date <- train_cutoff_date + 365   # 12 months later

# Get actual forecast dates from data
forecast_dates <- dt_reg[Date > train_cutoff_date & Date <= forecast_end_date, Date]
forecast_indices <- dt_reg[Date %in% forecast_dates, t_idx]

cat("\n=== FORECAST SETUP ===")
cat("\nTraining period:", as.character(min(dt_reg$Date)), "to", 
    as.character(train_cutoff_date))
cat("\nCutoff index:", cutoff_idx)
cat("\nForecast period:", as.character(min(forecast_dates)), "to", 
    as.character(max(forecast_dates)))
cat("\nNumber of forecast months:", length(forecast_indices), "\n\n")

# Verify cutoff_idx is valid
if (length(cutoff_idx) == 0 || is.na(cutoff_idx)) {
  stop("Could not find valid cutoff index. Check your dates!")
}

# Training data
train_df <- dt_reg[t_idx <= cutoff_idx]
cat("Training data: n =", nrow(train_df), "months\n\n")

# =============================================================================
# SINGLE FORECAST ORIGIN
# =============================================================================

forecasts_single_origin <- list()

for (i in seq_along(forecast_indices)) {
  target_idx <- forecast_indices[i]
  target_date <- dt_reg[t_idx == target_idx, Date]
  horizon <- target_idx - cutoff_idx
  
  cat("Forecasting", as.character(target_date), "(horizon =", horizon, "months)...\n")
  
  # Verify horizon is valid
  if (horizon <= 0) {
    cat("  Skipping: invalid horizon\n")
    next
  }
  
  newdata <- dt_reg[t_idx == target_idx]
  
  # Check if we have necessary features
  if (nrow(newdata) == 0) {
    cat("  Skipping: no data available\n")
    next
  }
  
  forecasts_single_origin[[paste0("H", horizon)]] <- forecast_ensemble(
    train_df, newdata, horizon = horizon, n_boot = 500
  )
}

cat("\n✓ Single origin forecasts complete!\n")
cat("Generated forecasts for", length(forecasts_single_origin), "horizons\n\n")

# =============================================================================
# ROLLING FORECAST (more robust)
# =============================================================================

cat("=== ROLLING FORECASTS ===\n")
forecasts_rolling <- list()

for (i in seq_along(forecast_indices)) {
  target_idx <- forecast_indices[i]
  target_date <- dt_reg[t_idx == target_idx, Date]
  
  # Expanding window: train on all data up to previous month
  train_rolling <- dt_reg[t_idx < target_idx]
  
  if (nrow(train_rolling) < 24) {  # Need at least 2 years
    cat("Skipping", as.character(target_date), "- insufficient training data\n")
    next
  }
  
  horizon <- 1  # Always 1-month ahead with rolling
  
  cat("Rolling forecast for", as.character(target_date), 
      "(n_train =", nrow(train_rolling), ")...\n")
  
  newdata <- dt_reg[t_idx == target_idx]
  forecasts_rolling[[as.character(target_date)]] <- forecast_ensemble(
    train_rolling, newdata, horizon = horizon, n_boot = 500
  )
}

cat("\n✓ Rolling forecasts complete!\n")
cat("Generated", length(forecasts_rolling), "forecasts\n\n")

# =============================================================================
# EXTRACT RESULTS
# =============================================================================

extract_forecast_summary <- function(forecasts_list, dt_reg, cutoff_idx, 
                                     approach = "single") {
  
  results <- rbindlist(lapply(names(forecasts_list), function(key) {
    
    if (approach == "single") {
      horizon <- as.numeric(gsub("H", "", key))
      target_idx <- cutoff_idx + horizon
    } else {
      target_date <- as.IDate(key)
      target_idx <- dt_reg[Date == target_date, t_idx]
      horizon <- target_idx - cutoff_idx
    }
    
    if (length(target_idx) == 0 || is.na(target_idx)) {
      return(NULL)
    }
    
    target_date <- dt_reg[t_idx == target_idx, Date]
    actual_logy <- dt_reg[t_idx == target_idx, logy]
    actual_cases <- dt_reg[t_idx == target_idx, Cases]
    
    forecasts <- forecasts_list[[key]]
    
    rbindlist(lapply(names(forecasts), function(model) {
      samples <- forecasts[[model]]
      q <- quantile(samples, probs = c(0.025, 0.25, 0.5, 0.75, 0.975), na.rm = TRUE)
      
      data.table(
        Date = target_date,
        Horizon = horizon,
        Model = model,
        Approach = approach,
        Median_logy = q["50%"],
        Lower95_logy = q["2.5%"],
        Upper95_logy = q["97.5%"],
        Lower50_logy = q["25%"],
        Upper50_logy = q["75%"],
        Median_cases = exp(q["50%"]) - 1,
        Lower95_cases = exp(q["2.5%"]) - 1,
        Upper95_cases = exp(q["97.5%"]) - 1,
        Actual_logy = actual_logy,
        Actual_cases = actual_cases,
        Error = q["50%"] - actual_logy,
        Abs_Error = abs(q["50%"] - actual_logy),
        Coverage_95 = between(actual_logy, q["2.5%"], q["97.5%"]),
        Coverage_50 = between(actual_logy, q["25%"], q["75%"])
      )
    }))
  }))
  
  return(results)
}

# Extract summaries
results_single <- extract_forecast_summary(forecasts_single_origin, dt_reg, 
                                           cutoff_idx, "single")
results_rolling <- extract_forecast_summary(forecasts_rolling, dt_reg, 
                                            cutoff_idx, "rolling")

# Combine
all_results <- rbind(results_single, results_rolling)

# =============================================================================
# PERFORMANCE METRICS
# =============================================================================

cat("=== OVERALL PERFORMANCE ===\n")
performance_summary <- all_results[, .(
  MAE = round(mean(Abs_Error), 3),
  RMSE = round(sqrt(mean(Error^2)), 3),
  Bias = round(mean(Error), 3),
  Coverage_95 = round(mean(Coverage_95) * 100, 1),
  N = .N
), by = .(Model, Approach)]

setorder(performance_summary, Approach, MAE)
print(performance_summary)

# Performance by horizon (single origin only)
cat("\n=== PERFORMANCE BY HORIZON (Single Origin) ===\n")
performance_by_horizon <- results_single[, .(
  MAE = round(mean(Abs_Error), 3),
  Coverage_95 = round(mean(Coverage_95) * 100, 1)
), by = .(Model, Horizon)]
print(performance_by_horizon[Model == "Ensemble"])

# =============================================================================
# QUICK VISUALIZATION
# =============================================================================

# Prepare historical data
hist_data <- dt_reg[Date <= max(forecast_dates)][, .(Date, Cases, t_idx)]
train_data <- dt_reg[Date <= train_cutoff_date][, .(Date, Cases, t_idx)]

# Simple comparison plot
p <- ggplot() +
  geom_line(data = train_data, aes(x = Date, y = Cases), 
            color = "gray50", linewidth = 0.8) +
  geom_line(data = hist_data[Date > train_cutoff_date], 
            aes(x = Date, y = Cases), 
            color = "black", linewidth = 1.2) +
  geom_point(data = hist_data[Date > train_cutoff_date], 
             aes(x = Date, y = Cases),
             color = "black", size = 2, shape = 21, fill = "red") +
  geom_ribbon(data = results_single[Model == "Ensemble"], 
              aes(x = Date, ymin = Lower95_cases, ymax = Upper95_cases),
              fill = "#2E86AB", alpha = 0.2) +
  geom_line(data = results_single[Model == "Ensemble"], 
            aes(x = Date, y = Median_cases),
            color = "#2E86AB", linewidth = 1) +
  geom_vline(xintercept = train_cutoff_date, 
             linetype = "dashed", color = "gray30", linewidth = 1) +
  labs(title = "12-Month Forecast from Single Origin",
       subtitle = paste("Trained to", as.character(train_cutoff_date)),
       x = "Date", y = "Dengue Cases") +
  theme_minimal(base_size = 12)

print(p)

ggsave("forecast_12month.png", p, width = 12, height = 6, dpi = 300)

cat("\n✓ Analysis complete! Check 'forecast_12month.png'\n")
r# =============================================================================
# FIX: Add missing columns to all_results
# =============================================================================

all_results[, Lower50_cases := exp(Lower50_logy) - 1]
all_results[, Upper50_cases := exp(Upper50_logy) - 1]
results_single[, Lower50_cases := exp(Lower50_logy) - 1]
results_single[, Upper50_cases := exp(Upper50_logy) - 1]

all_results[, Upper50_cases := exp(Upper50_logy) - 1]

# Now verify
cat("Columns in all_results:\n")
print(names(all_results))

# =============================================================================
# COMPREHENSIVE VISUALIZATION SUITE (CORRECTED)
# =============================================================================

library(ggplot2)
library(patchwork)
library(scales)

# Color palette
colors <- list(
  ensemble = "#2E86AB",
  sarima = "#E63946",
  gam_full = "#F1A208",
  gam_climate = "#06FFA5",
  gam_seasonal = "#A23B72",
  rolling = "#06FFA5",
  single = "#E63946",
  actual = "#000000",
  train = "#808080"
)

# =============================================================================
# PLOT 1: MAIN FORECAST COMPARISON - ALL MODELS
# =============================================================================

p1 <- ggplot() +
  # Training period
  geom_line(data = train_data, aes(x = Date, y = Cases), 
            color = colors$train, linewidth = 0.8, alpha = 0.6) +
  # Forecast period actuals
  geom_line(data = hist_data[Date > train_cutoff_date], 
            aes(x = Date, y = Cases), 
            color = colors$actual, linewidth = 1.3) +
  geom_point(data = hist_data[Date > train_cutoff_date], 
             aes(x = Date, y = Cases),
             color = colors$actual, size = 3, shape = 21, fill = "red") +
  # Ensemble forecast with ribbon
  geom_ribbon(data = results_single[Model == "Ensemble"], 
              aes(x = Date, ymin = Lower95_cases, ymax = Upper95_cases),
              fill = colors$ensemble, alpha = 0.15) +
  geom_ribbon(data = results_single[Model == "Ensemble"], 
              aes(x = Date, ymin = Lower50_cases, ymax = Upper50_cases),
              fill = colors$ensemble, alpha = 0.3) +
  geom_line(data = results_single[Model == "Ensemble"], 
            aes(x = Date, y = Median_cases, color = "Ensemble"),
            linewidth = 1.2) +
  # Other key models
  geom_line(data = results_single[Model == "SARIMA"], 
            aes(x = Date, y = Median_cases, color = "SARIMA"),
            linewidth = 0.8, alpha = 0.7) +
  geom_line(data = results_single[Model == "GAM_Climate"], 
            aes(x = Date, y = Median_cases, color = "GAM Climate"),
            linewidth = 0.8, alpha = 0.7) +
  geom_line(data = results_single[Model == "GAM_Full"], 
            aes(x = Date, y = Median_cases, color = "GAM Full"),
            linewidth = 0.8, alpha = 0.7) +
  # Cutoff line
  geom_vline(xintercept = train_cutoff_date, 
             linetype = "dashed", color = "gray20", linewidth = 1) +
  annotate("text", x = train_cutoff_date, 
           y = max(hist_data$Cases) * 0.95,
           label = "Forecast Origin →", hjust = -0.1, vjust = 0,
           color = "gray20", size = 4, fontface = "bold") +
  scale_color_manual(values = c("Ensemble" = colors$ensemble,
                                "SARIMA" = colors$sarima,
                                "GAM Climate" = colors$gam_climate,
                                "GAM Full" = colors$gam_full)) +
  labs(title = "Multi-Model Dengue Forecast: Aug 2021 - Jul 2022",
       subtitle = "Single forecast origin | Ensemble 50% & 95% prediction intervals | Red points = actual values",
       x = "Date", y = "Dengue Cases", color = "Model") +
  theme_minimal(base_size = 13) +
  theme(legend.position = "bottom",
        plot.title = element_text(face = "bold", size = 15),
        plot.subtitle = element_text(color = "gray40", size = 11))

# =============================================================================
# PLOT 2: ROLLING VS SINGLE ORIGIN COMPARISON
# =============================================================================

comparison_data <- all_results[Model == "Ensemble"]

p2 <- ggplot() +
  geom_line(data = train_data, aes(x = Date, y = Cases), 
            color = colors$train, linewidth = 0.8, alpha = 0.5) +
  geom_line(data = hist_data[Date > train_cutoff_date], 
            aes(x = Date, y = Cases), 
            color = colors$actual, linewidth = 1.3) +
  geom_point(data = hist_data[Date > train_cutoff_date], 
             aes(x = Date, y = Cases),
             color = colors$actual, size = 3, shape = 21, fill = "red") +
  # Single origin
  geom_ribbon(data = comparison_data[Approach == "single"], 
              aes(x = Date, ymin = Lower95_cases, ymax = Upper95_cases),
              fill = colors$single, alpha = 0.2) +
  geom_line(data = comparison_data[Approach == "single"], 
            aes(x = Date, y = Median_cases, color = "Single Origin (1-12 mo)"),
            linewidth = 1.2) +
  # Rolling
  geom_ribbon(data = comparison_data[Approach == "rolling"], 
              aes(x = Date, ymin = Lower95_cases, ymax = Upper95_cases),
              fill = colors$rolling, alpha = 0.2) +
  geom_line(data = comparison_data[Approach == "rolling"], 
            aes(x = Date, y = Median_cases, color = "Rolling (1-mo refitted)"),
            linewidth = 1.2) +
  geom_vline(xintercept = train_cutoff_date, 
             linetype = "dashed", color = "gray20", linewidth = 1) +
  scale_color_manual(values = c("Single Origin (1-12 mo)" = colors$single,
                                "Rolling (1-mo refitted)" = colors$rolling)) +
  labs(title = "Forecast Approach Comparison: Ensemble Model",
       subtitle = "Rolling approach refits monthly with expanding training window",
       x = "Date", y = "Dengue Cases", color = "Approach") +
  theme_minimal(base_size = 13) +
  theme(legend.position = "bottom",
        plot.title = element_text(face = "bold", size = 15))

# =============================================================================
# PLOT 3: ERROR METRICS BY HORIZON (Single Origin)
# =============================================================================

error_by_horizon <- results_single[Model == "Ensemble", .(
  MAE = mean(Abs_Error),
  Bias = mean(Error),
  RMSE = sqrt(mean(Error^2))
), by = Horizon]

p3a <- ggplot(error_by_horizon, aes(x = Horizon)) +
  geom_line(aes(y = MAE, color = "MAE"), linewidth = 1.3) +
  geom_line(aes(y = RMSE, color = "RMSE"), linewidth = 1.3) +
  geom_point(aes(y = MAE, color = "MAE"), size = 3) +
  geom_point(aes(y = RMSE, color = "RMSE"), size = 3) +
  geom_hline(yintercept = 0.5, linetype = "dotted", color = "gray50") +
  scale_color_manual(values = c("MAE" = "#E63946", "RMSE" = "#457B9D")) +
  labs(title = "Forecast Error Increases with Horizon",
       x = "Forecast Horizon (months)", 
       y = "Error (log scale)", 
       color = "Metric") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "right")

# Bias plot
p3b <- ggplot(error_by_horizon, aes(x = Horizon, y = Bias)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "gray40") +
  geom_line(linewidth = 1.3, color = "#F1A208") +
  geom_point(size = 3, color = "#F1A208") +
  annotate("text", x = max(error_by_horizon$Horizon) * 0.7, y = 0.05,
           label = "No bias", color = "gray40", size = 3.5) +
  labs(title = "Forecast Bias by Horizon",
       subtitle = "Positive = overprediction, Negative = underprediction",
       x = "Forecast Horizon (months)", 
       y = "Bias (log scale)") +
  theme_minimal(base_size = 12)

# =============================================================================
# PLOT 4: COVERAGE ANALYSIS
# =============================================================================

coverage_by_horizon <- results_single[, .(
  Coverage_95 = mean(Coverage_95) * 100,
  Coverage_50 = mean(Coverage_50) * 100
), by = .(Horizon, Model)]

p4a <- ggplot(coverage_by_horizon[Model == "Ensemble"], 
              aes(x = Horizon, y = Coverage_95)) +
  geom_hline(yintercept = 95, linetype = "dashed", color = "red", linewidth = 1) +
  geom_hline(yintercept = 50, linetype = "dashed", color = "blue", linewidth = 1) +
  geom_line(aes(y = Coverage_95, color = "95% PI"), linewidth = 1.3) +
  geom_line(aes(y = Coverage_50, color = "50% PI"), linewidth = 1.3) +
  geom_point(aes(y = Coverage_95), size = 3, color = "#2A9D8F") +
  geom_point(aes(y = Coverage_50), size = 3, color = "#E76F51") +
  annotate("text", x = max(coverage_by_horizon$Horizon) * 0.7, y = 97,
           label = "Target = 95%", color = "red", size = 3.5) +
  annotate("text", x = max(coverage_by_horizon$Horizon) * 0.7, y = 53,
           label = "Target = 50%", color = "blue", size = 3.5) +
  scale_color_manual(values = c("95% PI" = "#2A9D8F", "50% PI" = "#E76F51")) +
  ylim(0, 100) +
  labs(title = "Prediction Interval Coverage (Ensemble)",
       subtitle = "How often do actual values fall within intervals?",
       x = "Forecast Horizon (months)", 
       y = "Coverage (%)",
       color = "Interval") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "right")

# Coverage by model (all horizons combined)
coverage_by_model <- all_results[, .(
  Coverage_95 = mean(Coverage_95) * 100
), by = .(Model, Approach)]

p4b <- ggplot(coverage_by_model, 
              aes(x = reorder(Model, Coverage_95), y = Coverage_95, fill = Approach)) +
  geom_col(position = position_dodge(width = 0.8), width = 0.7) +
  geom_hline(yintercept = 95, linetype = "dashed", color = "red", linewidth = 1) +
  annotate("text", x = 1, y = 98, label = "Target = 95%", 
           color = "red", size = 3.5, hjust = 0) +
  scale_fill_manual(values = c("single" = colors$single, 
                               "rolling" = colors$rolling)) +
  coord_flip() +
  labs(title = "95% PI Coverage by Model",
       subtitle = "SARIMA (single) has 100% coverage - too wide",
       x = NULL, y = "Coverage (%)", fill = "Approach") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "bottom")

# =============================================================================
# PLOT 5: MODEL PERFORMANCE COMPARISON
# =============================================================================

# MAE comparison
p5a <- ggplot(performance_summary, 
              aes(x = reorder(Model, MAE), y = MAE, fill = Approach)) +
  geom_col(position = position_dodge(width = 0.8), width = 0.7) +
  geom_text(aes(label = sprintf("%.3f", MAE)), 
            position = position_dodge(width = 0.8),
            hjust = -0.1, size = 3) +
  scale_fill_manual(values = c("single" = colors$single, 
                               "rolling" = colors$rolling)) +
  coord_flip() +
  labs(title = "Mean Absolute Error by Model",
       subtitle = "Lower is better | SARIMA (rolling) = 0.313",
       x = NULL, y = "MAE (log scale)", fill = "Approach") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "bottom")

# RMSE comparison
p5b <- ggplot(performance_summary, 
              aes(x = reorder(Model, RMSE), y = RMSE, fill = Approach)) +
  geom_col(position = position_dodge(width = 0.8), width = 0.7) +
  geom_text(aes(label = sprintf("%.3f", RMSE)), 
            position = position_dodge(width = 0.8),
            hjust = -0.1, size = 3) +
  scale_fill_manual(values = c("single" = colors$single, 
                               "rolling" = colors$rolling)) +
  coord_flip() +
  labs(title = "Root Mean Squared Error by Model",
       subtitle = "Lower is better | Penalizes large errors",
       x = NULL, y = "RMSE (log scale)", fill = "Approach") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "bottom")

# =============================================================================
# PLOT 6: PREDICTION INTERVAL WIDTH ANALYSIS
# =============================================================================

pi_width <- all_results[, .(
  Mean_Width_95 = mean(Upper95_cases - Lower95_cases),
  Mean_Width_50 = mean(Upper50_cases - Lower50_cases)
), by = .(Model, Approach)]

p6 <- ggplot(pi_width, aes(x = reorder(Model, Mean_Width_95), 
                           y = Mean_Width_95, fill = Approach)) +
  geom_col(position = position_dodge(width = 0.8), width = 0.7) +
  scale_fill_manual(values = c("single" = colors$single, 
                               "rolling" = colors$rolling)) +
  coord_flip() +
  labs(title = "95% Prediction Interval Width",
       subtitle = "Wider intervals = more uncertainty | Balance precision vs coverage",
       x = NULL, y = "Mean PI Width (cases)", fill = "Approach") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "bottom")

# =============================================================================
# PLOT 7: TIME SERIES OF ERRORS
# =============================================================================

p7 <- ggplot(all_results[Model == "Ensemble"], 
             aes(x = Date, y = Error, color = Approach)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "gray40") +
  geom_line(linewidth = 1.2) +
  geom_point(size = 2.5) +
  geom_vline(xintercept = train_cutoff_date, 
             linetype = "dashed", color = "gray20") +
  scale_color_manual(values = c("single" = colors$single, 
                                "rolling" = colors$rolling)) +
  labs(title = "Forecast Errors Over Time (Ensemble)",
       subtitle = "Positive = overprediction, Negative = underprediction",
       x = "Date", y = "Forecast Error (log scale)", color = "Approach") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "bottom")

# =============================================================================
# COMBINE AND SAVE ALL PLOTS
# =============================================================================

# Main figure for presentation (4-panel)
main_figure <- (p1 / p2) | (p5a / p4b)
main_figure <- main_figure + 
  plot_annotation(
    title = "Ensemble Dengue Forecasting: Aug 2021 - Jul 2022",
    subtitle = paste0("Region: ", test_region, " | Models trained to ", 
                      as.character(train_cutoff_date)),
    theme = theme(plot.title = element_text(size = 18, face = "bold"),
                  plot.subtitle = element_text(size = 12, color = "gray40"))
  )

# Technical supplement (6-panel)
technical_figure <- (p3a | p3b) / (p4a | p6) / (p5b | p7)
technical_figure <- technical_figure +
  plot_annotation(
    title = "Technical Performance Evaluation",
    theme = theme(plot.title = element_text(size = 16, face = "bold"))
  )

# Display
print(main_figure)
print(technical_figure)

# Save all plots
ggsave("01_main_forecast_figure.png", main_figure, 
       width = 16, height = 10, dpi = 300)
ggsave("02_technical_supplement.png", technical_figure, 
       width = 14, height = 14, dpi = 300)
ggsave("03_forecast_comparison.png", p1, width = 14, height = 7, dpi = 300)
ggsave("04_rolling_vs_single.png", p2, width = 14, height = 7, dpi = 300)
ggsave("05_error_analysis.png", (p3a | p3b), width = 12, height = 5, dpi = 300)
ggsave("06_coverage_analysis.png", (p4a | p4b), width = 12, height = 5, dpi = 300)
ggsave("07_model_performance.png", (p5a | p5b), width = 12, height = 5, dpi = 300)
ggsave("08_pi_width.png", p6, width = 10, height = 6, dpi = 300)
ggsave("09_error_timeseries.png", p7, width = 12, height = 5, dpi = 300)

# Also create a summary table
summary_table <- performance_summary[order(Approach, MAE)]
print("\n=== SUMMARY TABLE ===")
print(summary_table)

# Export
fwrite(summary_table, "forecast_performance_summary.csv")
fwrite(all_results, "forecast_detailed_results.csv")

cat("\n✓ All visualizations complete!\n")
cat("\nFiles saved:\n")
cat("  01_main_forecast_figure.png - Main presentation slide\n")
cat("  02_technical_supplement.png - Detailed metrics\n")
cat("  03-09_*.png - Individual plots for backup slides\n")
cat("  forecast_performance_summary.csv - Table for paper/report\n")
