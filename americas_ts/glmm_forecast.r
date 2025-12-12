# ==============================================================================
# GLMM (glmmTMB) Dengue Forecasting - Joint Model Across Regions
# Direct multi-horizon forecasting with climate covariates
# ==============================================================================
library(data.table)
library(glmmTMB)
library(ncdf4)
library(lubridate)
library(zoo)
library(splines)

# ==============================================================================
# HELPER FUNCTIONS
# ==============================================================================
source("R/functions_data.R")
source("R/load_and_merge_processed.R")

# ==============================================================================
# GLMMTMB FORECASTING FUNCTIONS (JOINT MODEL)
# ==============================================================================

add_ns_columns <- function(data, var, df, prefix, boundary = NULL, knots = NULL) {
    x <- data[[var]]
    x_finite <- x[is.finite(x)]

    if (is.null(boundary)) boundary <- range(x_finite, na.rm = TRUE)

    # Handle degenerate case where all values are identical
    if (boundary[1] == boundary[2]) {
        mat <- matrix(0, nrow = nrow(data), ncol = 1)
        colnames(mat) <- paste0(prefix, "1")
        data_out <- cbind(data, as.data.frame(mat))
        return(list(data = data_out, boundary = boundary, knots = NULL))
    }

    df_eff <- df

    if (is.null(knots)) {
        # Lower effective df if data have limited unique values
        df_eff <- min(df, max(1L, length(unique(x_finite)) - 1L))

        if (df_eff > 1L) {
            # Interior knots from inner quantiles to stay off the boundaries
            n_int <- df_eff - 1L
            probs <- if (n_int == 1L) 0.5 else seq(0.1, 0.9, length.out = n_int)
            knots <- unique(quantile(x_finite, probs, na.rm = TRUE, names = FALSE))
        } else {
            knots <- NULL
        }
    }

    # Replace non-finite values temporarily for ns() computation
    x_clean <- x
    non_finite_idx <- !is.finite(x)
    if (any(non_finite_idx)) {
        x_clean[non_finite_idx] <- mean(x_finite)
    }

    ns_obj <- ns(x_clean, df = df_eff, Boundary.knots = boundary, knots = knots)
    knots_used <- attr(ns_obj, "knots")
    mat <- as.matrix(ns_obj)
    colnames(mat) <- paste0(prefix, seq_len(ncol(mat)))
    data_out <- cbind(data, as.data.frame(mat))
    list(
        data = data_out,
        boundary = boundary,
        knots = knots_used
    )
}

add_spline_features <- function(data, df_smooth, ns_meta = NULL) {
    data_out <- copy(data)
    data_out[, month_sin := sin(2 * pi * month_num / 12)]
    data_out[, month_cos := cos(2 * pi * month_num / 12)]

    if (is.null(ns_meta)) ns_meta <- list()

    add_one <- function(data_in, var, prefix, meta_in, df_override = df_smooth) {
        res <- add_ns_columns(
            data_in, var, df = df_override, prefix = prefix,
            boundary = meta_in$boundary, knots = meta_in$knots
        )
        meta_out <- list(boundary = res$boundary, knots = res$knots, prefix = prefix)
        list(data = res$data, meta = meta_out)
    }

    # Use a slightly simpler spline for log_cases to avoid rank issues
    df_log <- max(1L, df_smooth - 1L)
    res_log <- add_one(data_out, "log_cases", "log_cases_s", ns_meta[["log_cases"]], df_override = df_log)
    res_t2m <- add_one(res_log$data, "reanalysis_t2m", "t2m_s", ns_meta[["reanalysis_t2m"]])
    
    # Add lagged temperature term (1- and 2-month back) with same df as contemporaneous
    res_t2m_l1 <- add_one(res_t2m$data, "reanalysis_t2m_l1", "t2m_l1_s", ns_meta[["reanalysis_t2m_l1"]])
    res_t2m_l2 <- add_one(res_t2m$data, "reanalysis_t2m_l2", "t2m_l2_s", ns_meta[["reanalysis_t2m_l2"]])
    res_rh  <- add_one(res_t2m_l1$data, "reanalysis_rh", "rh_s", ns_meta[["reanalysis_rh"]])
    res_tp  <- add_one(res_rh$data,      "reanalysis_tp", "tp_s", ns_meta[["reanalysis_tp"]])

    meta_final <- list(
        log_cases = res_log$meta,
        reanalysis_t2m = res_t2m$meta,
        reanalysis_t2m_l1 = res_t2m_l1$meta,
        reanalysis_rh = res_rh$meta,
        reanalysis_tp = res_tp$meta
    )

    list(data = res_tp$data, ns_meta = meta_final)
}

fit_glmm_horizon <- function(train_data, horizon, k_smooth = 3, k_seasonal = 12) {
    target_col <- paste0("log_cases_", horizon, "m")
    train_subset <- train_data[!is.na(get(target_col))]
    train_subset <- train_subset[complete.cases(
      log_cases, reanalysis_t2m, reanalysis_t2m_l1, reanalysis_t2m_l2, ssta,
      reanalysis_rh, reanalysis_tp, month_num)]

    if (nrow(train_subset) < 24) {
        warning("Insufficient training data (n < 24)")
        return(NULL)
    }

    df_smooth <- max(1, k_smooth - 1)
    region_levels <- levels(train_subset$Region_f)

    spline_res <- add_spline_features(train_subset, df_smooth)
    train_spline <- spline_res$data

    ns_cols <- unlist(lapply(
        c("log_cases_s", "t2m_s", "t2m_l1_s", "rh_s", "tp_s", "ssta"),
        function(p) grep(paste0("^", p), names(train_spline), value = TRUE)
    ))
    rhs <- c(ns_cols, "month_sin", "month_cos", "(1|Region_f)")
    fmla <- as.formula(paste(target_col, "~", paste(rhs, collapse = " + ")))

    fit <- tryCatch(
        {
            glmmTMB(formula = fmla, data = train_spline, family = gaussian())
        },
        error = function(e) {
            warning("GLMM fitting failed: ", e$message)
            return(NULL)
        }
    )

    if (is.null(fit)) return(NULL)

    list(
        fit = fit,
        ns_meta = spline_res$ns_meta,
        region_levels = region_levels,
        df_smooth = df_smooth
    )
}

