library(tidyverse)
library(dplyr)
library(ggplot2)
library(sf)
library(rnaturalearth)
library(rnaturalearthdata)
library(countrycode)
library(paletteer)
library(viridis)
library(plotly)
library(lubridate)
library(geobr)
library(wktmo)
library(ncdf4)
library(sjmisc)
library(glue)
library(magrittr)

##### Housekeeping #####
# Load and process opendengue data as this will be used for many of the countries
opendengue <- read.csv("epi-data/Raw/OpenDengue_Spatial_extract_V1_3.csv") %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::mutate(calendar_start_date = as.Date(calendar_start_date),
                calendar_end_date = as.Date(calendar_end_date)) %>%
  dplyr::filter(calendar_start_date > as.Date("2014-12-25") & T_res != "Year") %>%
  dplyr::ungroup() %>%
  dplyr::select(adm_0_name, full_name, calendar_start_date, calendar_end_date, Year, S_res, T_res, dengue_total) %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::mutate(database = "OpenDengue") %>%
  dplyr::rename(Country = adm_0_name) %>%
  dplyr::filter(Country %in% c("DOMINICAN REPUBLIC",
                               "PUERTO RICO",
                               "SAINT BARTHELEMY",
                               "SAINT MARTIN",
                               "GRENADA",
                               "BARBADOS",
                               "EL SALVADOR",
                               "COSTA RICA",
                               "INDONESIA",
                               "SINGAPORE",
                               "THAILAND")) %>%
  dplyr::mutate(calendar_start_date = as.Date(calendar_start_date))

opendengue_to_monthly <- function(countryname, df = opendengue) {
  country_subset <- df %>%
    dplyr::filter(Country == countryname)
  
  adminlevels <- unique(country_subset$full_name)
  
  monthlydf <- data.frame(Country = character(0),
                          Region = character(0),
                          Month = character(0),
                          Cases = numeric(0),
                          Spatial_Resolution = character(0))
  
  for (a in adminlevels) {
    print(a)
    region_subset <- country_subset %>%
      dplyr::filter(full_name == a) %>%
      dplyr::full_join(data.frame(calendar_start_date = seq(min(.$calendar_start_date), max(.$calendar_start_date), 7))) %>%
      dplyr::arrange(calendar_start_date) %>%
      dplyr::mutate(dengue_total = ifelse(is.na(dengue_total), 0, dengue_total))
    
    region_monthly <- wktmo::weekToMonth(region_subset$dengue_total,
                                          datStart = region_subset$calendar_start_date[1]) %>%
      dplyr::transmute(Country = countryname,
                       Region = a,
                       Month = yearMonth,
                       Cases = round_preserve_sum(value),
                       Spatial_Resolution = unique(region_subset$S_res)[!is.na(unique(region_subset$S_res))])
    
    monthlydf <- rbind(monthlydf, region_monthly)
  }
  
  if (length(adminlevels) > 1) {
    monthlydf <- dplyr::filter(monthlydf, Region != countryname) %>%
      dplyr::mutate(Region = str_remove(Region, paste0(countryname, ", ")))
  }
  
  p <- ggplot(monthlydf, aes(x = Month, y = Cases)) +
    geom_bar(aes(fill = Region), position = "stack", stat = "identity", show.legend = F)
  print(p)
  
  return(monthlydf)
}

quality_control <- function(monthly_df, countryname, input_df) {
  monthly_total <- sum(monthly_df$Cases)
    
  country_subset <- input_df %>%
    dplyr::filter(Country == countryname)
  
  completely_missing_months <- monthly_df %>%
    dplyr::group_by(Month) %>%
    dplyr::mutate(Country_Total = sum(Cases)) %>%
    dplyr::filter(Country_Total == 0) %>%
    dplyr::select(Month) %>%
    dplyr::distinct()
  
  print(paste0("Spatial Resolutions: ", paste0(unique(country_subset$S_res), collapse = ", ")))
  print(paste0("Temporal Resolutions: ", paste0(unique(country_subset$T_res), collapse = ", ")))
  print(paste0("Total cases in monthly dataset: ", monthly_total))
  print(paste0("Total cases in original dataset: ", sum(dplyr::filter(country_subset, S_res == unique(monthly_df$Spatial_Resolution))$dengue_total)))
  print(paste0("Months without any cases: ", paste0(completely_missing_months$Month, collapse = ", ")))
  
}


