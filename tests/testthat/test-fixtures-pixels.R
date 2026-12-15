# Pixel encodings (colour spaces, palettes, bit depths, 1-bit, SEG) checked
# against values decoded by pydicom / highdicom (see tools/make_fixtures.py).

fixture <- function(name) {
  path <- system.file("extdata", "fixtures", name, package = "dicomtk")
  if (!nzchar(path)) testthat::skip(paste("fixture not installed:", name))
  path
}

expected <- function() {
  jsonlite::fromJSON(fixture("expected.json"), simplifyVector = TRUE)
}

expect_pixels_like_pydicom <- function(nm, exp, ...) {
  px <- read_dicom_pixels(fixture(nm), rescale = FALSE, ...)
  expect_equal(dim(px), as.integer(exp[[nm]]$dim), info = nm)
  expect_equal(as.numeric(px), as.numeric(exp[[nm]]$pixels), info = nm)
  invisible(px)
}

test_that("RGB in both planar configurations and Big Endian decodes like pydicom", {
  exp <- expected()
  for (nm in c("rgb8_planar0.dcm", "rgb8_planar1.dcm", "rgb8_big_endian.dcm")) {
    px <- expect_pixels_like_pydicom(nm, exp)
    expect_equal(attr(px, "photometric"), "RGB", info = nm)
  }
  expect_equal(
    as.numeric(read_dicom_pixels(fixture("rgb8_planar1.dcm"))),
    as.numeric(read_dicom_pixels(fixture("rgb8_planar0.dcm")))
  )
})

test_that("YBR_FULL and YBR_FULL_422 are converted to RGB like pydicom", {
  exp <- expected()
  for (nm in c("ybr_full.dcm", "ybr_full_422.dcm")) {
    px <- expect_pixels_like_pydicom(nm, exp)
    expect_equal(attr(px, "photometric"), "RGB", info = nm)
    expect_equal(attr(px, "stored_photometric"), toupper(sub(".dcm", "", nm, fixed = TRUE)), info = nm)
  }
  # as_rgb = FALSE returns the stored YCbCr values, one triple per pixel.
  ybr <- read_dicom_pixels(fixture("ybr_full.dcm"), as_rgb = FALSE)
  expect_equal(dim(ybr), c(6L, 8L, 3L))
  expect_equal(attr(ybr, "photometric"), "YBR_FULL")
  expect_false(isTRUE(all.equal(as.numeric(ybr), as.numeric(exp[["ybr_full.dcm"]]$pixels))))
  ybr422 <- read_dicom_pixels(fixture("ybr_full_422.dcm"), as_rgb = FALSE)
  expect_equal(dim(ybr422), c(6L, 8L, 3L))
  # Horizontal pixel pairs share their chroma samples.
  expect_equal(ybr422[, 1, 2:3], ybr422[, 2, 2:3])
})

test_that("PALETTE COLOR indices are mapped through the lookup tables", {
  exp <- expected()
  for (nm in c("palette_lut16.dcm", "palette_lut8.dcm", "palette_offset.dcm")) {
    px <- expect_pixels_like_pydicom(nm, exp)
    expect_equal(attr(px, "photometric"), "RGB", info = nm)
    expect_equal(attr(px, "stored_photometric"), "PALETTE COLOR", info = nm)
    idx <- read_dicom_pixels(fixture(nm), as_rgb = FALSE)
    expect_equal(as.numeric(idx), as.numeric(exp[[nm]]$indices), info = nm)
  }
})

test_that("unused high bits are masked and signed values sign-extended", {
  exp <- expected()
  for (nm in c("mono8_bits6.dcm", "mono16_bits12.dcm", "mono16_signed12.dcm",
               "mono32_signed.dcm")) {
    expect_pixels_like_pydicom(nm, exp)
  }
  expect_true(any(read_dicom_pixels(fixture("mono16_signed12.dcm"), rescale = FALSE) < 0))
  expect_true(all(read_dicom_pixels(fixture("mono8_bits6.dcm"), rescale = FALSE) < 64))
})

