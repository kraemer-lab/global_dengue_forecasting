# Dengue Hackathon available datasets

The following datasets are available for the hackathon. Datasets are either in
CSV or NetCDF format (.nc). Datasets are named `ISO3_DATASET.csv` or
`ISO3-DATASET.csv` or `ISO3-DATASET.zs.nc` where `ISO3` is the ISO 3166-1 alpha-3
code for the country. The following countries have datasets available, which
you can download by logging in to the Hackathon portal.

- DOM Dominican Republic
- PRI Puerto Rico
- BLM Saint Barthelemy
- MAF Saint Martin (French)
- GRD Grenada
- BRB Barbados
- BRA Brazil
- SLV El Salvador
- MEX Mexico
- PER Peru
- CRI Costa Rica
- SGP Singapore
- THA Thailand
- LKA Sri Lanka
- IDN Indonesia

Unless otherwise mentioned, all NetCDF files were produced by resampling the
cropped source global raster to the population raster for a particular (iso3,
year) combination using bilinear resampling, and the population weighted mean
was used as zonal statistics to obtain aggregated values to administrative
boundaries. Datasets that only valid for land (vegetation, GDP, access to
water) use sparse bilinear resampling unless otherwise stated.

Each dataset is licensed separately, using [SPDX](https://spdx.org/licenses/)
license specifiers, e.g. `CC-BY-4.0` refers to [Creative Commons Attribution
4.0 International](https://spdx.org/licenses/CC-BY-4.0.html). Citation
guidelines for each dataset are also provided.

## External datasets

### Geometry

Geometry data is available in the `data/geometry` folder of this repository.
Certain files are not re-distributed here due to licensing issues or large file
sizes. Use `./src/geometry/all.sh` to download.

### Population data

Population data is generally not required unless you want to reproduce the
zonal statistics files. To get WorldPop data, use `./src/raw/worldpop.sh`

## NetCDF files

Files: `ISO3-DATASET.zs.nc` (`.zs` denotes a file with zonal statistics)

NetCDF (Network Common Data Form) is a widely used, self-describing file format
designed to store multidimensional scientific data. It is especially common in
climate, hydrology, and geospatial workflows because it efficiently stores
arrays with labeled dimensions, coordinates, and metadata.

Each .nc file contains data for either one or multiple variables indexed by two
dimensions:
- *time*: a sequence of timestamps, usually monthly, but can be yearly or every
  10-day for certain drought indices
- *region* — a unique identifier for an administrative unit

Static datasets only have one dimension *region*.

Global static datasets that are not country specific only have one dimension *time*.

The `geoglue_config` attribute for each variable records provenance information
describing how the file was generated, recording the input files, resampling
steps and zonal statistics operations.

### Python

Loading the datasets can be done using [xarray](https://docs.xarray.dev):

```python
>>> import xarray as xr
>>> ds = xr.open_dataset("BRA-reanalysis_monthly.zs.nc")
>>> ds
<xarray.Dataset> Size: 18MB
Dimensions:  (time: 130, region: 5572)
Coordinates:
  * time     (time) datetime64[ns] 1kB 2015-01-01 2015-02-01 ... 2025-10-01
  * region   (region) <U7 156kB '1100015' '1100023' ... '5222302' '5300108'
Data variables:
    t2m      (time, region) float64 6MB ...
    rh       (time, region) float64 6MB ...
    tp       (time, region) float64 6MB ...
```

You can select a variable using dot notation: `ds.t2m`:
```python
>>> ds.t2m
<xarray.DataArray 't2m' (time: 130, region: 5572)> Size: 6MB
array([[297.628837, 298.326368, 298.525626, ..., 299.874056, 298.796799,
        297.370949],
       [297.74573 , 298.232338, 298.382022, ..., 297.89839 , 297.419462,
        295.622281],
       [297.692512, 298.287867, 298.43591 , ..., 297.468852, 296.793479,
        294.90325 ],
       ...,
       [299.034097, 300.798496, 298.372038, ..., 296.97634 , 297.248257,
        295.013976],
       [300.136459, 300.674798, 300.611578, ..., 299.240021, 299.967851,
        297.151645],
       [299.395087, 300.248362, 299.584573, ..., 299.621426, 299.952163,
        297.164652]], shape=(130, 5572))
Coordinates:
  * time     (time) datetime64[ns] 1kB 2015-01-01 2015-02-01 ... 2025-10-01
  * region   (region) <U7 156kB '1100015' '1100023' ... '5222302' '5300108'
Attributes: (12/32)
    standard_name:                            unknown
    long_name:                                2 metre temperature
    units:                                    K
    GRIB_paramId:                             167
    GRIB_dataType:                            an
    GRIB_numberOfPoints:                      1038240
    ...                                       ...
    GRIB_missingValue:                        3.4028234663852886e+38
    GRIB_name:                                2 metre temperature
    GRIB_shortName:                           2t
    GRIB_totalNumber:                         0
    GRIB_units:                               K
    geoglue_config:                           raster=data/country/BRA-2015-re...
```

You can convert to a Pandas dataframe:
```python
>>> ds.t2m.to_pandas()
region         1100015     1100023     1100031     1100049  ...     5222054     5222203     5222302     5300108
time                                                        ...
2015-01-01  297.628837  298.326368  298.525626  298.179949  ...  300.132502  299.874056  298.796799  297.370949
2015-02-01  297.745730  298.232338  298.382022  298.132472  ...  298.247981  297.898390  297.419462  295.622281
2015-03-01  297.692512  298.287867  298.435910  298.291782  ...  297.276894  297.468852  296.793479  294.903250
2015-04-01  297.978838  298.634391  298.416723  298.463248  ...  298.267893  297.792013  297.394277  295.373781
2015-05-01  297.358387  298.263860  297.631844  297.919691  ...  296.361550  296.494179  296.269553  293.777373
...                ...         ...         ...         ...  ...         ...         ...         ...         ...
2025-06-01  297.552149  299.401889  297.191864  298.137024  ...  295.623618  295.451524  295.810297  293.225580
2025-07-01  296.951604  299.219496  295.780810  297.359996  ...  294.944747  295.028252  295.251513  292.978995
2025-08-01  299.034097  300.798496  298.372038  299.828918  ...  297.293563  296.976340  297.248257  295.013976
2025-09-01  300.136459  300.674798  300.611578  300.524408  ...  300.536674  299.240021  299.967851  297.151645
2025-10-01  299.395087  300.248362  299.584573  299.937839  ...  300.324607  299.621426  299.952163  297.164652
```

... or look at how the data was generated
```python
>>> print(ds.t2m.attrs["geoglue_config"])
raster=data/country/BRA-2015-reanalysis_monthly.t2m.nc shapefile=data/geometry/BR_Municipios_2023.shp shapefile_id=CD_MUN output=output/zs/BRA-2015-reanalysis_monthly.t2m.zs.nc operation=weighted_mean(coverage_weight=area_spherical_km2,default_weight=0) weights=data/worldpop/bra_pop_2015_CN_1km_R2025A_UA_v1.tif resample=remapbil
raster=data/country/BRA-2016-reanalysis_monthly.t2m.nc shapefile=data/geometry/BR_Municipios_2023.shp shapefile_id=CD_MUN output=output/zs/BRA-2016-reanalysis_monthly.t2m.zs.nc operation=weighted_mean(coverage_weight=area_spherical_km2,default_weight=0) weights=data/worldpop/bra_pop_2016_CN_1km_R2025A_UA_v1.tif resample=remapbil
raster=data/country/BRA-2017-reanalysis_monthly.t2m.nc shapefile=data/geometry/BR_Municipios_2023.shp shapefile_id=CD_MUN output=output/zs/BRA-2017-reanalysis_monthly.t2m.zs.nc operation=weighted_mean(coverage_weight=area_spherical_km2,default_weight=0) weights=data/worldpop/bra_pop_2017_CN_1km_R2025A_UA_v1.tif resample=remapbil
```

For single variable datasets, you can directly load the dataarray
```python
>>> da = xr.open_dataarray("BRA-gdp_pc.zs.nc")
>>> da
<xarray.DataArray 'gdp_pc' (time: 8, region: 5572)> Size: 357kB
[44576 values with dtype=float64]
Coordinates:
  * time     (time) datetime64[ns] 64B 2015-01-01 2016-01-01 ... 2022-01-01
  * region   (region) <U7 156kB '1100015' '1100023' ... '5222302' '5300108'
Attributes:
    long_name:           GDP per capita by purchasing power parity (PPP)
    AREA_OR_POINT:       Area
    STATISTICS_MAXIMUM:  251897
    STATISTICS_MEAN:     -9999
    STATISTICS_MINIMUM:  147
    STATISTICS_STDDEV:   -9999
    source:              https://zenodo.org/records/16741980/files/rast_adm2_...
    geoglue_config:      raster=data/country/BRA-2015-gdp_pc.nc shapefile=dat...
```

### R

...

## Inventory

Here is a list of all non-epidemiological datasets included in the data portal.
Note that certain files can contain multiple variables, these are described in
the next section, with the section header being the (partial) name of the file.
Country-level datasets (anything marked not global) have the filename form
`ISO3-*-dataset.zs.nc`. This text is generated using the
[`src/inventory.py`](../src/inventory.py) script. A few datasets do not have
data for all the countries listed above.

```shell
 1. ccvi                       BRA CRI DOM IDN LKA MEX PER PRI SGP SLV THA
 2. gdp_pc                     BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
 3. population                 BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
 4. reanalysis_monthly         BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
 5. seasonal_forecast_monthly  BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
 6. spa01                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
 7. spa03                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
 8. spa06                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
 9. spa12                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
10. spe01                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
11. spe03                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
12. spe06                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
13. spe12                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
14. surv_wmean                 BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
15. swvl1                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
16. urban                      BLM BRA BRB CRI DOM GRD IDN LKA MAF MEX PER PRI SGP SLV THA
17. w_piped                    BRA DOM IDN LKA MEX PER SLV THA
18. elninossta                 global
19. pandemic_phase             global
```


## Datasets

### elninossta

- *Dataset*: El-Nino Sea Surface Temperature anomaly
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *Coordinates*: time
- *License*: public domain

Variable: ssta (K)

### reanalysis_monthly

- *Dataset*: Monthly averages of ERA5 reanalysis
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variables:
- t2m: 2 meters air temperature (K)
- rh: Relative humidity, expressed as a fraction between 0 and 1 (unitless)
- tp: Total precipitation (m), using `remapdis` for resampling and `area_weighted_sum` for zonal statistics

*Dataset notes*: Relative humidity was calculated using
`metpy.calc.relative_humidity_from_dewpoint()`

If using this dataset, please cite:

> Hersbach, H., Bell, B., Berrisford, P., Biavati, G., Horányi, A., Muñoz
> Sabater, J., Nicolas, J., Peubey, C., Radu, R., Rozum, I., Schepers, D.,
> Simmons, A., Soci, C., Dee, D., Thépaut, J-N. (2023): ERA5 monthly averaged
> data on single levels from 1940 to present. Copernicus Climate Change Service
> (C3S) Climate Data Store (CDS), DOI: 10.24381/cds.f17050d7 (Accessed on
> 2025-11-18)

### seasonal_farecast_monthly

- *Dataset*: Seasonal monthly forecasts (Copernicus)
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *Coordinates*: (time, month, region)
- *License*: CC-BY-4.0

Variables:
- t2m: 2 meters air temperature (K)
- mn2t24: Minimum air temperature in a 24h period (K)
- mx2t24: Maximum air temperature in a 24h period (K)
- rh: Relative humidity, expressed as a fraction between 0 and 1 (unitless)
- tp: Total precipitation (m), using `remapdis` for resampling and `area_weighted_sum` for zonal statistics

*Dataset notes*: The additional coordinate `month` in this dataset represents
the forecast lead time and ranges from 1..6 for one to six months ahead forecast
starting at a particular `time` coordinate. Relative humidity was calculated
using `metpy.calc.relative_humidity_from_dewpoint()`. Total precipitation was
calculated from the source precipitation rate variable (`tprate`) by multiplying
the number of seconds for each forecast duration.

If using this dataset, please cite:

> Copernicus Climate Change Service, Climate Data Store, (2018): Seasonal
> forecast monthly statistics on single levels. Copernicus Climate Change
> Service (C3S) Climate Data Store (CDS). DOI: 10.24381/cds.68dd14c3 (Accessed
> on 2025-11-25)

### spa01

- *Dataset*: 10-day Standardized Precipitation Index, 1-month accumulation
  period (SPI-1), ERA5
- *Temporal resolution*: ~every 10 days, 01, 11, 21 of a month
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variable: spa01 (unitless)

*Dataset notes*: Interpolation for NA values was performed with manual checks to ensure interpolation only covered a small region for the countries under consideration.

If using this dataset, please cite:

> European Drought Observatory, https://drought.emergency.copernicus.eu (C)
> European Commission - JRC, 2012 - 202x.

The following reference must be mentioned as well:

> C. Cammalleri, P. Barbosa, J. V. Vogt. (2020) Evaluating simulated daily
> discharge for operational hydrological drought monitoring in the Global
> Drought Observatory (GDO). Hydrological Sciences Journal 65:8, pages
> 1316-1325.

### spa03

- *Dataset*: 10-day Standardized Precipitation Index, 3-months accumulation period (SPI-3), ERA5
- *Temporal resolution*: ~every 10 days, 01, 11, 21 of a month
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variable: spa03 (unitless)

*Dataset notes*: Interpolation for NA values was performed with manual checks to ensure interpolation only covered a small region for the countries under consideration.

If using this dataset, please cite:

> European Drought Observatory, https://drought.emergency.copernicus.eu (C)
> European Commission - JRC, 2012 - 202x.

The following reference must be mentioned as well:

> C. Cammalleri, P. Barbosa, J. V. Vogt. (2020) Evaluating simulated daily
> discharge for operational hydrological drought monitoring in the Global
> Drought Observatory (GDO). Hydrological Sciences Journal 65:8, pages
> 1316-1325.

### spa06

- *Dataset*: Standardized Precipitation Index, 6-months accumulation period (SPI-6), ERA5
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variable: spa06 (unitless)

*Dataset notes*: Interpolation for NA values was performed with manual checks to ensure interpolation only covered a small region for the countries under consideration.

If using this dataset, please cite:

> European Drought Observatory, https://drought.emergency.copernicus.eu (C)
> European Commission - JRC, 2012 - 202x.

The following reference must be mentioned as well:

> C. Cammalleri, P. Barbosa, J. V. Vogt. (2020) Evaluating simulated daily
> discharge for operational hydrological drought monitoring in the Global
> Drought Observatory (GDO). Hydrological Sciences Journal 65:8, pages
> 1316-1325.

### spa12

- *Dataset*: Standardized Precipitation Index, 12-months accumulation period (SPI-12), ERA5
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variable: spa12 (unitless)

*Dataset notes*: Interpolation for NA values was performed with manual checks to ensure interpolation only covered a small region for the countries under consideration.

If using this dataset, please cite:

> European Drought Observatory, https://drought.emergency.copernicus.eu (C)
> European Commission - JRC, 2012 - 202x.

The following reference must be mentioned as well:

> C. Cammalleri, P. Barbosa, J. V. Vogt. (2020) Evaluating simulated daily
> discharge for operational hydrological drought monitoring in the Global
> Drought Observatory (GDO). Hydrological Sciences Journal 65:8, pages
> 1316-1325.

### spe01

- *Dataset*: 10-day Standardized Precipitation-Evapotranspiration Index,
  1-month accumulation period (SPEI-1), ERA5
- *Temporal resolution*: ~every 10 days, 01, 11, 21 of a month
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variable: spe01 (unitless)

*Dataset notes*: Interpolation for NA values was performed with manual checks to ensure interpolation only covered a small region for the countries under consideration. Data was [clipped to -3.09 to 3.09](https://github.com/monocongo/climate_indices/blob/master/src/climate_indices/indices.py), where 90% of SPEI values lie, to avoid `inf` propagation.

If using this dataset, please cite:

> European Drought Observatory, https://drought.emergency.copernicus.eu (C)
> European Commission - JRC, 2012 - 202x.

The following references must be mentioned as well:

> C. Cammalleri, P. Barbosa, J. V. Vogt. (2020) Evaluating simulated daily
> discharge for operational hydrological drought monitoring in the Global
> Drought Observatory (GDO). Hydrological Sciences Journal 65:8, pages
> 1316-1325.

> Vicente-Serrano S.M., Santiago Beguería, Juan I. López-Moreno, (2010) A
> Multi-scalar drought index sensitive to global warming: The Standardized
> Precipitation Evapotranspiration Index - SPEI. Journal of Climate 23:
> 1696-1718.

### spe03

- *Dataset*: 10-day Standardized Precipitation-Evapotranspiration Index,
  3-month accumulation period (SPEI-3), ERA5
- *Temporal resolution*: ~every 10 days, 01, 11, 21 of a month
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variable: spe03 (unitless)

*Dataset notes*: Interpolation for NA values was performed with manual checks to ensure interpolation only covered a small region for the countries under consideration. Data was [clipped to -3.09 to 3.09](https://github.com/monocongo/climate_indices/blob/master/src/climate_indices/indices.py), where 90% of SPEI values lie, to avoid `inf` propagation.

If using this dataset, please cite:

> European Drought Observatory, https://drought.emergency.copernicus.eu (C)
> European Commission - JRC, 2012 - 202x.

The following references must be mentioned as well:

> C. Cammalleri, P. Barbosa, J. V. Vogt. (2020) Evaluating simulated daily
> discharge for operational hydrological drought monitoring in the Global
> Drought Observatory (GDO). Hydrological Sciences Journal 65:8, pages
> 1316-1325.

> Vicente-Serrano S.M., Santiago Beguería, Juan I. López-Moreno, (2010) A
> Multi-scalar drought index sensitive to global warming: The Standardized
> Precipitation Evapotranspiration Index - SPEI. Journal of Climate 23:
> 1696-1718.

### spe06

- *Dataset*: Standardized Precipitation-Evapotranspiration Index, 6-months
  accumulation period (SPEI-6), ERA5
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variable: spe06 (unitless)

*Dataset notes*: Interpolation for NA values was performed with manual checks to ensure interpolation only covered a small region for the countries under consideration. Data was [clipped to -3.09 to 3.09](https://github.com/monocongo/climate_indices/blob/master/src/climate_indices/indices.py), where 90% of SPEI values lie, to avoid `inf` propagation.

If using this dataset, please cite:

> European Drought Observatory, https://drought.emergency.copernicus.eu (C)
> European Commission - JRC, 2012 - 202x.

The following references must be mentioned as well:

> C. Cammalleri, P. Barbosa, J. V. Vogt. (2020) Evaluating simulated daily
> discharge for operational hydrological drought monitoring in the Global
> Drought Observatory (GDO). Hydrological Sciences Journal 65:8, pages
> 1316-1325.

> Vicente-Serrano S.M., Santiago Beguería, Juan I. López-Moreno, (2010) A
> Multi-scalar drought index sensitive to global warming: The Standardized
> Precipitation Evapotranspiration Index - SPEI. Journal of Climate 23:
> 1696-1718.

### spe12

- *Dataset*: Standardized Precipitation-Evapotranspiration Index, 12-months
  accumulation period (SPEI-12), ERA5
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variable: spe12 (unitless)

*Dataset notes*: Interpolation for NA values was performed with manual checks to ensure interpolation only covered a small region for the countries under consideration. Data was [clipped to -3.09 to 3.09](https://github.com/monocongo/climate_indices/blob/master/src/climate_indices/indices.py), where 90% of SPEI values lie, to avoid `inf` propagation.

If using this dataset, please cite:

> European Drought Observatory, https://drought.emergency.copernicus.eu (C)
> European Commission - JRC, 2012 - 202x.

The following references must be mentioned as well:

> C. Cammalleri, P. Barbosa, J. V. Vogt. (2020) Evaluating simulated daily
> discharge for operational hydrological drought monitoring in the Global
> Drought Observatory (GDO). Hydrological Sciences Journal 65:8, pages
> 1316-1325.

> Vicente-Serrano S.M., Santiago Beguería, Juan I. López-Moreno, (2010) A
> Multi-scalar drought index sensitive to global warming: The Standardized
> Precipitation Evapotranspiration Index - SPEI. Journal of Climate 23:
> 1696-1718.

### swvl1

- *Dataset*: Volumetric soil water layer 1
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0
- *No spatial extent*, this is global data

Variables: swvl1 (m**3 m**-3)

*Dataset notes*: Data was clipped to (0, 1) post-processing to remove spurious negative values.

If using this dataset, please cite:

> Hersbach, H., Bell, B., Berrisford, P., Biavati, G., Horányi, A., Muñoz
> Sabater, J., Nicolas, J., Peubey, C., Radu, R., Rozum, I., Schepers, D.,
> Simmons, A., Soci, C., Dee, D., Thépaut, J-N. (2023): ERA5 monthly averaged
> data on single levels from 1940 to present. Copernicus Climate Change Service
> (C3S) Climate Data Store (CDS), DOI: 10.24381/cds.f17050d7 (Accessed on
> 2025-11-18)

### pandemic_phase

- *Dataset*: Pandemic Phase Category
- *Temporal resolution*: monthly
- *Temporal extent*: 2015-2025
- *Coordinates*: time
- *No spatial extent*, this is global data

Variables: pandemic_phase (categorical):

0. pre_pandemic
1. pandemic_acute
2. pandemic_transition
3. post_pandemic

### population

- *Dataset*: Population count, density and shapefile area
- *Temporal resolution*: yearly
- *Temporal extent*: 2015-2025
- *License*: CC-BY-4.0

Variables:
- pop_count: Population count from constrained estimates (unitless)
- area: Area of administrative divisions in square kilometers in [EPSG:8857](https://epsg.io/8857) (km^2)
- pop_density: Population density, derived from pop_count divided by area (km^{-2})

*Dataset notes*: No resampling was performed for this dataset, and the `sum`
operation was used to aggregate population counts in an administrative level.

If using this dataset, please cite:

> Bondarenko M., Priyatikanto R., Tejedor-Garavito N., Zhang W., McKeen T.,
> Cunningham A., Woods T., Hilton J., Cihan D., Nosatiuk B., Brinkhoff T.,
> Tatem A., Sorichetta A.. Constrained estimates of 2015-2030 total number of
> people per grid square at a resolution of 30 arc (approximately 1km at the
> equator) R2025A version v1. Global Demographic Data Project - Funded by The
> Bill and Melinda Gates Foundation (INV-045237). WorldPop - School of
> Geography and Environmental Science, University of Southampton.
> DOI:10.5258/SOTON/WP00840

### urban

- *Dataset*: Fraction of urban areas
- *Temporal resolution*: static
- *Temporal extent*: static
- *License*: CC-BY-4.0

Variables: urban (unitless)

*Dataset notes*: The source GeoTIFF file in WGS84 was converted to NetCDF with
urban=1 and setting rural=0 (was 2 in the original data). Zonal statistics
(averaging) was performed without resampling to population density due to
dataset size, and also as urban/rural and population density would be
correlated. Grid cells without information (NaN) were considered non-urban (0).

If using this dataset, please cite:

> Liu, Z., Huang, S., Fang, C. et al. Global urban and rural settlement dataset
> from 2000 to 2020. Sci Data 11, 1359 (2024).
> https://doi.org/10.1038/s41597-024-04195-y

### ccvi

- *Dataset*: Climate Conflict Vulnerability Index
- *Temporal resolution*: quarterly
- *Temporal extent*: 2015-2023
- *License*: CC-BY-NC-4.0

Variables (units, description)
- VUL_socioeconomic_deprivation: Index of socioeconomic deprivation
- VUL_socioeconomic_inequality: Index of socioeconomic inequality

*Note*: One municipality for Brazil (Fernando de Noronha), which is an archipelago off the coast has no data from CCVI.

If using this dataset, please cite:

> Mittermaier, D; Merschroth, S; Šedová, B; Auer, C; Bohne, T; Ferri, S;
> Slouma, S; Michelini, S; Gottwick, V. (2025). The Climate Conflict
> Vulnerability Index (CCVI) - Technical Documentation v1.5. Available online
> at climate-conflict.org

### gdp_pc

- *Dataset*: Gross Domestic Product per capita, by purchasing power parity (PPP)
- *Temporal resolution*: yearly
- *Temporal extent*: 2015-2022
- *License*: CC-BY-4.0

Variable: gdp_pc (USD in 2017 international dollars)

If using this dataset, please cite:

> Kummu, M., Kosonen, M. & Masoumzadeh Sayyar, S. 2025.
> Downscaled gridded global dataset for gross domestic product (GDP)
> per capita PPP over 1990–2022. Scientific Data 12: 178.
> https://doi.org/10.1038/s41597-025-04487-x

### surv_wmean

- *Dataset*: Surveillance and reporting capacity
- *Temporal resolution*: static (2025)
- *Temporal extent*: static
- *License*: CC-BY-4.0

Variable: surv_mean (fraction between 0 and 1)

If using this dataset, please cite:

> Lim, A., Shearer, F.M., Sewalk, K. et al. The overlapping global distribution
> of dengue, chikungunya, Zika and yellow fever. Nat Commun 16, 3418 (2025).
> https://doi.org/10.1038/s41467-025-58609-5

### w_piped

- *Dataset*: Access to drinking water and sanitation facilities
- *Temporal resolution*: yearly, 2000-2017
- *Temporal extent*: static
- *License*: unknown

Variable: w_piped (access to piped water, percentage)

*Dataset notes*: We use a static snapshot by averaging data from 2015-2017 for
`w_piped` and using population data from 2016 as the weighting raster.

If using this dataset, please cite:

> Deshpande, A., Miller-Petrie, M. K., Lindstedt, P. A., Baumann, M. M.,
> Johnson, K. B., Blacker, B. F., ... & Darwish, A. H. (2020). Mapping
> geographical inequalities in access to drinking water and sanitation facilities
> in low-income and middle-income countries, 2000–17. The Lancet Global Health,
> 8(9), e1162-e1185.