make_country_readme <- function(df, title, out_dir, sample_n = 6, notes = NA) {

  df <- df %>%
    mutate(Month = as.Date(paste0(Month, "-01")))
  
  total_cases <- sum(df$Cases)
  
  if (length(unique(df$Region)) > 70) {
    admin_units <- paste0(paste(unique(df$Region)[1:70], collapse = ", "), "...")
  } else {
    admin_units <- paste(unique(df$Region), collapse = ", ")
  }
  


  
  if (unique(df$Spatial_Resolution == "Admin0")) {
    p <- ggplot(df, aes(x = Month, y = Cases)) +
      geom_bar(fill = "slateblue", stat = "identity")
    
    info_lines <- c(
      "## Summary",
      "",
      glue("- **Spatial Resolution:** Admin 0"),
      glue("- **Total Cases:** {total_cases}")
    )
  } else {
    p <- ggplot(df, aes(x = Month, y = Cases)) +
      geom_bar(aes(fill = Region), col = NA, position = "stack", stat = "identity", show.legend = F)
    spat_res <- unique(df$Spatial_Resolution)[unique(df$Spatial_Resolution) != "Admin 0"]
    info_lines <- c(
      "## Summary",
      "",
      glue("- **Spatial Resolution:** {spat_res}"),
      glue("- **Total Cases:** {total_cases}"),
      glue("- **Region Names:** {admin_units}")
    )
  }
  
  if (!is.na(notes)) {
    info_lines <- c(info_lines, "", "## Notes", notes)
  }
  
  
  png(filename = paste0(out_dir, "/epi_plot.png"), width = 7, height = 5, units = "in", res = 150)
  print(p)
  dev.off()

  # Prepare README content
  title_line <- paste0("# ", title, "\n\n")
  now <- format(Sys.time(), "%Y-%m-%d %H:%M:%S")
  rows <- min(nrow(df), sample_n)
  sample_txt <- if (rows > 0) {
    paste(capture.output(print(utils::head(df, rows))), collapse = "\n")
  } else {
    "No rows in data."
  }
  summary_txt <- paste(capture.output(utils::str(df, give.attr = FALSE)), collapse = "\n")
  

  
  readme_lines <- c(
    title_line,
    paste0("**Generated:** ", now),
    "",
    info_lines,
    "",
    "## Plot",
    "",
    paste0("![](", paste0("epi_plot.png"), ")"),
    "",
    "## Sample Epi Data",
    "",
    "```",
    sample_txt,
    "```",
    "",
    "## Structure (str)",
    "",
    "```",
    summary_txt,
    "```",
    "",
    "_This README was generated automatically from the provided data frame._"
  )
  
  readme_path <- file.path(out_dir, "README.md")
  writeLines(readme_lines, con = readme_path)

  invisible(list(readme = readme_path, plot = paste0(out_dir, "/epi_plot.png")))
}

round_preserve_sum <- function(x) {
  x_floor <- floor(x)
  diff <- round(sum(x)) - sum(x_floor)
  frac <- x - x_floor
  add <- order(frac, decreasing = TRUE)[1:diff]
  x_round <- x_floor
  x_round[add] <- x_round[add] + 1
  return(x_round)
}

segment <- function(filepath) {
  total_data <- read.csv(filepath) %>%
    dplyr::mutate(placeholder_month = as.Date(paste0(Month, "-01")))
  
  cutoff1 <- max(total_data$placeholder_month) - 730
  
  cutoff2 <- max(total_data$placeholder_month) - 365
  
  test_data <- total_data %>%
    dplyr::filter(placeholder_month < cutoff1) %>%
    dplyr::select(!placeholder_month)
  
  write.csv(test_data, paste0(str_remove(filepath, ".csv"), "_training.csv"))
  
  holdout1_data <- total_data %>%
    dplyr::filter(placeholder_month >= cutoff1 & placeholder_month < cutoff2) %>%
    dplyr::select(!placeholder_month)
  
  write.csv(holdout1_data, paste0(str_remove(filepath, ".csv"), "_holdout1.csv"))
  
  holdout2_data <- total_data %>%
    dplyr::filter(placeholder_month >= cutoff2) %>%
    dplyr::select(!placeholder_month)
  
  write.csv(holdout2_data, paste0(str_remove(filepath, ".csv"), "_holdout2.csv"))
  
}


