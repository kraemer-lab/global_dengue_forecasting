# ==============================================================================
# GAM-based Dengue Forecasting for Brazil
# Direct multi-horizon forecasting with climate covariates
# ==============================================================================
library(data.table)
library(mgcv)
library(ncdf4)
#library(terra)
library(lubridate)
#library(ggplot2)
library(zoo)

# ==============================================================================
# HELPER FUNCTIONS
# ==============================================================================

# Get end-of-month date
get_eom <- function(x) {
    if (is.character(x)) x <- as.Date(paste0(x, "-01"))
    ceiling_date(x, "month") - days(1)
}

# Process standard NetCDF files (2D: Region x Time)
process_nc <- function(file_path, var_prefix = "") {
    nc <- nc_open(file_path)
    on.exit(nc_close(nc))

    # Identify dimensions
    dnames <- names(nc$dim)
    t_dim <- if ("time" %in% dnames) "time" else "month"
    r_dim <- if ("region" %in% dnames) "region" else "mun"

    # Extract time
    t_vals <- ncvar_get(nc, t_dim)
    t_units <- ncatt_get(nc, t_dim, "units")$value

    # Time parsing
    if (is.null(t_units)) {
        dates <- as.Date(paste0("2000-", t_vals, "-01"))
    } else {
        t_units_clean <- tolower(trimws(t_units))
        if (grepl("since", t_units_clean)) {
            parts <- strsplit(t_units_clean, " since ")[[1]]
            origin_str <- parts[2]
            if (grepl("second", parts[1])) {
                dates <- as.Date(as.POSIXct(t_vals, origin = origin_str, tz = "UTC"))
            } else {
                dates <- as.Date(t_vals, origin = origin_str)
            }
        } else {
            dates <- as.Date(t_vals, origin = "1970-01-01")
        }
    }
    dates <- get_eom(dates)

    # Extract regions
    regions <- ncvar_get(nc, r_dim)

    # Create grid
    dt_out <- CJ(Date = dates, Region = regions, sorted = FALSE)
    n_dates <- length(dates)
    n_regions <- length(regions)

    # Extract variables
    for (v in names(nc$var)) {
        if (!v %in% dnames) {
            val <- ncvar_get(nc, v)
            val_dims <- dim(val)

            if (!is.null(val_dims) && length(val_dims) == 2) {
                var_dim_names <- sapply(nc$var[[v]]$dim, function(x) x$name)
                if (var_dim_names[1] == t_dim) {
                    val <- t(val)
                }
                dt_out[, (paste0(var_prefix, v)) := as.vector(val)]
            } else if (is.null(val_dims) || length(val_dims) == 1) {
                if (length(val) == n_regions) {
                    dt_out[, (paste0(var_prefix, v)) := rep(as.vector(val), times = n_dates)]
                } else if (length(val) == n_dates) {
                    dt_out[, (paste0(var_prefix, v)) := rep(as.vector(val), each = n_regions)]
                }
            }
        }
    }
    return(dt_out)
}

# ==============================================================================
# DATA LOADING AND PREPARATION
# ==============================================================================

load_and_merge_data <- function(data_dir = "../Dengue/data") {
    # Load epidemiological data
    dt_epi <- data.table(read.csv(file.path(data_dir, "BRA_epi_training.csv")))
    dt_epi[, Date := get_eom(Month)]
    dt_epi[, Month := NULL]

    # Load covariates
    dt_pop <- process_nc(file.path(data_dir, "BRA-population.zs.nc"), var_prefix = "")
    dt_gdp <- process_nc(file.path(data_dir, "BRA-gdp_pc.zs.nc"), var_prefix = "gdp_")
    dt_climate <- process_nc(file.path(data_dir, "BRA-reanalysis_monthly.zs.nc"), var_prefix = "reanalysis_")
    dt_spe <- process_nc(file.path(data_dir, "BRA-spe06.zs.nc"), var_prefix = "")

    # Merge
    dt_final <- dt_epi
    dt_final[, Region := as.integer(Region)]

    tables_to_merge <- list(dt_pop, dt_gdp, dt_climate, dt_spe)
    for (tbl in tables_to_merge) {
        if (!is.null(tbl)) {
            if ("Region" %in% names(tbl)) tbl[, Region := as.integer(Region)]
            dt_final <- merge(dt_final, tbl, by = c("Region", "Date"), all.x = TRUE)
        }
    }

    setorder(dt_final, Region, Date)

    # Handle missing population values
    dt_final[, pop_count := zoo::na.approx(pop_count, maxgap = Inf, na.rm = FALSE), by = Region]
    dt_final[, pop_count := zoo::na.locf(pop_count, na.rm = FALSE), by = Region]
    dt_final[, pop_count := zoo::na.locf(pop_count, fromLast = TRUE, na.rm = FALSE), by = Region]

    dt_final[, pop_density := zoo::na.approx(pop_density, maxgap = Inf, na.rm = FALSE), by = Region]
    dt_final[, pop_density := zoo::na.locf(pop_density, na.rm = FALSE), by = Region]
    dt_final[, pop_density := zoo::na.locf(pop_density, fromLast = TRUE, na.rm = FALSE), by = Region]

    # Create target variable
    dt_final[, log_cases := log1p(Cases)]
    dt_final[, month_num := month(Date)]

    return(dt_final)
}

