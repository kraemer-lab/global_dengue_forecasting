library(data.table)
library(mgcv)
library(forecast)
library(lubridate)
library(ggplot2)
library(patchwork)
library(sf)
library(parallel)
library(foreach)
library(doParallel)

# Load the forecast_ensemble function
source("asia_ts/forecast_function_spatial.R")

# Load data
dt_final <- fread("asia_ts/Sri_Lanka/LKA_dt_final.csv")
dt_final[, Date := as.Date(Date)]
dt_final[, t_idx := seq_len(.N), by = Region]
dt_final[, logy := log1p(Cases)]
dt_final[, month_num := month(Date)]

shp_sf <- read_sf("data/geometry/srilanka-LKA-ADM2.shp")

# Get long and lat for each region to allow for spatial auto-correlation
coords <- st_coordinates(st_centroid(shp_sf))
coords <- as.data.table(coords)[, Region := shp_sf$shapeID]
setnames(coords, c("X", "Y"), c("Longitude", "Latitude"))

dt_final <- merge(dt_final, coords, by = "Region", all.x = TRUE)

dt_final[order(Region, Date), `:=`(
  Cases_lag1 = shift(Cases, 1),
  Cases_lag2 = shift(Cases, 2),
  Cases_lag3 = shift(Cases, 3)
), by = Region][, `:=`(
  log_cases_lag1 = log(Cases_lag1 + 1),
  log_cases_lag2 = log(Cases_lag2 + 1),
  log_cases_lag3 = log(Cases_lag3 + 1)
)]

dt_reg <- dt_final

# =============================================================================
# SETUP: 2015-2016 TRAINING, ROLLING FROM JAN 2017
# =============================================================================

cat("=== DATA SETUP ===\n")
cat("Date range in data:", as.character(min(dt_reg$Date)), "to", 
    as.character(max(dt_reg$Date)), "\n")

# Define initial training period end (Dec 2016)
initial_train_end <- as.Date("2016-12-31")

# Find closest actual date in data
if (nrow(dt_reg[Date == initial_train_end]) == 0) {
  dt_reg[, date_diff := abs(as.numeric(Date - initial_train_end))]
  initial_train_end <- dt_reg[date_diff == min(date_diff), Date][1]
  dt_reg[, date_diff := NULL]
  cat("Using closest date to 2016-12-31:", as.character(initial_train_end), "\n")
}

# First forecast origin (Jan 2017)
first_origin <- initial_train_end + 31
if (nrow(dt_reg[Date == first_origin]) == 0) {
  dt_reg[, date_diff := abs(as.numeric(Date - first_origin))]
  first_origin <- dt_reg[date_diff == min(date_diff), Date][1]
  dt_reg[, date_diff := NULL]
}

cat("Initial training period: ", as.character(min(dt_reg$Date)), "to", 
    as.character(initial_train_end), "\n")
cat("First forecast origin:", as.character(first_origin), "\n")

# Get all potential forecast origins (monthly from first_origin onwards)
forecast_origins <- dt_reg[Date >= first_origin, unique(Date)]
forecast_origins <- sort(forecast_origins)

# Define horizons
horizons <- c(1, 3, 6)

cat("Number of forecast origins:", length(forecast_origins), "\n")
cat("Horizons to forecast:", paste(horizons, collapse = ", "), "months\n")
cat("Total forecasts to generate:", length(forecast_origins) * length(horizons), "\n\n")

# =============================================================================
# PREPARE FOR PARALLEL PROCESSING
# =============================================================================

# Create all combinations of origins and horizons
forecast_tasks <- expand.grid(
  origin_idx = seq_along(forecast_origins),
  horizon = horizons,
  stringsAsFactors = FALSE
)

cat("Total tasks:", nrow(forecast_tasks), "\n\n")

# =============================================================================
# DEFINE PROCESS_FORECAST FUNCTION (BEFORE CLUSTER)
# =============================================================================

