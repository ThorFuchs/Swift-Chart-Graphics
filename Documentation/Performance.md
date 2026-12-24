# Performance

Time and memory for large inputs. `chart-gallery measure FILE` draws each chart in a process of its own, as a plan, an image and a PDF of 480 × 270 points. The numbers are from a [CI run](https://github.com/ThorFuchs/Swift-Chart-Graphics/actions/runs/51508104008) on a hosted Mac with macOS 27 in a release build, one measurement each. The first image of a process includes loading the fonts and Swift Charts, so small charts vary by some hundred milliseconds. No test compares these numbers, because the machine is shared.

| Chart | Rows | Plan | Image | PDF | PDF size | Peak memory |
| --- | --- | --- | --- | --- | --- | --- |
| Scatter | 100 | 1 ms | 314 ms | 207 ms | 63 kB | 37 MB |
| Scatter | 1000 | 6 ms | 121 ms | 109 ms | 137 kB | 40 MB |
| Scatter | 10000 | 88 ms | 718 ms | 877 ms | 871 kB | 74 MB |
| Line | 100 | 1 ms | 94 ms | 34 ms | 62 kB | 37 MB |
| Line | 1000 | 14 ms | 153 ms | 110 ms | 116 kB | 41 MB |
| Line | 10000 | 95 ms | 794 ms | 926 ms | 636 kB | 76 MB |
| Bars, one category per row | 100 | 1 ms | 191 ms | 103 ms | 54 kB | 42 MB |
| Bars, one category per row | 1000 | 9 ms | 1.0 s | 985 ms | 241 kB | 91 MB |
| Bars, one category per row | 10000 | 65 ms | 28.9 s | 26.5 s | 2050 kB | 645 MB |
| Matrix | 100 | 4 ms | 155 ms | 74 ms | 38 kB | 38 MB |
| Matrix | 961 | 14 ms | 200 ms | 197 ms | 57 kB | 48 MB |
| Matrix | 10000 | 104 ms | 925 ms | 1.2 s | 248 kB | 96 MB |
| Raster | 100 | 5 ms | 162 ms | 56 ms | 65 kB | 37 MB |
| Raster | 961 | 21 ms | 123 ms | 90 ms | 86 kB | 38 MB |
| Raster | 10000 | 164 ms | 407 ms | 457 ms | 292 kB | 56 MB |
| Vector field | 100 | 7 ms | 97 ms | 48 ms | 42 kB | 39 MB |
| Vector field | 961 | 42 ms | 307 ms | 280 ms | 121 kB | 60 MB |
| Vector field | 10000 | 345 ms | 2.7 s | 2.5 s | 957 kB | 245 MB |

10 000 rows is the most that a request accepts.

- Points, lines, matrices and rasters with 10 000 rows take about a second.
- Many categories are slow. A bar chart with 1000 names takes one second, and one with 10 000 names takes 20 to 30 seconds and 645 MB (two runs). The plot has no room for that many names anyway. Group or filter the data first.
- The plan checks 10 000 rows in 0.07 to 0.35 seconds.

These are the times to draw a whole chart once. Scrolling, zooming and real devices were not measured.