forecast_glmm <- function(models, new_data, cutoff_date, horizons = c(1, 3, 6)) {
    predictions <- list()

    for (h in horizons) {
        model_key <- paste0("h", h)
        model_info <- models[[model_key]]
        if (is.null(model_info)) next

        nd <- copy(new_data)
        nd[, Region_f := factor(Region, levels = model_info$region_levels)]

        spline_nd <- add_spline_features(nd, model_info$df_smooth, ns_meta = model_info$ns_meta)$data

        pred <- tryCatch(
            predict(model_info$fit, newdata = spline_nd, se.fit = TRUE, allow.new.levels = TRUE),
            error = function(e) {
                warning("Prediction failed for horizon ", h, ": ", e$message)
                return(NULL)
            }
        )
        if (is.null(pred)) next

        predictions[[length(predictions) + 1]] <- data.table(
            Region = nd$Region,
            forecast_date = cutoff_date,
            target_date = get_eom(cutoff_date %m+% months(h)),
            horizon = h,
            predicted = as.numeric(pred$fit),
            se = as.numeric(pred$se.fit)
        )
    }

    if (!length(predictions)) return(data.table())
    return(rbindlist(predictions))
}

# ==============================================================================
# ROLLING ORIGIN FORECASTING (JOINT MODEL)
# ==============================================================================

rolling_forecast <- function(dt_data, region_ids, forecast_dates, horizons = c(1, 6)) {
    dt_subset <- copy(dt_data[Region %in% region_ids])
    if (nrow(dt_subset) == 0) return(data.table())

    setorder(dt_subset, Region, Date)
    dt_subset[, Region_f := factor(Region)]

    # Create lagged targets by region
    lagging(dt_subset, log_cases, lag_ns = c(1, 3, 6))
    # Create a single lagged predictor (1-month back) for temperature
    lagging(dt_subset, reanalysis_t2m, lag_ns = c(1,2), direction = "lag")
    #lagging(dt_subset, reanalysis_tp, lag_ns = c(1,2,3,4), direction = "lag")
    #lagging(dt_subset, reanalysis_rh, lag_ns = c(1,2,3,4), direction = "lag")
    
    obs_lookup <- dt_subset[, .(Region, target_date = Date, observed = log_cases)]

    all_forecasts <- list()
    n_cutoffs <- length(forecast_dates)

    for (i in seq(1,24,by=3)) { 
        cutoff <- forecast_dates[[i]]
        cutoff_date <- as.Date(cutoff)
        cat(sprintf("  [%d/%d] cutoff %s\n", i, n_cutoffs, cutoff_date))
        dt_train <- dt_subset[Date <= cutoff_date]
        if (nrow(dt_train) < 24) next

        models <- list()
        for (h in horizons) {
            models[[paste0("h", h)]] <- fit_glmm_horizon(dt_train, h)
        }

        new_data <- dt_subset[Date == cutoff_date]
        if (nrow(new_data) == 0) next

        preds_dt <- forecast_glmm(models, new_data, cutoff_date, horizons)
        if (nrow(preds_dt) == 0) next

        preds_dt <- merge(preds_dt, obs_lookup, by = c("Region", "target_date"), all.x = TRUE, sort = FALSE)
        all_forecasts[[length(all_forecasts) + 1]] <- preds_dt

        if (i %% 5 == 0 || i == n_cutoffs) flush.console()
    }

    if (!length(all_forecasts)) return(data.table())
    return(rbindlist(all_forecasts, use.names = TRUE))
}

cat("Loading data...\n")

### !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
dt_data <- load_and_merge_data_processed("SLV", "")

cat("Data dimensions:", nrow(dt_data), "rows,", ncol(dt_data), "columns\n")
cat("Regions:", length(unique(dt_data$Region)), "\n")
cat("Date range:", as.character(range(dt_data$Date)), "\n")

#test_region <- unique(dt_data$Region[substr(dt_data$Region, 1, 2) == "28"]) # Sergipe state
#test_region <- unique(dt_data$Region[substr(dt_data$Region, 1, 2) == "14"]) # Roraima state
#test_region <- unique(dt_data$Region[substr(dt_data$Region, 1, 2) == "43"]) # Rio Grande do Sul state
test_region <- "EL SALVADOR"

forecast_dates <- unique(dt_data[year(Date) %in% c(2021, 2022)]$Date)

cat("\nRunning GLMM forecasts for region(s):", paste(test_region, collapse = ", "), "...\n")
cat("Number of forecast dates:", length(forecast_dates), "\n")

results <- rolling_forecast(dt_data, test_region, forecast_dates, horizons = c(1, 6))

cat("\nForecasting complete!\n")
cat("Total forecasts generated:", nrow(results), "\n")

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

results <- list(forecasts = results, metrics = metrics, data = dt_data)
metrics

#saveRDS(results, "results/sergipe.RDS")
#saveRDS(results, "results/roraima.RDS")
#saveRDS(results, "results/rio_grande_du_sul.RDS")
saveRDS(results, "results/el_salvador.RDS")