process_forecast <- function(task_idx, progress_file) {
  origin_idx <- forecast_tasks$origin_idx[task_idx]
  h <- forecast_tasks$horizon[task_idx]
  
  origin_date <- forecast_origins[origin_idx]
  
  # Expanding window: train on all data before origin
  train_rolling <- dt_reg[Date < origin_date]
  
  if (nrow(train_rolling) < 24) {
    return(list(
      key = NULL,
      result = NULL,
      status = "insufficient_data",
      origin_date = origin_date,
      horizon = h
    ))
  }
  
  # Target date is origin + h months
  target_date <- origin_date %m+% months(h)
  
  # Check if target date exists in data
  if (!target_date %in% dt_reg$Date) {
    # Find closest date
    dt_reg[, date_diff := abs(as.numeric(Date - target_date))]
    target_date <- dt_reg[date_diff == min(date_diff), Date][1]
    dt_reg[, date_diff := NULL]
  }
  
  # Check if we have data for this target
  if (!target_date %in% dt_reg$Date) {
    return(list(
      key = NULL,
      result = NULL,
      status = "no_target_data",
      origin_date = origin_date,
      horizon = h
    ))
  }
  
  target_idx <- dt_reg[Date == target_date, unique(t_idx)]
  newdata <- dt_reg[t_idx == target_idx]
  
  if (nrow(newdata) == 0) {
    return(list(
      key = NULL,
      result = NULL,
      status = "no_newdata",
      origin_date = origin_date,
      horizon = h
    ))
  }
  
  # Generate forecast
  result_obj <- tryCatch({
    result <- forecast_ensemble(train_rolling, newdata, horizon = h, n_boot = 5)
    
    key <- paste0(as.character(origin_date), "_H", h)
    
    # Write progress to file every task
    if (task_idx %% 5 == 0) {
      write(sprintf("[%s] Completed %d/%d tasks (%.1f%%) | Origin: %s, H=%d", 
                    format(Sys.time(), "%H:%M:%S"), 
                    task_idx, 
                    nrow(forecast_tasks),
                    100 * task_idx / nrow(forecast_tasks),
                    as.character(origin_date),
                    h), 
            file = progress_file, append = TRUE)
    }
    
    list(
      key = key,
      result = result,
      status = "success",
      origin_date = origin_date,
      horizon = h,
      target_date = target_date
    )
  }, error = function(e) {
    list(
      key = NULL,
      result = NULL,
      status = paste0("error: ", e$message),
      origin_date = origin_date,
      horizon = h
    )
  })
  
  return(result_obj)
}

# =============================================================================
# PARALLEL ROLLING MULTI-HORIZON FORECASTS
# =============================================================================

# Detect number of cores
n_cores <- detectCores() - 1  # Leave 1 core free
cat("Using", n_cores, "cores for parallel processing\n")

# Register parallel backend
cl <- makeCluster(n_cores)
registerDoParallel(cl)

cat("\n=== STARTING PARALLEL ROLLING FORECASTS ===\n")
cat("Started at:", format(Sys.time(), "%Y-%m-%d %H:%M:%S"), "\n")
cat("Running on", n_cores, "cores\n\n")

# Initialize progress file
progress_file <- "forecast_progress.txt"
writeLines(c(
  "=== FORECAST PROGRESS LOG ===",
  paste("Started:", format(Sys.time(), "%Y-%m-%d %H:%M:%S")),
  paste("Total tasks:", nrow(forecast_tasks)),
  paste("Cores:", n_cores),
  "========================",
  ""
), progress_file)

cat("Progress will be logged to:", progress_file, "\n")
cat("Open this file in a text editor to monitor progress\n")
cat("Or run: tail -f", progress_file, "(on Mac/Linux)\n\n")

start_time <- Sys.time()

# Export necessary objects to cluster
clusterExport(cl, c("dt_reg", "forecast_origins", "forecast_ensemble", 
                    "initial_train_end", "forecast_tasks", "process_forecast",
                    "progress_file"))

