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

## Process standard NetCDF files for global data (2D: Region x Time), courtesy of ChatGPT
process_nc_global <- function(file_path, var_prefix = "") {
  require(ncdf4)
  require(data.table)
  require(lubridate)
  
  `%||%` <- function(a, b) if (!is.null(a) && !is.na(a) && length(a)) a else b
  
  if (!exists("get_eom", mode = "function")) {
    get_eom <- function(x) ceiling_date(as.Date(x), "month") - days(1)
  }
  
  first_match <- function(cands, pool) {
    pool_lc <- tolower(pool)
    ix <- match(tolower(cands), pool_lc, nomatch = 0L)
    if (any(ix > 0L)) pool[ix[ix > 0L][1]] else NA_character_
  }
  
  parse_nc_time <- function(vals, units) {
    if (is.null(units) || is.na(units)) return(as.Date(vals, origin = "1970-01-01"))
    u <- tolower(trimws(units))
    if (!grepl("since", u)) return(as.Date(vals, origin = "1970-01-01"))
    
    parts  <- strsplit(u, " since ")[[1]]
    base   <- parts[1]
    origin <- parts[2]
    
    origin_posix <- as.POSIXct(origin, tz = "UTC")
    origin_date  <- as.Date(origin)
    
    if (grepl("month", base)) {
      return(as.Date((ymd(origin) %m+% months(round(as.numeric(vals))))))
    } else if (grepl("day", base)) {
      return(origin_date + as.numeric(vals))
    } else if (grepl("hour", base)) {
      return(as.Date(origin_posix + as.numeric(vals) * 3600))
    } else if (grepl("min", base)) {
      return(as.Date(origin_posix + as.numeric(vals) * 60))
    } else if (grepl("sec|second", base)) {
      return(as.Date(origin_posix + as.numeric(vals)))
    } else {
      return(origin_date + as.numeric(vals))
    }
  }
  
  nc <- nc_open(file_path)
  on.exit(nc_close(nc))
  
  dnames <- names(nc$dim)
  vnames <- names(nc$var)
  
  # Time axis can be a dim or a var
  t_name <- first_match(c("time", "month", "date"), c(dnames, vnames))
  if (is.na(t_name)) stop("No time dimension/variable found (looked for: time, month, date).")
  
  if (t_name %in% vnames) {
    t_vals  <- ncvar_get(nc, t_name)
    t_units <- ncatt_get(nc, t_name, "units")$value
  } else {
    t_vals  <- nc$dim[[t_name]]$vals
    t_units <- nc$dim[[t_name]]$units %||% ncatt_get(nc, 0, "time_units")$value %||% NA
  }
  dates <- get_eom(parse_nc_time(t_vals, t_units))
  nT    <- length(dates)
  
  # Choose a single metric (no region dims expected)
  exclude <- unique(na.omit(c(t_name, "time", "date", "month",
                              "lon","lat","longitude","latitude")))
  candidates <- setdiff(vnames, exclude)
  if (!length(candidates)) stop("No candidate data variables found (only coordinates present).")
  
  choose_metric <- function() {
    # Prefer 1D [time] or time with only size-1 extra dims
    for (vn in candidates) {
      dims <- vapply(nc$var[[vn]]$dim, function(d) d$name, character(1))
      lens <- vapply(nc$var[[vn]]$dim, function(d) d$len, integer(1))
      if (any(tolower(dims) == tolower(t_name)) && all(lens[dims != t_name] %in% c(1L))) {
        return(vn)
      }
    }
    # Fallback: any var whose total length equals nT
    for (vn in candidates) if (length(ncvar_get(nc, vn)) == nT) return(vn)
    candidates[1]
  }
  
  chosen <- choose_metric()
  arr <- ncvar_get(nc, chosen)
  
  # Align to time
  if (is.null(dim(arr))) {
    vec <- as.numeric(arr)
  } else {
    varobj     <- nc$var[[chosen]]
    vdim_names <- vapply(varobj$dim, function(d) d$name, character(1))
    vdim_lens  <- vapply(varobj$dim, function(d) d$len, integer(1))
    t_idx <- match(t_name, vdim_names, nomatch = 0L)
    
    if (t_idx == 0L && length(arr) == nT) {
      vec <- as.numeric(arr)
    } else if (t_idx > 0L) {
      if (length(vdim_lens[-t_idx]) && any(vdim_lens[-t_idx] != 1L)) {
        stop(sprintf("Variable '%s' has non-time dimensions with length > 1 (sizes: %s).",
                     chosen, paste(vdim_lens, collapse = "x")))
      }
      vec <- as.numeric(drop(aperm(arr, c(t_idx, setdiff(seq_along(vdim_names), t_idx)))))
    } else {
      stop(sprintf("Chosen variable '%s' cannot be aligned to time.", chosen))
    }
  }
  
  if (length(vec) != nT) {
    stop(sprintf("Time length (%d) doesn't match variable '%s' length (%d).",
                 nT, chosen, length(vec)))
  }
  
  metric_name <- if (nzchar(var_prefix)) var_prefix else chosen
  
  # ---- FIX: build then rename (no '..metric_name' in constructor) ----
  out <- data.table(Time = as.Date(dates), value = vec)
  setnames(out, "value", metric_name)
  out[]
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
  
  # Load global covariates (date-only)
  dt_elnino <- process_nc_global(file.path(data_dir, "elninossta.nc"), var_prefix = "elnino")
  dt_pandemic <- process_nc_global(file.path(data_dir, "pandemic_phase.nc"), var_prefix = "pandemic")
  
  # Merge
  dt_final <- dt_epi
  dt_final[, Region := as.integer(Region)]
  
  # Merge region-specific tables on (Region, Date)
  reg_tables <- list(dt_pop, dt_gdp, dt_climate, dt_spe, dt_swvl, dt_ccvi)
  for (tbl in reg_tables) {
    if (!is.null(tbl)) {
      if ("Region" %in% names(tbl)) tbl[, Region := as.integer(Region)]
      dt_final <- merge(dt_final, tbl, by = c("Region", "Date"), all.x = TRUE)
    }
  }

  # Merge global date-only tables on Date (rename time column if needed)
  glob_tables <- list(dt_elnino, dt_pandemic)
  for (tbl in glob_tables) {
    if (!is.null(tbl)) {
      if ("Time" %in% names(tbl) && !("Date" %in% names(tbl))) setnames(tbl, "Time", "Date")
      dt_final <- merge(dt_final, tbl, by = "Date", all.x = TRUE)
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

