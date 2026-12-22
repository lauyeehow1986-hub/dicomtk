# JPEG / JPEG-LS decompression via DCMTK (linked library or command-line tools)

make_compressed <- function(tool, args = character()) {
  bin <- dicomtk:::dcmtk_find_bin(tool)
  skip_if(!nzchar(bin), paste(tool, "not available"))
  src <- system.file("extdata", "example.dcm", package = "dicomtk")
  out <- tempfile(fileext = ".dcm")
  res <- suppressWarnings(system2(bin, c(args, shQuote(src), shQuote(out)),
                                  stdout = TRUE, stderr = TRUE))
  skip_if(!file.exists(out), paste(tool, "failed:", paste(res, collapse = " ")))
  list(src = src, out = out)
}

test_that("dicom_codecs() reports decoders as a tibble", {
  cod <- dicom_codecs()
  expect_s3_class(cod, "tbl_df")
  expect_true(all(c("transfer_syntax", "native", "library", "cli_tool", "decodable") %in% names(cod)))
  expect_true(cod$native[cod$transfer_syntax == "1.2.840.10008.1.2.5"])
  expect_true(cod$decodable[cod$transfer_syntax == "1.2.840.10008.1.2.1"])
})

test_that("Deflated files decompress natively without DCMTK tools", {
  f <- system.file("extdata", "fixtures", "ct32_deflate.dcm", package = "dicomtk")
  skip_if(!nzchar(f))
  cod <- dicom_codecs()
  expect_true(cod$native[cod$transfer_syntax == "1.2.840.10008.1.2.1.99"])
  dec <- dicom_decompress(f, backend = "native")
  on.exit(unlink(dec), add = TRUE)
  expect_equal(unname(dicom_tag_value(dec, "TransferSyntaxUID")), "1.2.840.10008.1.2.1")
  expect_equal(
    as.numeric(read_dicom_pixels(dec, rescale = FALSE)),
    as.numeric(read_dicom_pixels(f, rescale = FALSE))
  )
})

test_that("dcmdjpeg() losslessly decodes JPEG Lossless (SV1)", {
  f <- make_compressed("dcmcjpeg", "+e1")
  on.exit(unlink(f$out), add = TRUE)
  expect_equal(unname(dicom_tag_value(f$out, "TransferSyntaxUID")), "1.2.840.10008.1.2.4.70")

  dec <- dcmdjpeg(f$out)
  on.exit(unlink(dec), add = TRUE)
  expect_equal(unname(dicom_tag_value(dec, "TransferSyntaxUID")), "1.2.840.10008.1.2.1")
  expect_equal(
    as.numeric(read_dicom_pixels(dec, rescale = FALSE)),
    as.numeric(read_dicom_pixels(f$src, rescale = FALSE))
  )
})

test_that("dicom_decompress() decodes lossy JPEG Baseline", {
  f <- make_compressed("dcmcjpeg", "+eb")
  on.exit(unlink(f$out), add = TRUE)
  dec <- dicom_decompress(f$out)
  on.exit(unlink(dec), add = TRUE)
  expect_equal(unname(dicom_tag_value(dec, "TransferSyntaxUID")), "1.2.840.10008.1.2.1")
  expect_equal(
    dim(read_dicom_pixels(dec, rescale = FALSE)),
    dim(read_dicom_pixels(f$src, rescale = FALSE))
  )
})

test_that("dicom_decompress() losslessly decodes JPEG-LS", {
  f <- make_compressed("dcmcjpls")
  on.exit(unlink(f$out), add = TRUE)
  dec <- dicom_decompress(f$out)
  on.exit(unlink(dec), add = TRUE)
  expect_equal(
    as.numeric(read_dicom_pixels(dec, rescale = FALSE)),
    as.numeric(read_dicom_pixels(f$src, rescale = FALSE))
  )
})

test_that("native backend refuses JPEG and missing decoders give a helpful error", {
  f <- make_compressed("dcmcjpeg", "+e1")
  on.exit(unlink(f$out), add = TRUE)
  expect_error(dicom_decompress(f$out, backend = "native"), "native decoder cannot")

  skip_if(dicomtk:::cpp_dcmtk_linked(), "DCMTK library linked; auto always decodes")
  local_mocked_bindings(dcmtk_cli_tool = function(ts) NULL)
  expect_error(dicom_decompress(f$out), "No decoder available")
})