# Load required packages on each worker
clusterEvalQ(cl, {
  library(data.table)
  library(mgcv)
  library(forecast)
  library(lubridate)
  
  options(warn = -1)
  
})

# Run parallel processing with progress tracking
cat("Processing forecasts in parallel...\n")
cat("(Console output is limited during parallel processing)\n")
cat("Check", progress_file, "for detailed progress\n\n")

results_list <- parLapplyLB(cl, seq_len(nrow(forecast_tasks)), function(i) {
  process_forecast(i, progress_file)
})

end_time <- Sys.time()
total_time <- difftime(end_time, start_time, units = "mins")

# Write completion message to progress file
write(c(
  "",
  "========================",
  paste("Completed:", format(end_time, "%Y-%m-%d %H:%M:%S")),
  paste("Total time:", round(total_time, 1), "minutes"),
  paste("Average per task:", round(as.numeric(total_time) * 60 / nrow(forecast_tasks), 1), "seconds")
), file = progress_file, append = TRUE)

# Stop cluster
stopCluster(cl)

cat("\n✓ Parallel forecasts complete!\n")
cat("Total time:", round(total_time, 1), "minutes\n")
cat("Average time per forecast:", round(as.numeric(total_time) * 60 / nrow(forecast_tasks), 1), "seconds\n")

# =============================================================================
# PROCESS RESULTS
# =============================================================================

cat("\n=== PROCESSING RESULTS ===\n")

# Extract successful forecasts
forecasts_rolling <- list()
failed_forecasts <- list()

for (res in results_list) {
  if (res$status == "success") {
    forecasts_rolling[[res$key]] <- res$result
  } else {
    failed_forecasts[[length(failed_forecasts) + 1]] <- res
  }
}

cat("Successful forecasts:", length(forecasts_rolling), "\n")
cat("Failed/skipped forecasts:", length(failed_forecasts), "\n")

if (length(failed_forecasts) > 0) {
  cat("\nFailure summary:\n")
  failure_table <- table(sapply(failed_forecasts, function(x) x$status))
  print(failure_table)
}

cat("Finished at:", format(end_time, "%Y-%m-%d %H:%M:%S"), "\n\n")

# =============================================================================
# EXTRACT RESULTS
# =============================================================================

cat("=== EXTRACTING RESULTS ===\n")

extract_forecast_summary <- function(forecasts_list, dt_reg) {
  
  results <- rbindlist(lapply(names(forecasts_list), function(key) {
    
    # Parse key: "2017-01-31_H1"
    parts <- strsplit(key, "_H")[[1]]
    origin_date <- as.IDate(parts[1])
    horizon <- as.numeric(parts[2])
    
    # Calculate target date
    target_date <- origin_date %m+% months(horizon)
    
    # Find closest actual date
    if (!target_date %in% dt_reg$Date) {
      dt_reg[, date_diff := abs(as.numeric(Date - target_date))]
      target_date <- dt_reg[date_diff == min(date_diff), Date][1]
      dt_reg[, date_diff := NULL]
    }
    
    target_idx <- dt_reg[Date == target_date, unique(t_idx)]
    
    if (length(target_idx) == 0 || is.na(target_idx)) {
      return(NULL)
    }
    
    actual_logy <- dt_reg[t_idx == target_idx, logy]
    actual_cases <- dt_reg[t_idx == target_idx, Cases]
    region <- dt_reg[t_idx == target_idx, Region]
    
    forecasts <- forecasts_list[[key]]
    
    # Loop through regions
    rbindlist(lapply(names(forecasts), function(reg) {
      region_forecasts <- forecasts[[reg]]
      
      rbindlist(lapply(names(region_forecasts), function(model) {
        samples <- region_forecasts[[model]]
        q <- quantile(samples, probs = c(0.025, 0.25, 0.5, 0.75, 0.975), na.rm = TRUE)
        
        # Get actual values for this region
        reg_idx <- which(region == reg)
        if (length(reg_idx) == 0) return(NULL)
        
        data.table(
          Region = reg,
          Origin_Date = origin_date,
          Target_Date = target_date,
          Horizon = horizon,
          Model = model,
          Median_logy = q["50%"],
          Lower95_logy = q["2.5%"],
          Upper95_logy = q["97.5%"],
          Lower50_logy = q["25%"],
          Upper50_logy = q["75%"],
          Median_cases = exp(q["50%"]) - 1,
          Lower95_cases = exp(q["2.5%"]) - 1,
          Upper95_cases = exp(q["97.5%"]) - 1,
          Lower50_cases = exp(q["25%"]) - 1,
          Upper50_cases = exp(q["75%"]) - 1,
          Actual_logy = actual_logy[reg_idx],
          Actual_cases = actual_cases[reg_idx],
          Error = q["50%"] - actual_logy[reg_idx],
          Abs_Error = abs(q["50%"] - actual_logy[reg_idx]),
          Coverage_95 = between(actual_logy[reg_idx], q["2.5%"], q["97.5%"]),
          Coverage_50 = between(actual_logy[reg_idx], q["25%"], q["75%"])
        )
      }))
    }))
  }))
  
  return(results)
}