test_that("multi-frame data keeps frame order and frame selection works", {
  exp <- expected()
  px <- expect_pixels_like_pydicom("mono16_3frames.dcm", exp)
  f2 <- read_dicom_pixels(fixture("mono16_3frames.dcm"), frame = 2L, rescale = FALSE)
  expect_equal(as.numeric(f2), as.numeric(px[, , 2]))
})

test_that("1-bit frames packed back to back (not byte aligned) decode correctly", {
  exp <- expected()
  px <- expect_pixels_like_pydicom("bits1_3frames.dcm", exp)
  expect_equal(dim(px), c(5L, 7L, 3L))
  expect_true(all(px %in% c(0, 1)))
})

test_that("read_dicom_seg() decodes a conformant highdicom binary SEG", {
  exp <- expected()[["seg_binary_31x30.dcm"]]
  seg <- read_dicom_seg(fixture("seg_binary_31x30.dcm"))
  expect_equal(dim(seg$mask), as.integer(exp$dim))
  expect_equal(as.numeric(seg$mask), as.numeric(exp$pixels))
})

test_that("write_dicom_seg() packs frames back to back and round-trips", {
  vol <- read_dicom_volume(fixture("ct32_explicit_le.dcm"))
  m <- array(0L, dim = c(32L, 32L, 1L))
  m[3:9, 4:20, 1] <- 1L
  seg <- dicom_seg(m, vol)
  out <- tempfile(fileext = ".dcm")
  on.exit(unlink(out))
  write_dicom_seg(seg, out)
  back <- read_dicom_pixels(out, rescale = FALSE)
  expect_equal(as.numeric(back), as.numeric(m[, , 1]))

  # 5 x 7 x 3: 105 bits -> 14 bytes (13 rounded up to even). Per-frame padding
  # would have produced 3 x 6 = 18 bytes.
  bits <- array(rbinom(105, 1, 0.5), dim = c(5L, 7L, 3L))
  packed <- dicomtk:::cpp_pack_bits(unlist(lapply(1:3, function(k) as.integer(t(bits[, , k])))))
  expect_length(packed, 14L)
})

test_that("pixel cleaning supports 32-bit and planar RGB data", {
  out <- tempfile(fileext = ".dcm")
  on.exit(unlink(out), add = TRUE)
  boxes <- matrix(c(1L, 1L, 2L, 2L), nrow = 1L)

  dicomtk:::cpp_clean_pixels_file(fixture("mono32_signed.dcm"), out, boxes, "blackout")
  px <- read_dicom_pixels(out, rescale = FALSE)
  expect_true(all(px[1:2, 1:2] == -1024))
  ref <- read_dicom_pixels(fixture("mono32_signed.dcm"), rescale = FALSE)
  expect_equal(px[3:4, ], ref[3:4, ])

  # Planar configuration 1: every colour plane of the box must be cleared.
  dicomtk:::cpp_clean_pixels_file(fixture("rgb8_planar1.dcm"), out, boxes, "blackout")
  rgb <- read_dicom_pixels(out, rescale = FALSE)
  expect_true(all(rgb[1:2, 1:2, ] == 0))
  ref <- read_dicom_pixels(fixture("rgb8_planar1.dcm"), rescale = FALSE)
  expect_equal(rgb[3:6, , ], ref[3:6, , ])

  expect_error(
    dicomtk:::cpp_clean_pixels_file(fixture("ybr_full_422.dcm"), out, boxes, "blackout"),
    "YBR_FULL_422"
  )
})

test_that("read_dicom_seg() returns segment labels", {
  seg <- read_dicom_seg(fixture("seg_binary_31x30.dcm"))
  expect_true("Lesion" %in% seg$segments$value[seg$segments$keyword == "SegmentLabel"])
})
