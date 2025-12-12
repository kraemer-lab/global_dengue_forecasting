forecast_ensemble <- function(train_df, newdata, horizon = 1, n_boot = 500) {
  
  # Get unique regions
  regions <- unique(newdata$Region)
  
  # Initialize results list with region structure
  results_by_region <- list()
  
  # -------------------------------------------------------------------------
  # REGION-SPECIFIC MODELS: SARIMA, ETS, SNAIVE
  # -------------------------------------------------------------------------
  for (reg in regions) {
    cat("  Region:", reg, "\n")
    
    # Subset data for this region
    train_region <- train_df[Region == reg]
    
    if (nrow(train_region) == 0) {
      cat("    Skipping: insufficient data\n")
      next
    }
    
    results <- list()
    
    # Create time series
    ts_cases <- ts(train_region$Cases, frequency = 12)
    ts_log <- ts(train_region$logy, frequency = 12)
    
    # MODEL 1: SARIMA (on log scale)
    tryCatch({
      fit_arima <- auto.arima(ts_log, seasonal = TRUE, stepwise = FALSE, 
                              approximation = FALSE, trace = FALSE)
      
      sim_arima <- replicate(n_boot, {
        sim_path <- simulate(fit_arima, nsim = horizon, future = TRUE)
        sim_path[horizon]
      })
      
      results$SARIMA <- sim_arima
      cat("    SARIMA: OK\n")
    }, error = function(e) {
      cat("    SARIMA: FAILED -", e$message, "\n")
    })
    
    # MODEL 2: ETS (Exponential Smoothing on log scale)
    tryCatch({
      fit_ets <- ets(ts_log)
      
      sim_ets <- replicate(n_boot, {
        sim_path <- simulate(fit_ets, nsim = horizon, future = TRUE)
        sim_path[horizon]
      })
      
      results$ETS <- sim_ets
      cat("    ETS: OK\n")
    }, error = function(e) {
      cat("    ETS: FAILED -", e$message, "\n")
    })
    
    # MODEL 6: Seasonal Naive (baseline)
    tryCatch({
      fit_snaive <- snaive(ts_log, h = horizon)
      
      resids <- na.omit(residuals(fit_snaive))
      if (length(resids) > 0) {
        sim_snaive <- replicate(n_boot, {
          as.numeric(fit_snaive$mean[horizon]) + sample(resids, 1, replace = TRUE)
        })
        results$SNAIVE <- sim_snaive
        cat("    SNAIVE: OK\n")
      }
    }, error = function(e) {
      cat("    SNAIVE: FAILED -", e$message, "\n")
    })
    
    results_by_region[[reg]] <- results
  }
  
  # -------------------------------------------------------------------------
  # SPATIAL GAM MODELS: Fit once on all regions, extract predictions by region
  # -------------------------------------------------------------------------
  cat("  Fitting spatial GAM models (all regions)...\n")
  
  climate_vars <- intersect(names(train_df), 
                            c("clim_t2m", "clim_tp", "clim_rh", "spe06_spe", "spe03_spe"))
  
  # MODEL 3: GAM Full (time trend + seasonality + climate + spatial)
  if (length(climate_vars) >= 1 && all(climate_vars %in% names(newdata))) {
    tryCatch({
      climate_terms <- paste0("s(", climate_vars, ", k = 5)", collapse = " + ")
      gam_formula <- as.formula(paste0(
        "logy ~ s(t_idx, k = min(20, nrow(train_df) %/% 3)) + s(month_num, bs = 'cc', k = 12) + s(Longitude, Latitude, bs = 'gp', k = 50) + ",
        climate_terms
      ))
      
      fit_gam_full <- gam(gam_formula, data = train_df, method = "REML")
      pred_gam <- predict(fit_gam_full, newdata = newdata, se.fit = TRUE)
      
      # Extract predictions by region
      for (i in seq_along(regions)) {
        reg <- regions[i]
        reg_idx <- which(newdata$Region == reg)
        
        if (length(reg_idx) > 0) {
          sim_gam_full <- rnorm(n_boot, pred_gam$fit[reg_idx], pred_gam$se.fit[reg_idx])
          results_by_region[[reg]]$GAM_Full <- sim_gam_full
        }
      }
      
      cat("    GAM_Full: OK\n")
    }, error = function(e) {
      cat("    GAM_Full: FAILED -", e$message, "\n")
    })
  }
  
  # MODEL 4: GAM Climate Only (no time trend)
  if (length(climate_vars) >= 1 && all(climate_vars %in% names(newdata))) {
    tryCatch({
      climate_terms <- paste0("s(", climate_vars, ", k = 5)", collapse = " + ")
      gam_formula_climate <- as.formula(paste0(
        "logy ~ s(month_num, bs = 'cc', k = 12) + s(Longitude, Latitude, bs = 'gp', k = 50) + ", 
        climate_terms
      ))
      
      fit_gam_climate <- gam(gam_formula_climate, data = train_df, method = "REML")
      pred_gam_climate <- predict(fit_gam_climate, newdata = newdata, se.fit = TRUE)
      
      # Extract predictions by region
      for (i in seq_along(regions)) {
        reg <- regions[i]
        reg_idx <- which(newdata$Region == reg)
        
        if (length(reg_idx) > 0) {
          sim_gam_climate <- rnorm(n_boot, pred_gam_climate$fit[reg_idx], pred_gam_climate$se.fit[reg_idx])
          results_by_region[[reg]]$GAM_Climate <- sim_gam_climate
        }
      }
      
      cat("    GAM_Climate: OK\n")
    }, error = function(e) {
      cat("    GAM_Climate: FAILED -", e$message, "\n")
    })
  }
  
  # MODEL 5: GAM Seasonal Only (baseline)
  tryCatch({
    gam_formula_seasonal <- logy ~ s(t_idx, k = min(15, nrow(train_df) %/% 4)) + 
      s(month_num, bs = 'cc', k = 12) +
      s(Longitude, Latitude, bs = 'gp', k = 50) 
    
    fit_gam_seasonal <- gam(gam_formula_seasonal, data = train_df, method = "REML")
    pred_gam_seasonal <- predict(fit_gam_seasonal, newdata = newdata, se.fit = TRUE)
    
    # Extract predictions by region
    for (i in seq_along(regions)) {
      reg <- regions[i]
      reg_idx <- which(newdata$Region == reg)
      
      if (length(reg_idx) > 0) {
        sim_gam_seasonal <- rnorm(n_boot, pred_gam_seasonal$fit[reg_idx], pred_gam_seasonal$se.fit[reg_idx])
        results_by_region[[reg]]$GAM_Seasonal <- sim_gam_seasonal
      }
    }
    
    cat("    GAM_Seasonal: OK\n")
  }, error = function(e) {
    cat("    GAM_Seasonal: FAILED -", e$message, "\n")
  })
  
  # -------------------------------------------------------------------------
  # ENSEMBLE: Pool all model samples for each region
  # -------------------------------------------------------------------------
  for (reg in regions) {
    if (!is.null(results_by_region[[reg]]) && length(results_by_region[[reg]]) > 0) {
      all_samples <- unlist(results_by_region[[reg]])
      results_by_region[[reg]]$Ensemble <- sample(all_samples, n_boot, replace = TRUE)
    }
  }
  
  if (length(results_by_region) == 0) {
    stop("All models failed!")
  }
  
  return(results_by_region)
}