all_results <- extract_forecast_summary(forecasts_rolling, dt_reg)

cat("Extracted", nrow(all_results), "result rows\n\n")

# =============================================================================
# PERFORMANCE METRICS
# =============================================================================

cat("=== OVERALL PERFORMANCE BY MODEL ===\n")
performance_summary <- all_results[, .(
  MAE = round(mean(Abs_Error, na.rm = TRUE), 3),
  RMSE = round(sqrt(mean(Error^2, na.rm = TRUE)), 3),
  Bias = round(mean(Error, na.rm = TRUE), 3),
  Coverage_95 = round(mean(Coverage_95, na.rm = TRUE) * 100, 1),
  Coverage_50 = round(mean(Coverage_50, na.rm = TRUE) * 100, 1),
  N = .N
), by = .(Model)]

setorder(performance_summary, MAE)
print(performance_summary)

cat("\n=== PERFORMANCE BY HORIZON ===\n")
performance_by_horizon <- all_results[Model == "Ensemble", .(
  MAE = round(mean(Abs_Error, na.rm = TRUE), 3),
  RMSE = round(sqrt(mean(Error^2, na.rm = TRUE)), 3),
  Bias = round(mean(Error, na.rm = TRUE), 3),
  Coverage_95 = round(mean(Coverage_95, na.rm = TRUE) * 100, 1),
  N = .N
), by = Horizon]

setorder(performance_by_horizon, Horizon)
print(performance_by_horizon)

cat("\n=== PERFORMANCE BY MODEL AND HORIZON ===\n")
performance_model_horizon <- all_results[, .(
  MAE = round(mean(Abs_Error, na.rm = TRUE), 3),
  RMSE = round(sqrt(mean(Error^2, na.rm = TRUE)), 3),
  Coverage_95 = round(mean(Coverage_95, na.rm = TRUE) * 100, 1),
  N = .N
), by = .(Model, Horizon)]

setorder(performance_model_horizon, Horizon, MAE)
print(performance_model_horizon)

cat("\n=== PERFORMANCE BY REGION (Ensemble only) ===\n")
performance_by_region <- all_results[Model == "Ensemble", .(
  MAE = round(mean(Abs_Error, na.rm = TRUE), 3),
  RMSE = round(sqrt(mean(Error^2, na.rm = TRUE)), 3),
  Coverage_95 = round(mean(Coverage_95, na.rm = TRUE) * 100, 1),
  N = .N
), by = Region]

setorder(performance_by_region, MAE)
print(performance_by_region)

