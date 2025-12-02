# Mexico


**Generated:** 2025-12-02 17:46:37

## Summary

- **Spatial Resolution:** Admin 2
- **Total Cases:** 1920513
- **Region Names:** 17012, 22013, 28038, 18017, 14120, 12001, 12075, 30116, 20467, 14015, 12042, 12029, 14067, 06002, 27004, 07101, 31008, 14098, 25013, 17006, 30191, 12027, 23005, 30193, 07089, 17030, 28003, 25011, 05033, 12035, 31050, 30105, 14039, 12059, 25006, 04002, 30181, 14043, 20324, 20334, 16081, 14037, 12044, 12021, 28009, 16059, 27005, 27016, 18020, 16102, 16052, 14021, 27014, 12022, 18004, 20184, 27010, 31101, 30131, 07041, 17007, 20399, 14083, 06007, 16075, 14101, 12073, 20482, 16011, 30108...

## Notes
MEXICO GAPS 
 On further investigation the data available on the GOB Mexico site is commonly missing december. 
                              The last report from each year is early in the month and typically only contains cases from november + very early december, and the report from the next year (jan, fec) doesn't go back to december either.

## Plot

![](epi_plot.png)

## Sample Epi Data

```
# A tibble: 6 × 5
# Groups:   Month [1]
  Region Month      Cases Spatial_Resolution Month_For_Plotting
  <chr>  <date>     <int> <chr>              <date>            
1 17012  2025-01-01    41 Admin 2            2025-01-01        
2 22013  2025-01-01    12 Admin 2            2025-01-01        
3 28038  2025-01-01   218 Admin 2            2025-01-01        
4 18017  2025-01-01   132 Admin 2            2025-01-01        
5 14120  2025-01-01   321 Admin 2            2025-01-01        
6 12001  2025-01-01   302 Admin 2            2025-01-01        
```

## Structure (str)

```
gropd_df [86,304 × 5] (S3: grouped_df/tbl_df/tbl/data.frame)
 $ Region            : chr [1:86304] "17012" "22013" "28038" "18017" ...
 $ Month             : Date[1:86304], format: "2025-01-01" "2025-01-01" "2025-01-01" "2025-01-01" ...
 $ Cases             : int [1:86304] 41 12 218 132 321 302 28 6 3 64 ...
 $ Spatial_Resolution: chr [1:86304] "Admin 2" "Admin 2" "Admin 2" "Admin 2" ...
 $ Month_For_Plotting: Date[1:86304], format: "2025-01-01" "2025-01-01" "2025-01-01" "2025-01-01" ...
```

_This README was generated automatically from the provided data frame._