###############################################################################
##### GET SHAPEFILES
###############################################################################
out_dir <- "data/geometry"

adm1_all <- ne_states(returnclass = "sf") 
indonesia_adm1 <- adm1_all %>% filter(admin == "Indonesia") %>%
  dplyr::mutate(version = "Pre 2022")
st_write(indonesia_adm1, file.path(out_dir, "indonesia_adm1.shp"), delete_layer = TRUE)
indonesia1plot <- ggplot(indonesia_adm1) +geom_sf(aes(fill = name)) + theme(legend.position = "bottom")
Sys.setenv(OGR_GEOJSON_MAX_OBJ_SIZE = "0")
indonesia_post2022 <- st_read("Data/geometry/Batas_Wilayah_KelurahanDesa_10K_AR_prov.geojson") %>%
  st_zm(drop = TRUE, what = "ZM")
indonesia_post2022_simpler <- rmapshaper::ms_simplify(input = indonesia_post2022, keep = 0.001) %>%
  dplyr::mutate(name = WADMPR, version = "Post 2022")

indonesia_bothversions <- rbind(dplyr::select(indonesia_adm1, name, version), 
                                dplyr::select(indonesia_post2022_simpler, name, version))

indonesia_papuafocus <- indonesia_bothversions %>%
  rowwise() %>%
  dplyr::filter(str_contains(name, "Papua"))

ggplot(indonesia_bothversions, aes(group = version)) + 
  geom_sf(aes(fill = name)) + 
  geom_sf_text(aes(label = name), size = 2) +
  facet_wrap(~version) +
  theme(legend.position = "bottom")

ggplot(indonesia_papuafocus, aes(group = version)) + 
  geom_sf(aes(fill = name)) + 
  geom_sf_text(aes(label = name), size = 2) +
  facet_wrap(~version) +
  theme(legend.position = "bottom")

thailand_adm1 <- adm1_all %>% filter(admin == "Thailand")
st_write(thailand_adm1, file.path(out_dir, "thailand_adm1.shp"), delete_layer = TRUE)

stmartin_adm1 <- adm1_all %>% filter(admin == "Saint Martin")
st_write(stmartin_adm1, file.path(out_dir, "saintmartin_adm1.shp"), delete_layer = TRUE)



###############################################################################
##### AFRICA AND SMALL ISLANDS
###############################################################################

##### Dominican Republic #####
dominican_republic_monthly <- opendengue_to_monthly("DOMINICAN REPUBLIC")
quality_control(dominican_republic_monthly, "DOMINICAN REPUBLIC", opendengue)
write.csv(dominican_republic_monthly, "epi-data/Africa_and_Small_Islands/Dominican_Republic/epi_cases.csv", row.names = F)
make_country_readme(dominican_republic_monthly, "Dominican Republic", "epi-data/Africa_and_Small_Islands/Dominican_Republic/",
                    notes = "- One less case in the monthly due to rounding in week to month (1 in 10,0000+)")
segment("epi-data/Africa_and_Small_Islands/Dominican_Republic/epi_cases.csv")

##### Puerto Rico #####
puerto_rico_monthly <- opendengue_to_monthly("PUERTO RICO")
quality_control(puerto_rico_monthly, "PUERTO RICO", opendengue)
write.csv(puerto_rico_monthly, "epi-data/Africa_and_Small_Islands/Puerto_Rico/epi_cases.csv", row.names = F)
make_country_readme(puerto_rico_monthly, "Puerto Rico", "epi-data/Africa_and_Small_Islands/Puerto_Rico/",
                    notes = "- Stretch of zeros from 2017-01 to 2019-09, this is present as 0s on OpenDengue source")