# =============================================================================
# VISUALIZATION
# =============================================================================

cat("\n=== CREATING VISUALIZATIONS ===\n")

# Color palette
colors <- list(
  ensemble = "#2E86AB",
  sarima = "#E63946",
  ets = "#A8DADC",
  gam_full = "#F1A208",
  gam_climate = "#06FFA5",
  gam_seasonal = "#A23B72",
  snaive = "#E9C46A",
  actual = "#000000",
  train = "#808080",
  h1 = "#E63946",
  h3 = "#F1A208",
  h6 = "#2E86AB"
)

# Prepare historical data
hist_data <- dt_reg[, .(Date, Cases, Region)]
train_data <- dt_reg[Date <= initial_train_end, .(Date, Cases, Region)]

# =============================================================================
# PLOT 1: FORECAST BY HORIZON - ALL REGIONS
# =============================================================================

p1 <- ggplot() +
  # Training period
  geom_line(data = train_data, aes(x = Date, y = Cases, group = Region), 
            color = colors$train, linewidth = 0.5, alpha = 0.3) +
  # Actual values
  geom_line(data = hist_data[Date > initial_train_end], 
            aes(x = Date, y = Cases, group = Region), 
            color = colors$actual, linewidth = 0.6, alpha = 0.4) +
  # Forecasts by horizon
  geom_line(data = all_results[Model == "Ensemble" & Horizon == 1], 
            aes(x = Target_Date, y = Median_cases, color = "H=1", group = Region),
            linewidth = 0.8, alpha = 0.6) +
  geom_line(data = all_results[Model == "Ensemble" & Horizon == 3], 
            aes(x = Target_Date, y = Median_cases, color = "H=3", group = Region),
            linewidth = 0.8, alpha = 0.6) +
  geom_line(data = all_results[Model == "Ensemble" & Horizon == 6], 
            aes(x = Target_Date, y = Median_cases, color = "H=6", group = Region),
            linewidth = 0.8, alpha = 0.6) +
  geom_vline(xintercept = initial_train_end, 
             linetype = "dashed", color = "gray20", linewidth = 1) +
  scale_color_manual(values = c("H=1" = colors$h1, 
                                "H=3" = colors$h3, 
                                "H=6" = colors$h6)) +
  labs(title = "Rolling Multi-Horizon Dengue Forecasts (All Regions)",
       subtitle = "Ensemble model | 1, 3, and 6-month ahead predictions",
       x = "Date", y = "Dengue Cases", color = "Horizon") +
  theme_minimal(base_size = 13) +
  theme(legend.position = "bottom",
        plot.title = element_text(face = "bold", size = 15))

# =============================================================================
# PLOT 2: MODEL COMPARISON (H=1 only for clarity)
# =============================================================================

p2 <- ggplot() +
  geom_line(data = train_data, aes(x = Date, y = Cases, group = Region), 
            color = colors$train, linewidth = 0.5, alpha = 0.3) +
  geom_line(data = hist_data[Date > initial_train_end], 
            aes(x = Date, y = Cases, group = Region), 
            color = colors$actual, linewidth = 0.6, alpha = 0.4) +
  geom_line(data = all_results[Model == "Ensemble" & Horizon == 1], 
            aes(x = Target_Date, y = Median_cases, color = "Ensemble", group = Region),
            linewidth = 1) +
  geom_line(data = all_results[Model == "SARIMA" & Horizon == 1], 
            aes(x = Target_Date, y = Median_cases, color = "SARIMA", group = Region),
            linewidth = 0.7, alpha = 0.7) +
  geom_line(data = all_results[Model == "GAM_Full" & Horizon == 1], 
            aes(x = Target_Date, y = Median_cases, color = "GAM Full", group = Region),
            linewidth = 0.7, alpha = 0.7) +
  geom_vline(xintercept = initial_train_end, 
             linetype = "dashed", color = "gray20", linewidth = 1) +
  scale_color_manual(values = c("Ensemble" = colors$ensemble,
                                "SARIMA" = colors$sarima,
                                "GAM Full" = colors$gam_full)) +
  labs(title = "Multi-Model Comparison (1-Month Ahead)",
       subtitle = "All regions shown",
       x = "Date", y = "Dengue Cases", color = "Model") +
  theme_minimal(base_size = 13) +
  theme(legend.position = "bottom",
        plot.title = element_text(face = "bold", size = 15))

