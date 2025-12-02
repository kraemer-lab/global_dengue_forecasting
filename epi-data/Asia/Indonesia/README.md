# Indonesia


**Generated:** 2025-12-02 17:46:14

## Summary

- **Spatial Resolution:** Admin 1
- **Total Cases:** 1260467
- **Region Names:** Aceh, Babel, Bali, Banten, Bengkulu, D.i Yogya, Dki Jakarta, Gorontalo, Jambi, Jawa Barat, Jawa Tengah, Jawa Timur, Kalimantan Barat, Kalimantan Selata, Kalimantan Tengah, Kalimantan Timur, Kepulauan Riau, Lampung, Maluku, Maluku Utara, Nusa Tenggara Barat, Nusa Tenggara Timur, Papua, Papua Barat, Riau, Sulawesi Barat, Sulawesi Selata, Sulawesi Tengah, Sulawesi Tenggara, Sulawesi Utara, Sumatera Barat, Sumatera Selata, Sumatera Utara

## Notes
Feb 2016 and Sept 2020 data is only available at Admin1 level, hence missingness

## Plot

![](epi_plot.png)

## Sample Epi Data

```
# A tibble: 6 × 5
  Country   Region    Month      Cases Spatial_Resolution
  <chr>     <chr>     <date>     <dbl> <chr>             
1 INDONESIA Aceh      2015-01-01   180 Admin 1           
2 INDONESIA Babel     2015-01-01   163 Admin 1           
3 INDONESIA Bali      2015-01-01  1001 Admin 1           
4 INDONESIA Banten    2015-01-01   343 Admin 1           
5 INDONESIA Bengkulu  2015-01-01   113 Admin 1           
6 INDONESIA D.i Yogya 2015-01-01   534 Admin 1           
```

## Structure (str)

```
tibble [3,893 × 5] (S3: tbl_df/tbl/data.frame)
 $ Country           : chr [1:3893] "INDONESIA" "INDONESIA" "INDONESIA" "INDONESIA" ...
 $ Region            : chr [1:3893] "Aceh" "Babel" "Bali" "Banten" ...
 $ Month             : Date[1:3893], format: "2015-01-01" "2015-01-01" "2015-01-01" "2015-01-01" ...
 $ Cases             : num [1:3893] 180 163 1001 343 113 ...
 $ Spatial_Resolution: chr [1:3893] "Admin 1" "Admin 1" "Admin 1" "Admin 1" ...
```

_This README was generated automatically from the provided data frame._