segment("epi-data/Africa_and_Small_Islands/Puerto_Rico/epi_cases.csv")

##### Saint Barthelemy #####
st_barthelemy_monthly <- opendengue_to_monthly("SAINT BARTHELEMY")
quality_control(st_barthelemy_monthly, "SAINT BARTHELEMY", opendengue)
write.csv(st_barthelemy_monthly, "epi-data/Africa_and_Small_Islands/St_Barthelemy/epi_cases.csv", row.names = F)
make_country_readme(st_barthelemy_monthly, "St Barthelemy", "epi-data/Africa_and_Small_Islands/St_Barthelemy/",
                    notes = "Large stretches of 0 were present on OpenDengue - may be difficult to fit models but good exercise in sporadic outbreaks")
segment("epi-data/Africa_and_Small_Islands/St_Barthelemy/epi_cases.csv")

##### Saint Martin #####
st_martin_monthly <- opendengue_to_monthly("SAINT MARTIN")
quality_control(st_martin_monthly, "SAINT MARTIN", opendengue)
write.csv(st_martin_monthly, "epi-data/Africa_and_Small_Islands/St_Martin/epi_cases.csv", row.names = F)
make_country_readme(st_martin_monthly, "St Martin", "epi-data/Africa_and_Small_Islands/St_Martin/",
                    notes = "Large stretches of 0 were present on OpenDengue - may be difficult to fit models but good exercise in sporadic outbreaks")
segment("epi-data/Africa_and_Small_Islands/St_Martin/epi_cases.csv")

##### Grenada #####
grenada_monthly <- opendengue_to_monthly("GRENADA")
quality_control(grenada_monthly, "GRENADA", opendengue)
write.csv(grenada_monthly, "epi-data/Africa_and_Small_Islands/Grenada/epi_cases.csv", row.names = F)
make_country_readme(grenada_monthly, "Grenada", "epi-data/Africa_and_Small_Islands/Grenada/",
                    notes = "Overall incidence low with sporadic 0s - shouldn't cause overt problems in forecasting")
segment("epi-data/Africa_and_Small_Islands/Grenada/epi_cases.csv")

##### Barbados #####
barbados_monthly <- opendengue_to_monthly("BARBADOS")
quality_control(barbados_monthly, "BARBADOS", opendengue)
write.csv(barbados_monthly, "epi-data/Africa_and_Small_Islands/Barbados/epi_cases.csv", row.names = F)
make_country_readme(barbados_monthly, "Barbados", "epi-data/Africa_and_Small_Islands/Barbados/",
                    notes = "3 month with 0s but these are flush with epidemic trends")
segment("epi-data/Africa_and_Small_Islands/Barbados/epi_cases.csv")
  
###############################################################################
##### ASIA
###############################################################################

##### Singapore #####
singapore_monthly <- opendengue_to_monthly("SINGAPORE")
quality_control(singapore_monthly, "SINGAPORE", opendengue)
write.csv(singapore_monthly, "epi-data/Asia/Singapore/epi_cases.csv", row.names = F)
make_country_readme(singapore_monthly, "Singapore", "epi-data/Asia/Singapore/",
                    notes = "Gap in July, August, Sept, Oct in 2018 present in OpenDengue data")
segment("epi-data/Asia/Singapore/epi_cases.csv")


##### Indonesia #####
indonesia_monthly <- opendengue %>%
  dplyr::filter(Country == "INDONESIA") %>%
  dplyr::filter(!full_name == "INDONESIA") %>%
  dplyr::mutate(Region = str_to_title(str_remove(full_name, "INDONESIA, ")),
                Month = format(calendar_start_date, "%Y-%m"),
                Cases = dengue_total,
                Spatial_Resolution = "Admin 1") %>%
  dplyr::mutate(Region = recode(Region,
                                "Papua Barat Daya" = "Papua Barat",
                                "Kalimantan Utara" = "Kalimantan Timur",
                                "Papua Tengah" = "Papua",
                                "Papua Selatan" = "Papua",
                                "Papua Pegunungan" = "Papua")) %>%
  dplyr::group_by(Region, Month) %>%
  dplyr::mutate(Cases = sum(Cases)) %>%
  dplyr::ungroup() %>%
  dplyr::distinct() %>%
  dplyr::select(Country, Region, Month, Cases, Spatial_Resolution)
