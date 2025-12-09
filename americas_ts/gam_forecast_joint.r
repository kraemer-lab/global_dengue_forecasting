# ==============================================================================
# GAM-based Dengue Forecasting (Joint Model Across Regions)
# Direct multi-horizon forecasting with climate covariates
# ==============================================================================
library(data.table)
library(mgcv)
library(ncdf4)
library(lubridate)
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
# GAM FORECASTING FUNCTIONS (JOINT MODEL)
# ==============================================================================

# Fit GAM for a single horizon using pooled data across regions
fit_gam_horizon <- function(train_data, horizon, k_smooth = 5, k_seasonal = 12) {
    target_col <- paste0("target_", horizon, "m")

    # Filter valid training data
    train_subset <- train_data[!is.na(get(target_col))]

    if (nrow(train_subset) < 24) {
        warning("Insufficient training data (n < 24)")
        return(NULL)
    }

    # Fit GAM with region random effect
    fit <- tryCatch(
        {
            gam(
                as.formula(paste0(
                    target_col, " ~ s(log_cases, k=", k_smooth, ") + ",
                    "s(reanalysis_t2m, k=", k_smooth, ") + ",
                    "s(reanalysis_rh, k=", k_smooth, ") + ",
                    "s(reanalysis_tp, k=", k_smooth, ") + ",
                    "s(month_num, bs='cc', k=", k_seasonal, ") + ",
                    "s(Region_f, bs='re')"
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

# Generate predictions for all regions at a single forecast date
forecast_gam <- function(models, new_data, cutoff_date, horizons = c(1, 3, 6)) {
    predictions <- list()

    for (h in horizons) {
        model_key <- paste0("h", h)
        if (!is.null(models[[model_key]])) {
            pred <- predict(models[[model_key]], newdata = new_data, type = "response", se.fit = TRUE)

            predictions[[length(predictions) + 1]] <- data.table(
                Region = new_data$Region,
                forecast_date = cutoff_date,
                target_date = get_eom(cutoff_date %m+% months(h)),
                horizon = h,
                predicted = pred$fit,
                se = pred$se.fit
            )
        }
    }

    if (!length(predictions)) return(data.table())
    return(rbindlist(predictions))
}

# ==============================================================================
# ROLLING ORIGIN FORECASTING (JOINT MODEL)
# ==============================================================================

rolling_forecast <- function(dt_data, region_ids, forecast_dates, horizons = c(1, 3, 6)) {
    dt_subset <- copy(dt_data[Region %in% region_ids])
    if (nrow(dt_subset) == 0) return(data.table())

    setorder(dt_subset, Region, Date)
    dt_subset[, Region_f := factor(Region)]

    # Create lagged targets by region
    for (h in horizons) {
        target_col <- paste0("target_", h, "m")
        dt_subset[, (target_col) := data.table::shift(log_cases, n = h, type = "lead"), by = Region]
    }

    # Precompute observed lookup for joins
    obs_lookup <- dt_subset[, .(Region, target_date = Date, observed = log_cases)]

    all_forecasts <- list()

    for (cutoff in forecast_dates) {
        cutoff_date <- as.Date(cutoff)

        # Training data: up to cutoff
        dt_train <- dt_subset[Date <= cutoff_date]

        # Check minimum training data
        if (nrow(dt_train) < 24) next

        # Fit models for each horizon (single joint model per horizon)
        models <- list()
        for (h in horizons) {
            models[[paste0("h", h)]] <- fit_gam_horizon(dt_train, h)
        }

        # Generate forecasts for all regions on this cutoff
        new_data <- dt_subset[Date == cutoff_date]
        if (nrow(new_data) == 0) next

        preds_dt <- forecast_gam(models, new_data, cutoff_date, horizons)
        if (nrow(preds_dt) == 0) next

        # Attach observed values where available
        preds_dt <- merge(preds_dt, obs_lookup, by = c("Region", "target_date"), all.x = TRUE, sort = FALSE)

        all_forecasts[[length(all_forecasts) + 1]] <- preds_dt
    }

    if (!length(all_forecasts)) return(data.table())
    return(rbindlist(all_forecasts, use.names = TRUE))
}

cat("Loading data...\n")
dt_data <- load_and_merge_data()

cat("Data dimensions:", nrow(dt_data), "rows,", ncol(dt_data), "columns\n")
cat("Regions:", length(unique(dt_data$Region)), "\n")
cat("Date range:", as.character(range(dt_data$Date)), "\n")

# Select test region(s) and dates
test_region <- unique(dt_data$Region)[1:3]
forecast_dates <- unique(dt_data[year(Date) %in% c(2021, 2022)]$Date)

cat("\nRunning joint forecasts for region(s):", paste(test_region, collapse = ", "), "...\n")
cat("Number of forecast dates:", length(forecast_dates), "\n")

# Run rolling forecasts (joint model)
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
