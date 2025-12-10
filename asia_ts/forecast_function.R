forecast_ensemble <- function(train_df, newdata, horizon = 1, n_boot = 500) {
  
  results <- list()
  
  # Create time series
  ts_cases <- ts(train_df$Cases, frequency = 12)
  ts_log <- ts(train_df$logy, frequency = 12)
  
  # -------------------------------------------------------------------------
  # MODEL 1: SARIMA (on log scale)
  # -------------------------------------------------------------------------
  tryCatch({
    fit_arima <- auto.arima(ts_log, seasonal = TRUE, stepwise = FALSE, 
                            approximation = FALSE, trace = FALSE)
    
    # Simulate for bootstrap samples
    sim_arima <- replicate(n_boot, {
      sim_path <- simulate(fit_arima, nsim = horizon, future = TRUE)
      sim_path[horizon]
    })
    
    results$SARIMA <- sim_arima
    cat("    SARIMA: OK\n")
  }, error = function(e) {
    cat("    SARIMA: FAILED -", e$message, "\n")
  })
  
  # -------------------------------------------------------------------------
  # MODEL 2: ETS (Exponential Smoothing on log scale)
  # -------------------------------------------------------------------------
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
  
  # -------------------------------------------------------------------------
  # MODEL 3: GAM Full (time trend + seasonality + climate)
  # -------------------------------------------------------------------------
  climate_vars <- intersect(names(train_df), 
                            c("clim_t2m", "clim_tp", "clim_rh", "spe06_spe", "spe03_spe"))
  
  if (length(climate_vars) >= 1 && all(climate_vars %in% names(newdata))) {
    tryCatch({
      # Build formula with available climate variables
      climate_terms <- paste0("s(", climate_vars, ", k = 5)", collapse = " + ")
      gam_formula <- as.formula(paste0(
        "logy ~ s(t_idx, k = min(20, nrow(train_df) %/% 3)) + s(month_num, bs = 'cc', k = 12) + ",
        climate_terms
      ))
      
      fit_gam_full <- gam(gam_formula, data = train_df, method = "REML")
      pred_gam <- predict(fit_gam_full, newdata = newdata, se.fit = TRUE)
      
      sim_gam_full <- rnorm(n_boot, pred_gam$fit, pred_gam$se.fit)
      results$GAM_Full <- sim_gam_full
      cat("    GAM_Full: OK\n")
    }, error = function(e) {
      cat("    GAM_Full: FAILED -", e$message, "\n")
    })
  }
  
  # -------------------------------------------------------------------------
  # MODEL 4: GAM Climate Only (no time trend)
  # -------------------------------------------------------------------------
  if (length(climate_vars) >= 1 && all(climate_vars %in% names(newdata))) {
    tryCatch({
      climate_terms <- paste0("s(", climate_vars, ", k = 5)", collapse = " + ")
      gam_formula_climate <- as.formula(paste0(
        "logy ~ s(month_num, bs = 'cc', k = 12) + ", climate_terms
      ))
      
      fit_gam_climate <- gam(gam_formula_climate, data = train_df, method = "REML")
      pred_gam_climate <- predict(fit_gam_climate, newdata = newdata, se.fit = TRUE)
      
      sim_gam_climate <- rnorm(n_boot, pred_gam_climate$fit, pred_gam_climate$se.fit)
      results$GAM_Climate <- sim_gam_climate
      cat("    GAM_Climate: OK\n")
    }, error = function(e) {
      cat("    GAM_Climate: FAILED -", e$message, "\n")
    })
  }
  
  # -------------------------------------------------------------------------
  # MODEL 5: GAM Seasonal Only (baseline)
  # -------------------------------------------------------------------------
  tryCatch({
    gam_formula_seasonal <- logy ~ s(t_idx, k = min(15, nrow(train_df) %/% 4)) + 
      s(month_num, bs = 'cc', k = 12)
    
    fit_gam_seasonal <- gam(gam_formula_seasonal, data = train_df, method = "REML")
    pred_gam_seasonal <- predict(fit_gam_seasonal, newdata = newdata, se.fit = TRUE)
    
    sim_gam_seasonal <- rnorm(n_boot, pred_gam_seasonal$fit, pred_gam_seasonal$se.fit)
    results$GAM_Seasonal <- sim_gam_seasonal
    cat("    GAM_Seasonal: OK\n")
  }, error = function(e) {
    cat("    GAM_Seasonal: FAILED -", e$message, "\n")
  })
  
  # -------------------------------------------------------------------------
  # MODEL 6: Seasonal Naive (baseline)
  # -------------------------------------------------------------------------
  tryCatch({
    fit_snaive <- snaive(ts_log, h = horizon)
    
    # Bootstrap using residuals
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
  
  # -------------------------------------------------------------------------
  # ENSEMBLE: Pool all model samples
  # -------------------------------------------------------------------------
  if (length(results) == 0) {
    stop("All models failed!")
  }
  
  # Equal-weighted ensemble: pool all samples
  all_samples <- unlist(results)
  results$Ensemble <- sample(all_samples, n_boot, replace = TRUE)
  
  return(results)
}
