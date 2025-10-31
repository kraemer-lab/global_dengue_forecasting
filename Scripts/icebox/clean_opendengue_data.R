library(tidyverse)
library(dplyr)
library(ggplot2)
library(sf)
library(rnaturalearth)
library(rnaturalearthdata)
library(countrycode)
library(paletteer)
library(ggforce)
library(officer)
library(ggnewscale)
library(viridis)

opendengue <- read.csv("Data/OpenDengue_Spatial_extract_V1_3.csv")

timelevels <- unique(opendengue$T_res)
spatiallevels <- rev(unique(opendengue$S_res))

opendengue_summary <- opendengue %>%
  dplyr::select(adm_0_name, calendar_start_date, calendar_end_date, Year, S_res, T_res, dengue_total) %>%
  dplyr::mutate(S_res = factor(S_res, levels = spatiallevels),
                T_res = factor(T_res, levels = timelevels)) %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::mutate(data_start = min(calendar_start_date),
                data_end = max(calendar_end_date),
                Years = paste(unique(Year), collapse = ", "),
                Min_Spatial_Scale = levels(S_res)[min(as.numeric(S_res))],
                Min_Temporal_Scale = levels(T_res)[min(as.numeric(T_res))]) %>%
  dplyr::filter(Min_Spatial_Scale == S_res & Min_Temporal_Scale == T_res) %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::mutate(total_cases = sum(dengue_total)) %>%
  dplyr::ungroup() %>%
  dplyr::select(adm_0_name, data_start, data_end, Years, Min_Spatial_Scale, Min_Temporal_Scale, total_cases) %>%
  dplyr::mutate(database = "OpenDengue") %>%
  dplyr::rename(Country = adm_0_name) %>%
  dplyr::distinct()

opendengue_scales_summary <- opendengue %>%
  dplyr::filter(T_res != "Year") %>%
  dplyr::filter(calendar_start_date > as.Date("2015-01-01")) %>%
  dplyr::select(adm_0_name, S_res, T_res) %>%
  dplyr::distinct() %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::mutate(num_spatial_scales = length(unique(S_res)),
                has_admin_0 = ifelse("Admin0" %in% S_res, 1, 0)) %>%
  dplyr::mutate(flag = ifelse(num_spatial_scales > 1 & has_admin_0 == 0, 1, 0))

write.csv(opendengue_summary, "Data/opendengue_summary.csv", row.names = F)

opendengue_summary <- read.csv("Data/opendengue_summary.csv")

##### Plot Availability #####
world_sf <- ne_countries(scale = "medium", returnclass = "sf")

ggplot(data = world_sf) +
  geom_sf(fill = "antiquewhite") +
  theme_minimal()

opendengue_summary$iso3 <- countrycode(opendengue_summary$Country, origin = "country.name", destination = "iso3c")
world_sf$iso3 <- countrycode(world_sf$sovereignt, origin = "country.name", destination = "iso3c")

world_availability_sf <- left_join(world_sf, opendengue_summary) %>%
  dplyr::mutate(data_end = as.Date(data_end))

ggplot(data = world_availability_sf) +
  geom_sf(aes(fill = Min_Spatial_Scale)) +
  scale_fill_manual(values = paletteer_d("colorBlindness::LightBlue2DarkBlue7Steps", n = 7)[5:7], na.value = "lightgray") +
  theme_minimal()

ggplot(data = world_availability_sf) +
  geom_sf(aes(fill = Min_Temporal_Scale)) +
  scale_fill_manual(values = paletteer_c("ggthemes::Red", 3), na.value = "lightgray") +
  theme_minimal()

regional_summary <- world_availability_sf %>%
  dplyr::select(Country, admin, data_start, data_end, Years, Min_Spatial_Scale, Min_Temporal_Scale, total_cases, continent, region_un, region_wb, subregion) %>%
  st_drop_geometry() %>%
  dplyr::filter(!is.na(Country))

##### Filter to from 2015 #####

opendengue_since2015 <- opendengue %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::filter(calendar_start_date > as.Date("2015-01-01")) %>%
  dplyr::ungroup() %>%
  dplyr::select(adm_0_name, calendar_start_date, calendar_end_date, Year, S_res, T_res, dengue_total) %>%
  dplyr::mutate(S_res = factor(S_res, levels = spatiallevels),
                T_res = factor(T_res, levels = timelevels)) %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::mutate(data_start = min(calendar_start_date),
                data_end = max(calendar_end_date),
                Years = paste(unique(Year), collapse = ", "),
                Min_Spatial_Scale = levels(S_res)[min(as.numeric(S_res))],
                Min_Temporal_Scale = levels(T_res)[min(as.numeric(T_res))]) %>%
  dplyr::filter(Min_Spatial_Scale == S_res & Min_Temporal_Scale == T_res) %>%
  dplyr::mutate(total_cases = sum(dengue_total)) %>%
  dplyr::select(adm_0_name, data_start, data_end, Years, Min_Spatial_Scale, Min_Temporal_Scale, total_cases) %>%
  dplyr::mutate(database = "OpenDengue") %>%
  dplyr::rename(Country = adm_0_name) %>%
  dplyr::distinct() %>%
  dplyr::mutate(iso3 = countrycode(Country, origin = "country.name", destination = "iso3c")) %>%
  dplyr::left_join(world_sf) %>%
  dplyr::select(Country, admin, data_start, data_end, Min_Spatial_Scale, Min_Temporal_Scale, total_cases, continent, region_un, region_wb, subregion) %>%
  st_drop_geometry() 

