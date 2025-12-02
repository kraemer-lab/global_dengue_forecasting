# Thailand


**Generated:** 2025-12-02 17:46:19

## Summary

- **Spatial Resolution:** Admin 1
- **Total Cases:** 393198
- **Region Names:** Ratchaburi, Pathum Thani, Amnat Charoen, Chonburi, Si Saket, Krabi, Phichit, Roi Et, Bungkan, Ranong, Phuket, Chiang Mai, Phangnga, Yasothon, Mae Hong Son, Yala, Samut Sakhon, Trang, Nakhon Phanom, Trad, Narathiwat, Phatthalung, Sa Kaeo, Buriram, Ang Thong, Phra Nakhon Si Ayudhya, Ubon Ratchathani, Songkhla, Chumphon, Chainat, Surin, Udon Thani, Sakon Nakhon, Lamphun, Nonthaburi, Bangkok, Nakhon Ratchasima, Suphanburi, Satun, Phayao, Sukhothai, Chanthaburi, Chachoengsao, Prachuap Khilikhan, Phetchabun, Maha Sarakham, Kalasin, Kampaeng Phet, Nakhon Sawan, Lampang, Surat Thani, Uthai Thani, Khon Kaen, Nakhon Nayok, Chiang Rai, Samut Prakarn, Samut Songkham, Chaiyaphum, Pattani, Lopburi, Mukdahan, Tak, Phrae, Nakhon Pathom, Uttaradit, Kanchanaburi, Nong Bua Lamphu, Phachinburi, Nan, Phetchaburi...

## Notes
tried to use Yaldas data but it only goes back to 2020 so let's stick with opendengue

## Plot

![](epi_plot.png)

## Sample Epi Data

```
# A tibble: 6 × 5
  Country  Region        Month      Cases Spatial_Resolution
  <chr>    <chr>         <date>     <dbl> <chr>             
1 THAILAND Ratchaburi    2015-01-01    53 Admin 1           
2 THAILAND Pathum Thani  2015-01-01    11 Admin 1           
3 THAILAND Amnat Charoen 2015-01-01     1 Admin 1           
4 THAILAND Chonburi      2015-01-01    64 Admin 1           
5 THAILAND Si Saket      2015-01-01     9 Admin 1           
6 THAILAND Krabi         2015-01-01    21 Admin 1           
```

## Structure (str)

```
tibble [7,392 × 5] (S3: tbl_df/tbl/data.frame)
 $ Country           : chr [1:7392] "THAILAND" "THAILAND" "THAILAND" "THAILAND" ...
 $ Region            : chr [1:7392] "Ratchaburi" "Pathum Thani" "Amnat Charoen" "Chonburi" ...
 $ Month             : Date[1:7392], format: "2015-01-01" "2015-01-01" "2015-01-01" "2015-01-01" ...
 $ Cases             : num [1:7392] 53 11 1 64 9 21 0 10 0 17 ...
 $ Spatial_Resolution: chr [1:7392] "Admin 1" "Admin 1" "Admin 1" "Admin 1" ...
```

_This README was generated automatically from the provided data frame._
