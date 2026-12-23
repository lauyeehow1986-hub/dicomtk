# 2D Polygon Rasterization

Rasterizes a 2D planar polygon into a binary mask of dimensions
`height x width`.

## Usage

``` r
rasterize_polygon_2d(coords, width, height)
```

## Arguments

- coords:

  A 2-column numeric matrix of 1-based (row, column) vertex coordinates,
  as returned by
  [`trace_contours_2d()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/trace_contours_2d.md).
  For (x, y) coordinates swap the columns: `coords[, 2:1]`.

- width:

  Grid width (number of columns).

- height:

  Grid height (number of rows).

## Value

A logical matrix of dimension `height x width`.

## Details

A pixel belongs to the mask when its centre lies inside the polygon or
on its edge.

## Examples

``` r
poly <- matrix(c(5, 5, 15, 5, 15, 15, 5, 15), ncol = 2, byrow = TRUE)
m <- rasterize_polygon_2d(poly, 20L, 20L)
sum(m)
#> [1] 121
```
