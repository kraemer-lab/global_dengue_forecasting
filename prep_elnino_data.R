library(ncdf4)
library(terra)
library(magrittr)



elnino_raw <- read.csv("data/Raw/nino_raw.csv") %>%
  dplyr::mutate(Date = as.Date(Week, format = "%d%b%Y")) %>%
  dplyr::filter(Date > as.Date("2014-12-25")) %>%
  dplyr::mutate(SSTA = as.numeric(substr(Nino34, 5, 8))) %>%
  tidyr::complete(Date = seq(min(Date), max(Date), by = "day")) %>%
  tidyr::fill(SSTA, .direction = "down") %>%
  dplyr::select(Date, SSTA) %>%
  dplyr::mutate(Month = format(Date, "%Y-%m")) %>%
  dplyr::group_by(Month) %>%
  dplyr::mutate(MonthlySSTA = mean(SSTA)) %>%
  dplyr::filter(Date > as.Date("2014-12-31")) %>%
  dplyr::select(Month, MonthlySSTA) %>%
  dplyr::distinct() %>%
  dplyr::mutate(Time = as.numeric(as.POSIXct(as.Date(paste0(Month, "-01"))), tz = "UTC"))

dim_time <- ncdim_def("time", "seconds since 1970-01-01", elnino_raw$Time)
var_def <- ncvar_def(
  "ssta", "", list(dim_time),
  missval = -9999, longname = "el nino ssta"
)
nc <- nc_create("data/processed/elninossta.nc", vars=list(var_def))
ncvar_put(nc, "ssta", elnino_raw$MonthlySSTA)
nc_close(nc)
