# End of month function
get_eom <- function(x) {
  # If x is string "YYYY-MM", paste "-01" to make it a date first
  if (is.character(x)) x <- as.Date(paste0(x, "-01"))
  # Move to next month's 1st day, then subtract 1 day
  ceiling_date(x, "month") - days(1)
}

# Arguments are: 'country' is 3-code ISO code, 'aggregation' is "" for adm2 and "_state" for adm1
load_and_merge_data_processed <- function(country, aggregation, data_dir = "../Dengue/data") {
  # Require package
  require(data.table)
  
  # Load epidemiological data
  dt_final <-
    data.table(read.csv(
      file.path(
        data_dir, paste0(
          country, "_integrated_forecasting_data", aggregation, ".csv"))))
  
  # Get end-of-month date
  dt_final[, Date := get_eom(Date)]
  
  # Get cumulative cases from last 6 months
  # Sort by region and date
  setorder(dt_final, Region, Date)

  # Excludes current month (t-1, t-2, ..., t-6)
  dt_final[, cumu_cases_6m :=
             frollsum(shift(Cases, 1), n = 6, align = "right"),
           by = Region]
  dt_final[, log_cumu_cases_6m := log1p(cumu_cases_6m)]
  
  # Create target variable
  dt_final[, log_cases := log1p(Cases)]
  dt_final[, month_num := month(Date)]

  
  # Rename some columns
  data.table::setnames(dt_final, old = "t2m", new = "reanalysis_t2m")
  data.table::setnames(dt_final, old = "rh", new = "reanalysis_rh")
  data.table::setnames(dt_final, old = "tp", new = "reanalysis_tp")
  
}