quality_control(indonesia_monthly, "INDONESIA", dplyr::filter(opendengue, S_res == "Admin1"))
write.csv(indonesia_monthly, "epi-data/Asia/Indonesia/epi_cases.csv", row.names = F)
make_country_readme(indonesia_monthly, "Indonesia", "epi-data/Asia/Indonesia/",
                    notes = "Feb 2016 and Sept 2020 data is only available at Admin1 level, hence missingness")
segment("epi-data/Asia/Indonesia/epi_cases.csv")

##### Sri Lanka #####
srilanka_from_john <- read.csv("epi-data/Asia/Sri_Lanka/dengue_cases_cleaned.csv") %>%
  dplyr::mutate(Date = as.Date(Date)-7)
adminlevels <- unique(srilanka_from_john$State)
years <- unique(srilanka_from_john$Year)

srilanka_monthly <- data.frame(Country = character(0),
                        Region = character(0),
                        Month = character(0),
                        Cases = numeric(0),
                        Spatial_Resolution = character(0))

for (a in adminlevels) {
  print(a)
  region_subset <- srilanka_from_john %>%
    dplyr::filter(State == a) %>%
    dplyr::full_join(data.frame(Date = seq(min(.$Date), max(.$Date), 7))) %>%
    dplyr::arrange(Date) %>%
    dplyr::mutate(Cases = ifelse(is.na(Cases), 0, Cases))
  
  for (y in years) {
    year_subset <- dplyr::filter(region_subset, Year == y)
    region_monthly <- wktmo::weekToMonth(year_subset$Cases,
                                         datStart = year_subset$Date[1]) %>%
      dplyr::transmute(Country = "Sri Lanka",
                       Region = a,
                       Month = yearMonth,
                       Cases = round_preserve_sum(value),
                       Spatial_Resolution = "Admin 2")
    
    srilanka_monthly <- rbind(srilanka_monthly, region_monthly)
  }
  
}
print(sum(srilanka_monthly$Cases))
print(sum(srilanka_from_john$Cases))

write.csv(srilanka_monthly, "epi-data/Asia/Sri_Lanka/epi_cases.csv", row.names = F)
make_country_readme(srilanka_monthly, "Sri_Lanka", "epi-data/Asia/Sri_Lanka/")
segment("epi-data/Asia/Sri_Lanka/epi_cases.csv")

##### Thailand #####
thailand_monthly <- opendengue %>%
  dplyr::filter(Country == "THAILAND") %>%
  dplyr::filter(!full_name == "THAILAND") %>%
  dplyr::mutate(Region = str_to_title(str_remove(full_name, "THAILAND, ")),
                Month = format(calendar_start_date, "%Y-%m"),
                Cases = dengue_total,
                Spatial_Resolution = "Admin 1") %>%
  dplyr::group_by(Region, Month) %>%
  dplyr::mutate(Cases = sum(Cases)) %>%
  dplyr::ungroup() %>%
  dplyr::distinct() %>%
  dplyr::select(Country, Region, Month, Cases, Spatial_Resolution)
quality_control(thailand_monthly, "THAILAND", opendengue)
write.csv(thailand_monthly, "epi-data/Asia/Thailand/epi_cases.csv", row.names = F)
make_country_readme(thailand_monthly, "Thailand", "epi-data/Asia/Thailand/",
                    notes = "tried to use Yaldas data but it only goes back to 2020 so let's stick with opendengue")
segment("epi-data/Asia/Thailand/epi_cases.csv")
#Leftover code from trying to use Yaldas data but it only goes back to 2020 so let's stick with opendengue

