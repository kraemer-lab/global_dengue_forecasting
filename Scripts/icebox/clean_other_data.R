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

##### Mexico #####
mexico_gob_raw <- rbind(read.csv("Data/dengue_abierto_2025.csv"),
                        read.csv("Data/dengue_abierto_2024.csv"),
                        read.csv("Data/dengue_abierto_2023.csv"),
                        read.csv("Data/dengue_abierto_2022.csv"),
                        read.csv("Data/dengue_abierto_2021.csv"),
                        read.csv("Data/dengue_abierto_2020.csv")) %>%
  dplyr::group_by(ENTIDAD_UM_NOTIF, MUNICIPIO_UM_NOTIF, FECHA_SIGN_SINTOMAS) %>%
  dplyr::mutate(Cases = n(),
                Municipality = paste0(ENTIDAD_UM_NOTIF, "_", MUNICIPIO_UM_NOTIF)) %>%
  dplyr::ungroup() %>%
  dplyr::select(FECHA_SIGN_SINTOMAS, Municipality, Cases) %>%
  dplyr::distinct() %>%
  dplyr::mutate(Date = as.Date(parse_date_time(FECHA_SIGN_SINTOMAS,
                                       orders = c("Y-m-d", "d/m/Y"))))

ggplot(mexico_gob_raw, aes(x = Date)) +
  ggtitle("Mexico - GOB Database") +
  geom_vline(aes(xintercept = as.Date(c("2015-01-01")))) +
  geom_vline(aes(xintercept = as.Date(c("2025-10-23")))) +
  geom_bar(aes(y = Cases, fill = Municipality, col = Municipality), stat = "identity", position = "stack", show.legend = F) +
  scale_fill_viridis(option = "D", discrete = T) +
  scale_color_viridis(option = "D", discrete = T) +
  labs(x = "Time", y = "Cases") +
  theme_minimal()


##### India #####
india_epiclim_raw <- read.csv("Data/india_epiclim_data.csv") %>%
  dplyr::filter(Disease == "Dengue") %>%
  dplyr::mutate(Date_String = paste0(year, "-", mon, "-", day)) %>%
  mutate(Cases = as.numeric(gsub("[^0-9.]", "", Cases))) %>%
  dplyr::mutate(Date = as.Date(Date_String), Cases = as.numeric(Cases)) %>%
  dplyr::filter(Date > as.Date("2015-01-01")) %>%
  dplyr::group_by(district, Date) %>%
  dplyr::mutate(Cases = sum(Cases)) %>%
  dplyr::select(Date, district, Cases) %>%
  dplyr::distinct()

test <- india_epiclim_raw %>%
  dplyr::group_by(Date) %>%
  dplyr::mutate(total = sum(Cases)) %>%
  dplyr::select(district, Cases, total)

ggplot(india_epiclim_raw, aes(x = Date)) +
  ggtitle("India - EpiClim") +
  geom_vline(aes(xintercept = as.Date(c("2015-01-01")))) +
  geom_vline(aes(xintercept = as.Date(c("2025-10-23")))) +
  geom_bar(aes(y = Cases, fill = district, col = district), stat = "identity", position = "stack", show.legend = F) +
  scale_fill_viridis(option = "D", discrete = T) +
  scale_color_viridis(option = "D", discrete = T) +
  labs(x = "Time", y = "Cases") +
  theme_minimal()


##### Peru #####
peru_fromCesar <- read.csv("Data/peru_fromcesar.csv") %>%
  dplyr::filter(ano >= 2015) %>%
  dplyr::group_by(departamento, provincia, distrito, ano, semana) %>%
  dplyr::mutate(Cases = n()) %>%
  dplyr::select(Cases) %>%
  dplyr::distinct() %>%
  dplyr::mutate(Location = paste0(departamento, "_", provincia, "_", distrito),
                Date = as.Date(paste0(ano, "-01-01")) + (7*(semana-1))) %>%
  dplyr::ungroup()

ggplot(peru_fromCesar, aes(x = Date)) +
  ggtitle("Peru - Data from Cesar") +
  geom_vline(aes(xintercept = as.Date(c("2015-01-01")))) +
  geom_vline(aes(xintercept = as.Date(c("2025-10-23")))) +
  geom_bar(aes(y = Cases, fill = Location, col = Location), stat = "identity", position = "stack", show.legend = F) +
  scale_fill_viridis(option = "D", discrete = T) +
  scale_color_viridis(option = "D", discrete = T) +
  labs(x = "Time", y = "Cases") +
  theme_minimal()

##### Brazil #####
municipalities <- lookup_muni(name_muni = "all")

brazil_infodengue <- data.frame(Municipality = numeric(0),
                                Cases = numeric(0),
                                Date = as.Date(character(0)))

for (m in municipalities$code_muni) {
  print(m)
  download.file(url = paste0("https://info.dengue.mat.br/api/alertcity?geocode=", as.character(m), "&disease=dengue&format=csv&ew_start=1&ew_end=53&ey_start=2015&ey_end=2025"), destfile = "Data/Brazil/file.csv")
  municipalitytable <- read.csv("Data/Brazil/file.csv") %>%
    dplyr::transmute(Municipality = m,
                     Cases = casos_est,
                     Date = as.Date(data_iniSE))
  brazil_infodengue <- rbind(brazil_infodengue, municipalitytable)
}

write.csv(brazil_infodengue, "Data/brazil_infodengue.csv", row.names = F)

brazil_infodengue <- brazil_infodengue %>%
  dplyr::mutate(Municipality = as.character(Municipality))

ggplot(brazil_infodengue, aes(x = Date)) +
  ggtitle("Brazil - InfoDengue") +
  geom_vline(aes(xintercept = as.Date(c("2015-01-01")))) +
  geom_vline(aes(xintercept = as.Date(c("2025-10-23")))) +
  geom_bar(aes(y = Cases, fill = Municipality, col = Municipality), stat = "identity", position = "stack", show.legend = F) +
  scale_fill_viridis(option = "D", discrete = T) +
  scale_color_viridis(option = "D", discrete = T) +
  labs(x = "Time", y = "Cases") +
  theme_minimal()

brazil_infodengue <- read.csv("Data/brazil_infodengue.csv")







