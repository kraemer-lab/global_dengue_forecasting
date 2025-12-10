## Process standard NetCDF files (2D: Region x Time)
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

## Load data function
# Argument for load_and_merge_data() is 3-letter ISO code for country
load_and_merge_data <- function(country, data_dir = "../Dengue/data") {
  # Load epidemiological data
  dt_epi <- data.table(read.csv(file.path(data_dir, paste0(country, "_epi_training.csv"))))
  dt_epi[, Date := get_eom(Month)]
  dt_epi[, Month := NULL]
  
  # Load country-wide covariates
  dt_pop <- process_nc(file.path(data_dir, paste0(country, "-population.zs.nc")), var_prefix = "")
  dt_gdp <- process_nc(file.path(data_dir, paste0(country, "-gdp_pc.zs.nc")), var_prefix = "gdp_")
  dt_climate <- process_nc(file.path(data_dir, paste0(country, "-reanalysis_monthly.zs.nc")), var_prefix = "reanalysis_")
  dt_spe <- process_nc(file.path(data_dir, paste0(country, "-spe06.zs.nc")), var_prefix = "")
  dt_spa <- process_nc(file.path(data_dir, paste0(country, "-spa06.zs.nc")), var_prefix = "")
  dt_swvl <- process_nc(file.path(data_dir, paste0(country, "-swvl1.zs.nc")), var_prefix = "")
  dt_ccvi <- process_nc(file.path(data_dir, paste0(country, "-ccvi.zs.nc")), var_prefix = "")
  
  # Load global covariates
  #dt_elnino <- process_nc(file.path(data_dir, "elninossta.nc"), var_prefix = "")
  #dt_pandemic <- process_nc(file.path(data_dir, "pandemic_phase.nc"), var_prefix = "")  
  
  # Merge
  dt_final <- dt_epi
  dt_final[, Region := as.integer(Region)]
  
  tables_to_merge <- list(dt_pop, dt_gdp, dt_climate, dt_spe, dt_swvl, dt_elnino,
                          dt_pandemic, dt_ccvi)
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
