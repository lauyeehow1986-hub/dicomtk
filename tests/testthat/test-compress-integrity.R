fixture <- function(name) {
  f <- system.file("extdata", "fixtures", name, package = "dicomtk")
  if (!nzchar(f)) f <- test_path("fixtures", name)
  skip_if_not(file.exists(f), paste("fixture not available:", name))
  f
}

test_that("RLE compression refuses pixel data it cannot represent", {
  # Both used to be written without any pixel data, with no error
  for (name in c("seg_binary_31x30.dcm", "ybr_full_422.dcm")) {
    out <- tempfile(fileext = ".dcm")
    expect_error(dicom_compress(fixture(name), out, method = "rle"), "RLE")
    expect_false(file.exists(out))
  }
})

test_that("lossy JPEG 2000 output is a new, derived SOP instance", {
  skip_if_not(dicom_capabilities("jpeg2000"), "built without OpenJPEG")
  src <- system.file("extdata", "example.dcm", package = "dicomtk")
  lossy <- dicom_compress(src, method = "j2k_lossy")
  lossless <- dicom_compress(src, method = "j2k")
  on.exit(unlink(c(lossy, lossless)))

  uid <- function(f, tag = "SOPInstanceUID") unname(dicom_tag_value(f, tag))
  expect_false(identical(uid(lossy), uid(src)))
  expect_identical(uid(lossy, "MediaStorageSOPInstanceUID"), uid(lossy))
  expect_match(dicom_tag_value(lossy, "ImageType"), "^DERIVED\\\\PRIMARY")

  expect_identical(uid(lossless), uid(src))
  expect_identical(dicom_tag_value(lossless, "ImageType"), dicom_tag_value(src, "ImageType"))
})
