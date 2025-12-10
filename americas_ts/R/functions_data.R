# Creates lead or lag versions of a specified column in a data.table.
#
# Arguments:
#   dt_region : A data.table to be modified in place.
#   variable  : Column name (quoted or unquoted) for which lagged versions 
#               should be created.
#   lag_ns    : Numeric vector specifying how many periods ahead to shift
#               the variable (default: c(1, 2, 3, 4)).

lagging <- function(dt_region, variable, lag_ns = c(1, 2, 3, 4)){
  variable <- deparse(substitute(variable))
  for (n in lag_ns) {
    var_col <- paste0(variable, "_", n, "m")
    dt_region[, (var_col) := data.table::shift(get(variable), n = n, type = "lead")]
  }  
}

# Get end-of-month date
get_eom <- function(x) {
  if (is.character(x)) x <- as.Date(paste0(x, "-01"))
  ceiling_date(x, "month") - days(1)
}