#test <- read.csv("epi-data/Asia/Thailand/Dengue_Thailand_Reporting_2020_2025/2020_DF_Reporting_Clean.csv", fileEncoding = "UTF-8", encoding = "UTF-8")
#write.csv(unique(test$อำเภอ), "epi-data/Asia/Thailand/districts_in_thai.txt", row.names = F)
#write.csv(unique(test$จ.งหว.ด), "epi-data/Asia/Thailand/provinces_in_thai.txt", row.names = F)
#dictionary <- read.csv("epi-data/Asia/Thailand/provinces_th_en_utf8_bom.csv")
#dictionary <- setNames(dictionary$english, dictionary$thai)
#epi_weeks <- read.csv("epi-data/Asia/Thailand/epiweeks_2020_2025_mmwr.csv")

#epi_weeks_2020 <- dplyr::filter(epi_weeks, epi_year == 2020)

#thailand <- read.csv("epi-data/Asia/Thailand/Dengue_Thailand_Reporting_2020_2025/2020_DF_Reporting_Clean.csv", fileEncoding = "UTF-8", encoding = "UTF-8") %>%
 # dplyr::rename(Province = จ.งหว.ด) %>%
#  dplyr::filter(อำเภอ != "Total") %>%
#  dplyr::select(Province, contains("X")) %>%
#  dplyr::mutate(across(starts_with("X"), ~ as.numeric(.))) %>% 
#  tidyr::pivot_longer(!Province, names_to = "epi_week", values_to = "cases") %>%
#  dplyr::mutate(Province_English = dictionary[District]) %>%
#  dplyr::mutate(epi_week = str_remove(epi_week, "X"))


###############################################################################
##### AMERICAS
###############################################################################

##### Brazil #####
# commenting out this section as it's a one time thing
#
# Download and process infodengue data
# municipalities <- lookup_muni(name_muni = "all")
# 
# brazil_infodengue <- data.frame(Municipality = numeric(0),
#                                 Cases = numeric(0),
#                                 Date = as.Date(character(0)))
#
#
# for (m in municipalities$code_muni) {
#   print(m)
#   download.file(url = paste0("https://info.dengue.mat.br/api/alertcity?geocode=", as.character(m), "&disease=dengue&format=csv&ew_start=1&ew_end=53&ey_start=2015&ey_end=2025"), destfile = "epi-data/Brazil/file.csv")
#   municipalitytable <- read.csv("epi-data/Brazil/file.csv") %>%
#     dplyr::transmute(Municipality = m,
#                      Cases = casos_est,
#                      Date = as.Date(data_iniSE))
#   brazil_infodengue <- rbind(brazil_infodengue, municipalitytable)
# }
#
# write.csv(brazil_infodengue, "epi-data/brazil_infodengue.csv", row.names = F)
# brazil_infodengue <- brazil_infodengue %>%
#   dplyr::mutate(Municipality = as.character(Municipality))

# Convert infodengue to monthly
brazil_infodengue <- read.csv("epi-data/Americas/Brazil/brazil_infodengue.csv") %>%
  dplyr::mutate(Country = "BRAZIL",
                Date = as.Date(Date) - 7) %>%
  dplyr::rename(full_name = Municipality, calendar_start_date = Date, dengue_total = Cases) %>%
  dplyr::mutate(S_res = "Admin 2", T_res = "Weekly")

brazil_monthly <- opendengue_to_monthly("BRAZIL", df = brazil_infodengue) %>%
  dplyr::mutate(Spatial_Resolution = "Admin 2")
quality_control(brazil_monthly, "BRAZIL", brazil_infodengue)
write.csv(brazil_monthly, "epi-data/Americas/Brazil/epi_cases.csv", row.names = F)
make_country_readme(brazil_monthly, "Brazil", "epi-data/Americas/Brazil/",
                    notes = "Conversion to monthly loses about 30 cases total, which in a total of 30 million is negligible")
segment("epi-data/Americas/Brazil/epi_cases.csv")

##### El Salvador #####
el_salvador_monthly <- opendengue_to_monthly("EL SALVADOR")
quality_control(el_salvador_monthly, "EL SALVADOR", opendengue)
write.csv(el_salvador_monthly, "epi-data/Americas/El_Salvador/epi_cases.csv", row.names = F)
make_country_readme(el_salvador_monthly, "El Salvador", "epi-data/Americas/El_Salvador/")
segment("epi-data/Americas/El_Salvador/epi_cases.csv")