write.csv(opendengue_since2015, "Data/opendengue_since2015.csv", row.names = F)

opendengue_summary <- read.csv("Data/opendengue_since2015.csv")

##### Save plots from 2015 #####

opendengue_ts_since2015 <- opendengue %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::mutate(calendar_start_date = as.Date(calendar_start_date),
                calendar_end_date = as.Date(calendar_end_date)) %>%
  dplyr::filter(calendar_start_date > as.Date("2015-01-01") & T_res != "Year") %>%
  dplyr::ungroup() %>%
  dplyr::select(adm_0_name, full_name, calendar_start_date, calendar_end_date, Year, S_res, T_res, dengue_total) %>%
  dplyr::mutate(S_res = factor(S_res, levels = spatiallevels),
                T_res = factor(T_res, levels = timelevels)) %>%
  dplyr::group_by(adm_0_name) %>%
  dplyr::mutate(data_start = min(calendar_start_date),
                data_end = max(calendar_end_date),
                Min_Spatial_Scale = levels(S_res)[min(as.numeric(S_res))],
                Min_Temporal_Scale = levels(T_res)[min(as.numeric(T_res))]) %>%
  tidyr::pivot_wider(names_from = S_res, values_from = dengue_total) %>%
  dplyr::mutate(database = "OpenDengue") %>%
  dplyr::rename(Country = adm_0_name)

countries <- unique(opendengue_ts_since2015$Country)
countries <- read.csv("Data/countryorder2.csv")$countries

for (i in countries) {
  filename <- paste0("Plots/OpenDengue/", str_replace_all(i, " ", "-"), "_opendenguedata.pdf")
  print(filename)
  p <- ggplot(dplyr::filter(opendengue_ts_since2015, Country == i), aes(x = calendar_end_date)) +
    ggtitle(i) +
    geom_vline(aes(xintercept = as.Date(c("2015-01-01")))) +
    geom_vline(aes(xintercept = as.Date(c("2025-10-23")))) +
    geom_bar(aes(y = Admin1, fill = full_name), stat = "identity", position = "stack", col = NA, show.legend = F) +
    geom_bar(aes(y = Admin2, fill = full_name), stat = "identity", position = "stack", col = NA, show.legend = F) +
    geom_line(aes(y = Admin0)) +
    facet_wrap(~T_res, scales = "free") +
    theme_minimal()
  pdf(filename, width = 10, height = 8)
  print(p)
  dev.off()
}


##### Powerpoint of data #####

ppt <- read_pptx()

ppt <- add_slide(ppt, layout = "Title Slide", master = "Office Theme") %>%
  ph_with("Country Data Summary", location = ph_location_type(type = "ctrTitle")) %>%
  ph_with("", location = ph_location_type(type = "subTitle"))

for (i in countries) {
  print(i)
  p <- ggplot(dplyr::filter(opendengue_ts_since2015, Country == i), aes(x = calendar_end_date)) +
    ggtitle(i) +
    geom_vline(aes(xintercept = as.Date(c("2015-01-01")))) +
    geom_vline(aes(xintercept = as.Date(c("2025-10-23")))) +
    geom_bar(aes(y = Admin1, fill = full_name), stat = "identity", position = "stack", col = NA, show.legend = F) +
    scale_fill_viridis(option = "B", discrete = T) +
    new_scale_fill() +
    geom_bar(aes(y = Admin2, fill = full_name), stat = "identity", position = "stack", col = NA, show.legend = F) +
    scale_fill_viridis(option = "D", discrete = T) +
    geom_line(aes(y = Admin0)) +
    labs(x = "Time", y = "Cases") +
    facet_wrap(~T_res, scales = "free") +
    theme_minimal()
  ppt <- add_slide(ppt, layout = "Title and Content", master = "Office Theme") %>%
    ph_with(paste0(i, " - OpenDengue"), location = ph_location_type(type = "title")) %>%
    ph_with(value = p,
            location = ph_location_type(type = "body"))
}

print(ppt, target = "Data/data_plots_filtered.pptx")


t <- dplyr::filter(opendengue_ts_since2015, Country == "UNITED STATES OF AMERICA")
t2 <- dplyr::filter(opendengue, adm_0_name == "COLOMBIA")

ggplot(t, aes(x = calendar_end_date, y = dengue_total)) +
  geom_vline(aes(xintercept = as.Date(c("2015-01-01")))) +
  geom_vline(aes(xintercept = as.Date(c("2025-10-23")))) +
  geom_bar(aes(fill = full_name), stat = "identity", position = "stack", col = NA, show.legend = F) +
  facet_grid(T_res~S_res, scales = "free_y")





ggplot(dplyr::filter(opendengue_ts_since2015, Country == countries[10]), aes(x = calendar_end_date)) +
  ggtitle() +
  geom_vline(aes(xintercept = as.Date(c("2015-01-01")))) +
  geom_vline(aes(xintercept = as.Date(c("2025-10-23")))) +
  geom_bar(aes(y = Admin1, fill = full_name), stat = "identity", position = "stack", col = NA, show.legend = F) +
  geom_bar(aes(y = Admin2, fill = full_name), stat = "identity", position = "stack", col = NA, show.legend = F) +
  geom_line(aes(y = Admin0)) +
  facet_wrap(~T_res, scales = "free") +
  theme_minimal()















