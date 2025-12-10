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
  
  # Create target variable
  dt_final[, log_cases := log1p(Cases)]
  dt_final[, month_num := month(Date)]
  
  # Rename some columns
  data.table::setnames(dt_final, old = "t2m", new = "reanalysis_t2m")
  data.table::setnames(dt_final, old = "rh", new = "reanalysis_rh")
  data.table::setnames(dt_final, old = "tp", new = "reanalysis_tp")
  
}
