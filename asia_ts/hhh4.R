# ============================================================================
# COMPLETE HHH4 SPATIAL FORECASTING WITH TIME-VARYING POPULATION
# ============================================================================

library(surveillance)
library(sf)
library(spdep)
library(tidyverse)
library(lubridate)
library(ggplot2)
library(patchwork)
library(scales)
library(data.table)

# ============================================================================
# 1. DATA PREPARATION
# ============================================================================

cat("=== STEP 1: DATA PREPARATION ===\n")

# Load data
dt_final <- fread("asia_ts/Thailand/THA_dt_final.csv")
dt_final[, Date := as.Date(Date)]

# Load shapefile FIRST
shp_sf <- read_sf("data/geometry/thailand_adm1.shp") %>%
  rename(Region = adm1_code)

# Filter dt_final to only regions in shapefile
dt_final <- dt_final %>%
  filter(Region %in% shp_sf$Region)

cat("Regions in data:", length(unique(dt_final$Region)), "\n")

# Create wide format
dt_wide <- dt_final %>%
  arrange(Date) %>%
  pivot_wider(
    names_from = Region,
    values_from = Cases,
    values_fill = 0
  )

cat("Date range:", as.character(range(dt_wide$Date)), "\n")

# Create population by region and year
population_by_region_year <- dt_final %>%
  mutate(year = lubridate::year(Date)) %>%
  group_by(Region, year) %>%
  summarise(population = mean(pop_count, na.rm = TRUE), .groups = "drop")

# Align shapefile with data columns
available_regions <- names(dt_wide)[names(dt_wide) != "Date"]
shp_sf <- shp_sf %>%
  filter(Region %in% available_regions) %>%
  arrange(match(Region, available_regions))

cat("Final regions:", nrow(shp_sf), "\n")

# Convert to Spatial and set row names
shp_aligned <- as(shp_sf, "Spatial")
row.names(shp_aligned) <- shp_sf$Region

# Create distance matrix
coords <- st_coordinates(st_centroid(shp_sf))
dist_matrix <- as.matrix(dist(coords))
rownames(dist_matrix) <- shp_sf$Region
colnames(dist_matrix) <- shp_sf$Region

# Create k-NN adjacency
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
  
  adj_matrix <- pmax(adj_matrix, t(adj_matrix))
  return(adj_matrix)
}

knn_adjacency <- create_knn_adjacency(dist_matrix, k = 4)

cat("Adjacency matrix:", dim(knn_adjacency), "\n\n")

# ============================================================================
# 2. HELPER FUNCTIONS
# ============================================================================

# Function to get population matrix for a time period
get_population_matrix <- function(dt_wide_subset) {
  pop_wide <- dt_wide_subset %>%
    select(Date) %>%
    mutate(year = lubridate::year(Date)) %>%
    left_join(
      population_by_region_year %>%
        pivot_wider(names_from = Region, values_from = population),
      by = "year"
    ) %>%
    select(-Date, -year)
  
  mat <- as.matrix(pop_wide)
  class(mat) <- "numeric"
  mat[is.na(mat)] <- mean(mat, na.rm = TRUE)
  
  # Ensure column order matches shp_sf
  mat <- mat[, shp_sf$Region]
  return(mat)
}

# Function to create case matrix
get_case_matrix <- function(dt_wide_subset) {
  mat <- dt_wide_subset %>%
    select(-Date) %>%
    as.matrix()
  
  class(mat) <- "numeric"
  mat[is.na(mat)] <- 0
  
  # Ensure column order matches shp_sf
  mat <- mat[, shp_sf$Region]
  return(mat)
}

# ============================================================================
# 3. MODEL FITTING
# ============================================================================

horizons <- c(1L, 3L, 6L)
target_quantiles <- c(0.025, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.975)
initial_train_months <- 12

