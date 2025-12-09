library(tidyverse)
library(dplyr)
library(ggplot2)
library(sf)
library(paletteer)
library(viridis)
library(plotly)
library(lubridate)
library(geobr)
library(ncdf4)
library(sjmisc)
library(glue)
library(magrittr)
library(readxl)

den1 <- read_xlsx("data/Raw/Unaligned_Dengue_1_infoTbl_with_genotype.xlsx")
den2 <- read_xlsx("data/Raw/Unaligned_Dengue_2_infoTbl_with_genotype.xlsx")
den3 <- read_xlsx("data/Raw/Unaligned_Dengue_3_infoTbl_with_genotype.xlsx")
den4 <- read_xlsx("data/Raw/Unaligned_Dengue_4_infoTbl_with_genotype.xlsx")

dengue_serotypes <- rbind(den1, den2, den3, den4) %>%
  dplyr::mutate(Date = as.Date(Date)) %>%
  dplyr::filter(Date >= as.Date("2015-01-01")) %>%
  dplyr::mutate(Month = format(Date, "%Y-%m")) %>%
  dplyr::filter(Country %in% c("Dominican_Republic",
                               "Puerto_Rico",
                               "Saint_Barthelemy",
                               "Saint_Martin",
                               "El_Salvador",
                               "Costa_Rica",
                               "Indonesia",
                               "Singapore",
                               "Thailand",
                               "Peru",
                               "Brazil",
                               "Mexico",
                               "Sri_Lanka")) %>%
  dplyr::group_by(Country, Month) %>%
  dplyr::mutate(Total_Count = n()) %>%
  dplyr::group_by(Country, Month, Serotype) %>%
  dplyr::mutate(Prop = n()/Total_Count) %>%
  dplyr::select(Country, Month, Serotype, Prop, Total_Count) %>%
  dplyr::distinct() %>%
  dplyr::full_join(expand.grid(Country = unique(.$Country),
                               Month = unique(format(seq(as.Date("2015-01-01"), as.Date("2025-01-01"), 1), "%Y-%m")),
                               Serotype = unique(.$Serotype))) %>%
  dplyr::mutate(Prop = ifelse(is.na(Prop), 0, Prop),
                Total_Count = ifelse(is.na(Total_Count), 0, Total_Count)) %>%
  dplyr::group_by(Country, Month) %>%
  dplyr::mutate(Total_Count = max(Total_Count)) %>%
  dplyr::mutate(Time = as.Date(paste0(Month, "-01")))

write.csv(dengue_serotypes, "data/processed/serotype_data.csv", row.names = F)

ggplot(dengue_serotypes, aes(x = Time, y = Prop, fill = Serotype)) +
  geom_area() +
  #scale_y_continuous(labels = scales::percent_format()) +
  labs(y = "Proportion") +
  facet_wrap(~Country)



ggplot(dengue_serotypes, aes(x = Time, y = Prop*Total_Count, fill = Serotype)) +
  geom_area() +
  #scale_y_continuous(labels = scales::percent_format()) +
  labs(y = "Proportion") +
  facet_wrap(~Country, scales = "free_y")