# ==============================================================================
# GAM FORECASTING FUNCTIONS
# ==============================================================================

# Fit GAM for a single horizon
fit_gam_horizon <- function(train_data, horizon, k_smooth = 5, k_seasonal = 12) {
    target_col <- paste0("target_", horizon, "m")

    # Filter valid training data
    train_subset <- train_data[!is.na(get(target_col))]

    if (nrow(train_subset) < 24) {
        warning("Insufficient training data (n < 24)")
        return(NULL)
    }

    # Fit GAM
    fit <- tryCatch(
        {
            gam(
                as.formula(paste0(
                    target_col, " ~ s(log_cases, k=", k_smooth, ") + ",
                    "s(reanalysis_t2m, k=", k_smooth, ") + ",
                    "s(reanalysis_rh, k=", k_smooth, ") + ",
                    "s(reanalysis_tp, k=", k_smooth, ") + ",
                    "s(month_num, bs='cc', k=", k_seasonal, ")"
                )),
                data = train_subset,
                method = "REML",
                family = gaussian()
            )
        },
        error = function(e) {
            warning("GAM fitting failed: ", e$message)
            return(NULL)
        }
    )

    return(fit)
}

# Generate predictions for a single forecast
forecast_gam <- function(models, new_data, cutoff_date, horizons = c(1, 3, 6)) {
    predictions <- list()

    for (h in horizons) {
        model_key <- paste0("h", h)
        if (!is.null(models[[model_key]])) {
            pred <- predict(models[[model_key]], newdata = new_data, type = "response", se.fit = TRUE)

            predictions[[paste0("h", h)]] <- list(
                horizon = h,
                target_date = get_eom(cutoff_date %m+% months(h)),
                mean = pred$fit,
                se = pred$se.fit
            )
        }
    }

    return(predictions)
}

# ==============================================================================
# ROLLING ORIGIN FORECASTING
# ==============================================================================

rolling_forecast <- function(dt_data, region_ids, forecast_dates, horizons = c(1, 3, 6)) {
    all_forecasts <- list()

    for (region_id in region_ids) {
        dt_region <- copy(dt_data[Region == region_id][order(Date)])
        if (nrow(dt_region) == 0) next

        # Create lagged targets using data.table::shift
        for (h in horizons) {
            target_col <- paste0("target_", h, "m")
            dt_region[, (target_col) := data.table::shift(log_cases, n = h, type = "lead")]
        }

        for (cutoff in forecast_dates) {
            cutoff_date <- as.Date(cutoff)

            # Training data: up to cutoff
            dt_train <- dt_region[Date <= cutoff_date]

            # Check minimum training data
            if (nrow(dt_train) < 24) next

            # Fit models for each horizon
            models <- list()
            for (h in horizons) {
                models[[paste0("h", h)]] <- fit_gam_horizon(dt_train, h)
            }

            # Generate forecasts
            new_data <- dt_region[Date == cutoff_date]
            if (nrow(new_data) == 0) next

            preds <- forecast_gam(models, new_data, cutoff_date, horizons)

            # Store results
            for (pred in preds) {
                # Get observed value
                obs_row <- dt_region[Date == pred$target_date]
                obs_val <- if (nrow(obs_row) > 0) obs_row$log_cases else NA_real_

                all_forecasts[[length(all_forecasts) + 1]] <- data.table(
                    Region = region_id,
                    forecast_date = cutoff_date,
                    target_date = pred$target_date,
                    horizon = pred$horizon,
                    predicted = pred$mean,
                    se = pred$se,
                    observed = obs_val
                )
            }
        }
    }

    if (!length(all_forecasts)) return(data.table())
    return(rbindlist(all_forecasts))
}

cat("Loading data...\n")
dt_data <- load_and_merge_data()

cat("Data dimensions:", nrow(dt_data), "rows,", ncol(dt_data), "columns\n")
cat("Regions:", length(unique(dt_data$Region)), "\n")
cat("Date range:", as.character(range(dt_data$Date)), "\n")

# Select test region(s) and dates
test_region <- unique(dt_data$Region[substr(dt_data$Region, 1, 2) == "28"]) # All of Sergipe state
test_region <- test_region[1:5] # first 5 municipalities

forecast_dates <- unique(dt_data[year(Date) %in% c(2021, 2022)]$Date)

cat("\nRunning forecasts for region(s):", paste(test_region, collapse = ", "), "...\n")
cat("Number of forecast dates:", length(forecast_dates), "\n")

# Run rolling forecasts
results <- rolling_forecast(dt_data, test_region, forecast_dates, horizons = c(1, 3, 6))

cat("\nForecasting complete!\n")
cat("Total forecasts generated:", nrow(results), "\n")

# Calculate simple metrics
results[, residual := predicted - observed]
results[, abs_error := abs(residual)]

metrics <- results[!is.na(observed), .(
  MAE = mean(abs_error),
  RMSE = sqrt(mean(residual^2)),
  R2 = cor(predicted, observed)^2,
  n = .N
), by = horizon]

cat("\nPerformance by horizon:\n")
print(metrics)

results = list(forecasts = results, metrics = metrics, data = dt_data)
results