##### Costa Rica #####
costa_rica_monthly <- opendengue_to_monthly("COSTA RICA")
quality_control(costa_rica_monthly, "COSTA RICA", opendengue)
#costa rica has interesting double peaks, not sure why that is
write.csv(costa_rica_monthly, "epi-data/Americas/Costa_Rica/epi_cases.csv", row.names = F)
make_country_readme(costa_rica_monthly, "Costa Rica", "epi-data/Americas/Costa_Rica/")
segment("epi-data/Americas/Costa_Rica/epi_cases.csv")

##### Peru #####
peru_fromCesar <- read.csv("epi-data/Americas/Peru/peru_fromcesar.csv") %>%
  dplyr::filter(ano >= 2015) %>%
  dplyr::group_by(departamento, provincia, distrito, ano, semana) %>%
  dplyr::mutate(dengue_total = n()) %>%
  dplyr::select(dengue_total) %>%
  dplyr::distinct() %>%
  dplyr::mutate(full_name = paste0(departamento, "_", provincia, "_", distrito),
                calendar_start_date = as.Date(paste0(ano, "-01-01")) + (7*(semana-1)),
                Country = "PERU") %>%
  dplyr::ungroup()

#above is admin3, but due to NAs you end up with madness - trying admin2
peru_fromCesar <- read.csv("epi-data/Americas/Peru/peru_fromcesar.csv") %>%
  dplyr::filter(ano >= 2015) %>%
  dplyr::group_by(departamento, provincia, ano, semana) %>%
  dplyr::mutate(dengue_total = n()) %>%
  dplyr::select(dengue_total) %>%
  dplyr::distinct() %>%
  dplyr::mutate(full_name = paste0(departamento, "_", provincia),
                calendar_start_date = as.Date(paste0(ano, "-01-01")) + (7*(semana-1)),
                Country = "PERU") %>%
  dplyr::ungroup()

adminlevels <- unique(peru_fromCesar$full_name)

peru_monthly <- data.frame(Country = character(0),
                        Region = character(0),
                        Month = character(0),
                        Cases = numeric(0))

for (a in adminlevels) {
  print(a)
  for (y in unique(peru_fromCesar$ano)) {
    region_subset <- peru_fromCesar %>%
      dplyr::filter(full_name == a) %>%
      dplyr::filter(ano == y) %>%
      dplyr::full_join(data.frame(calendar_start_date = seq(as.Date(paste0(y, "-01-01")), as.Date(paste0(y, "-12-31")), 7))) %>%
      dplyr::arrange(calendar_start_date) %>%
      dplyr::mutate(dengue_total = ifelse(is.na(dengue_total), 0, dengue_total))
    
    region_monthly <- wktmo::weekToMonth(region_subset$dengue_total,
                                         datStart = region_subset$calendar_start_date[1]) %>%
      dplyr::transmute(Country = "PERU",
                       Region = a,
                       Month = yearMonth,
                       Cases = round(value))
    
    peru_monthly <- rbind(peru_monthly, region_monthly)
  }
}
peru_monthly <- peru_monthly %>%
  dplyr::mutate(Spatial_Resolution = "Admin 2")
sum(peru_fromCesar$dengue_total)
sum(peru_monthly$Cases)

write.csv(peru_monthly, "epi-data/Americas/Peru/epi_cases.csv", row.names = F)
make_country_readme(peru_monthly, "Peru", "epi-data/Americas/Peru/")
segment("epi-data/Americas/Peru/epi_cases.csv")