# =============================================================================
# PLOT 3: PERFORMANCE BY HORIZON
# =============================================================================

p3a <- ggplot(performance_by_horizon, aes(x = factor(Horizon), y = MAE)) +
  geom_col(fill = colors$ensemble, width = 0.6) +
  geom_text(aes(label = sprintf("%.3f", MAE)), 
            vjust = -0.5, size = 4) +
  labs(title = "MAE by Forecast Horizon (Ensemble)",
       subtitle = "Error increases with horizon",
       x = "Horizon (months)", y = "MAE (log scale)") +
  theme_minimal(base_size = 12)

p3b <- ggplot(performance_by_horizon, aes(x = factor(Horizon), y = Coverage_95)) +
  geom_col(fill = "#2A9D8F", width = 0.6) +
  geom_hline(yintercept = 95, linetype = "dashed", color = "red", linewidth = 1) +
  geom_text(aes(label = sprintf("%.1f%%", Coverage_95)), 
            vjust = -0.5, size = 4) +
  ylim(0, 100) +
  labs(title = "95% PI Coverage by Horizon",
       subtitle = "Target = 95%",
       x = "Horizon (months)", y = "Coverage (%)") +
  theme_minimal(base_size = 12)

# =============================================================================
# PLOT 4: MODEL PERFORMANCE COMPARISON
# =============================================================================

p4a <- ggplot(performance_summary, 
              aes(x = reorder(Model, MAE), y = MAE)) +
  geom_col(fill = colors$ensemble, width = 0.7) +
  geom_text(aes(label = sprintf("%.3f", MAE)), 
            hjust = -0.1, size = 3.5) +
  coord_flip() +
  labs(title = "Mean Absolute Error by Model",
       subtitle = "Averaged across all horizons",
       x = NULL, y = "MAE (log scale)") +
  theme_minimal(base_size = 12)

p4b <- ggplot(performance_summary, 
              aes(x = reorder(Model, -Coverage_95))) +
  geom_col(aes(y = Coverage_95), fill = "#2A9D8F", width = 0.7) +
  geom_hline(yintercept = 95, linetype = "dashed", color = "red", linewidth = 1) +
  geom_text(aes(y = Coverage_95, label = sprintf("%.1f%%", Coverage_95)), 
            hjust = -0.1, size = 3.5) +
  coord_flip() +
  ylim(0, 105) +
  labs(title = "95% PI Coverage by Model",
       x = NULL, y = "Coverage (%)") +
  theme_minimal(base_size = 12)

# =============================================================================
# PLOT 5: PERFORMANCE HEATMAP (Model x Horizon)
# =============================================================================

p5 <- ggplot(performance_model_horizon, 
             aes(x = factor(Horizon), y = Model, fill = MAE)) +
  geom_tile(color = "white", linewidth = 1) +
  geom_text(aes(label = sprintf("%.3f", MAE)), size = 3.5, color = "white") +
  scale_fill_gradient(low = "#06FFA5", high = "#E63946") +
  labs(title = "MAE Heatmap: Model × Horizon",
       subtitle = "Darker = higher error",
       x = "Horizon (months)", y = NULL, fill = "MAE") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "right")

# =============================================================================
# PLOT 6: REGIONAL PERFORMANCE
# =============================================================================

