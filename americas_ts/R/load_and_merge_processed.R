# Arguments are: 'country' is 3-code ISO code, 'aggregation' is "" for adm2 and "_state" for adm1
load_and_merge_data_processed <- function(country, aggregation, data_dir = "../Dengue/data") {
  # Load epidemiological data
  dt_final <-
    data.table(read.csv(
      file.path(
        data_dir, paste0(
          country, "_integrated_forecasting_data", aggregation, ".csv"))))
  
  # Create target variable
  dt_final[, log_cases := log1p(Cases)]
  dt_final[, month_num := month(Date)]
  
}