fit_hhh4_spatial <- function(sts_train, pop_matrix_train) {
  
  cat("    Fitting spatial model with population offset...\n")
  
  # Create population offset matrix (time x regions)
  # Take log of population for offset
  pop_offset_matrix <- log(pop_matrix_train)
  
  cat("    Population offset matrix dimensions:", dim(pop_offset_matrix), "\n")
  cat("    STS dimensions:", nrow(sts_train), "x", ncol(sts_train), "\n")
  
  model <- hhh4(
    sts_train,
    control = list(
      end = list(f = ~ 1, offset = pop_offset_matrix),
      ar = list(f = ~ 1),
      ne = list(f = ~ 1)
    )
  )
  
  if (!model$convergence) {
    warning("Model did not converge!")
  }
  
  if (any(is.na(model$coefficients))) {
    stop("Model has NA coefficients")
  }
  
  cat("    ✓ Model fit! AIC:", round(AIC(model), 1), "\n")
  return(model)
}

predict_hhh4_spatial <- function(sts_train, pop_mean, horizon, n_sim = 1000) {
  
  # Note: we pass pop_mean for prediction, but the model is already fit with the matrix
  
  n_regions <- ncol(sts_train)
  sims_array <- array(NA, dim = c(horizon, n_regions, n_sim))
  dimnames(sims_array)[[2]] <- colnames(sts_train)
  
  # Get model from sts_train (we'll fit it outside and pass it in)
  # Actually, let's modify this to accept the fitted model
  
  return(list(simulations = sims_array))
}

# Modified prediction function that takes fitted model
predict_from_model <- function(model, pop_mean, horizon, n_sim = 1000) {
  
  n_regions <- length(pop_mean)
  sims_array <- array(NA, dim = c(horizon, n_regions, n_sim))
  dimnames(sims_array)[[2]] <- names(pop_mean)
  
  coefs <- model$coefficients
  
  endemic <- exp(coefs["end.(Intercept)"])
  ar_coef <- exp(coefs["ar.(Intercept)"])
  ne_coef <- exp(coefs["ne.(Intercept)"])
  
  # Overdispersion
  psi_names <- grep("^overdisp", names(coefs), value = TRUE)
  if (length(psi_names) > 0) {
    size_param <- 1 / exp(coefs[psi_names[1]])
    size_param <- max(min(size_param, 100), 0.1)
  } else {
    y_mean <- mean(observed(model$stsObj), na.rm = TRUE)
    y_var <- var(as.vector(observed(model$stsObj)), na.rm = TRUE)
    size_param <- max(y_mean^2 / max(y_var - y_mean, y_mean/10), 1)
  }
  
  cat("    Params: endemic=", round(endemic, 3), 
      ", ar=", round(ar_coef, 2), 
      ", ne=", round(ne_coef, 2),
      ", size=", round(size_param, 1), "\n")
  
  sts_train <- model$stsObj
  tp <- nrow(sts_train)
  y_last <- observed(sts_train)[tp, ]
  y_last[is.na(y_last)] <- endemic * pop_mean
  y_last <- pmax(y_last, 0)
  
  W <- neighbourhood(sts_train)
  
  for (h in 1:horizon) {
    neighbor_effect <- as.vector(W %*% y_last)
    neighbor_effect[is.na(neighbor_effect)] <- 0
    neighbor_effect <- pmax(neighbor_effect, 0)
    
    decay <- 0.9^(h-1)
    mu <- endemic * pop_mean + decay * (ar_coef * y_last + ne_coef * neighbor_effect)
    mu <- pmax(mu, 0.5)
    mu[is.na(mu)] <- endemic * pop_mean
    mu <- pmin(mu, 50000)
    
    for (sim in 1:n_sim) {
      set.seed(123 + h * n_sim + sim)
      y_sim <- rnbinom(n_regions, size = size_param, mu = mu)
      y_sim[is.na(y_sim)] <- 0
      y_sim <- pmin(y_sim, 50000)
      sims_array[h, , sim] <- y_sim
    }
    
    y_last <- rowMeans(sims_array[h, , ], na.rm = TRUE)
    y_last[is.na(y_last)] <- endemic * pop_mean
    y_last <- pmax(y_last, 0)
  }
  
  return(list(model = model, simulations = sims_array))
}