##### Mexico #####
mexico_gob_raw <- rbind(read.csv("epi-data/Americas/Mexico/dengue_abierto_2025.csv"),
                        read.csv("epi-data/Americas/Mexico/dengue_abierto_2024.csv"),
                        read.csv("epi-data/Americas/Mexico/dengue_abierto_2023.csv"),
                        read.csv("epi-data/Americas/Mexico/dengue_abierto_2022.csv"),
                        read.csv("epi-data/Americas/Mexico/dengue_abierto_2021.csv"),
                        read.csv("epi-data/Americas/Mexico/dengue_abierto_2020.csv"),
                        read.csv("epi-data/Americas/Mexico/dengue_abierto_Jan23.csv"),
                        read.csv("epi-data/Americas/Mexico/dengue_abierto_jan25.csv"),
                        read.csv("epi-data/Americas/Mexico/dengue_abierto_Feb24.csv")) %>%
  dplyr::select(!FECHA_ACTUALIZACION) %>%
  dplyr::distinct() %>%
  dplyr::group_by(ENTIDAD_ASIG, MUNICIPIO_ASIG, FECHA_SIGN_SINTOMAS) %>%
  dplyr::mutate(MUNICIPIO_ASIG = str_pad(MUNICIPIO_ASIG, width = 3, pad = "0"),
                ENTIDAD_ASIG = str_pad(ENTIDAD_ASIG, width = 2, pad = "0")) %>%
  dplyr::mutate(Cases = n(),
                Municipality = paste0(ENTIDAD_ASIG, MUNICIPIO_ASIG)) %>%
  dplyr::ungroup() %>%
  dplyr::select(FECHA_SIGN_SINTOMAS, Municipality, Cases) %>%
  dplyr::distinct() %>%
  dplyr::mutate(Date = as.Date(parse_date_time(FECHA_SIGN_SINTOMAS,
                                       orders = c("Y-m-d", "d/m/Y")))) %>%
  dplyr::mutate(Month = format(Date, "%Y-%m")) %>%
  dplyr::group_by(Month, Municipality) %>%
  dplyr::mutate(Cases = sum(Cases)) %>%
  dplyr::select(Municipality, Month, Cases) %>%
  dplyr::group_by(Month) %>%
  dplyr::distinct()

mexico_fromJohn <- read.csv("epi-data/Americas/Mexico/mexico_fromJohn.csv") %>%
  dplyr::mutate(Date = as.Date(parse_date_time(FECHA_SIGN_SINTOMAS,
                                               orders = c("Y-m-d", "d/m/Y")))) %>%
  dplyr::mutate(Month = format(Date, "%Y-%m")) %>%
  dplyr::group_by(Month, CVE_MUNICIPIO) %>%
  dplyr::mutate(Cases = sum(cases)) %>%
  dplyr::mutate(Municipality = str_pad(CVE_MUNICIPIO, width = 5, pad = "0")) %>%
  dplyr::ungroup() %>%
  dplyr::select(Municipality, Month, Cases) %>%
  dplyr::group_by(Month) %>%
  dplyr::distinct()

gob_munips <- unique(mexico_gob_raw$Municipality)
john_munips <- unique(mexico_fromJohn$Municipality)

mexico_monthly <- rbind(mexico_gob_raw, mexico_fromJohn) %>%
  dplyr::mutate(Spatial_Resolution = "Admin 2") %>%
  dplyr::rename(Region = Municipality) %>%
  dplyr::mutate(Month_For_Plotting = as.Date(paste0(Month, "-01")))
write.csv(mexico_monthly, "epi-data/Americas/Mexico/epi_cases.csv", row.names = F)
make_country_readme(mexico_monthly, "Mexico", "epi-data/Americas/Mexico/",
                    notes = "MEXICO GAPS \n On further investigation the data available on the GOB Mexico site is commonly missing december. 
                              The last report from each year is early in the month and typically only contains cases from november + very early december, and the report from the next year (jan, fec) doesn't go back to december either.")

common_munips <- unique(mexico_monthly_temporary$Region)
sample_munips <- sample(common_munips, 100)
filtered_mexico <- dplyr::filter(mexico_monthly_temporary, Region %in% sample_munips)

ggplot(mexico_monthly, aes(x = Month_For_Plotting, y = Cases, group = Region)) +
  geom_bar(aes(fill = Region), stat = "identity", show.legend = F)
segment("epi-data/Americas/Mexico/epi_cases.csv")