p6 <- ggplot(performance_by_region, 
             aes(x = reorder(Region, MAE), y = MAE)) +
  geom_col(fill = colors$gam_full, width = 0.7) +
  geom_text(aes(label = sprintf("%.3f", MAE)), 
            hjust = -0.1, size = 2.5) +
  coord_flip() +
  labs(title = "Ensemble Performance by Region",
       subtitle = "Averaged across all horizons",
       x = NULL, y = "MAE (log scale)") +
  theme_minimal(base_size = 11)

# =============================================================================
# PLOT 7: ERROR OVER TIME BY HORIZON
# =============================================================================

p7 <- ggplot(all_results[Model == "Ensemble"], 
             aes(x = Target_Date, y = Error, color = factor(Horizon))) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "gray40") +
  geom_point(alpha = 0.4, size = 1) +
  geom_smooth(se = FALSE, linewidth = 1) +
  geom_vline(xintercept = initial_train_end, 
             linetype = "dashed", color = "gray20") +
  scale_color_manual(values = c("1" = colors$h1, 
                                "3" = colors$h3, 
                                "6" = colors$h6)) +
  labs(title = "Forecast Errors Over Time (Ensemble)",
       subtitle = "Trend lines by horizon",
       x = "Target Date", y = "Forecast Error (log scale)", 
       color = "Horizon") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "bottom")

# =============================================================================
# COMBINE AND SAVE
# =============================================================================

# Main figure
main_figure <- (p1 / p2) | (p3a / p4a)
main_figure <- main_figure + 
  plot_annotation(
    title = "Rolling Multi-Horizon Dengue Forecasts (2017 onwards) - PARALLEL",
    subtitle = paste0("Training: 2015-2016 | Rolling monthly | Completed in ", 
                      round(total_time, 1), " minutes using ", n_cores, " cores"),
    theme = theme(plot.title = element_text(size = 18, face = "bold"),
                  plot.subtitle = element_text(size = 12, color = "gray40"))
  )

# Technical supplement
technical_figure <- (p3a | p3b) / (p4a | p4b) / (p5 | p6)
technical_figure <- technical_figure +
  plot_annotation(
    title = "Rolling Forecast Performance Evaluation",
    theme = theme(plot.title = element_text(size = 16, face = "bold"))
  )

# Display
print(main_figure)
print(technical_figure)

# Save
ggsave("parallel_rolling_01_main_figure.png", main_figure, 
       width = 16, height = 10, dpi = 300)
ggsave("parallel_rolling_02_technical.png", technical_figure, 
       width = 14, height = 14, dpi = 300)
ggsave("parallel_rolling_03_by_horizon.png", p1, width = 14, height = 7, dpi = 300)
ggsave("parallel_rolling_04_model_comparison.png", p2, width = 14, height = 7, dpi = 300)
ggsave("parallel_rolling_05_performance_horizon.png", (p3a | p3b), 
       width = 12, height = 5, dpi = 300)
ggsave("parallel_rolling_06_performance_model.png", (p4a | p4b), 
       width = 12, height = 5, dpi = 300)
ggsave("parallel_rolling_07_heatmap.png", p5, width = 10, height = 6, dpi = 300)
ggsave("parallel_rolling_08_regional.png", p6, width = 10, height = 8, dpi = 300)
ggsave("parallel_rolling_09_errors_time.png", p7, width = 12, height = 6, dpi = 300)

# Export results
fwrite(performance_summary, "parallel_rolling_performance_summary.csv")
fwrite(performance_by_horizon, "parallel_rolling_performance_by_horizon.csv")
fwrite(performance_model_horizon, "parallel_rolling_performance_model_horizon.csv")
fwrite(performance_by_region, "parallel_rolling_performance_by_region.csv")
fwrite(all_results, "parallel_rolling_detailed_results.csv")

cat("\n✓ All parallel rolling forecasts complete!\n")
cat("Speedup: Using", n_cores, "cores\n")
cat("Files saved with 'parallel_rolling_' prefix\n")
cat("Check 'forecast_progress.txt' for detailed execution log\n")