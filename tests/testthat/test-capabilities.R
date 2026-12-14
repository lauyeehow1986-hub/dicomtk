test_that("dicom_capabilities() returns a named logical vector", {
  caps <- dicom_capabilities()
  expect_type(caps, "logical")
  expect_false(anyNA(caps))
  expect_true(all(c("dcmtk_library", "jpeg", "jpeg_ls", "rle", "network") %in% names(caps)))
  expect_true(caps[["rle"]])
  expect_true(caps[["network"]])
})

test_that("dicom_capabilities(what) subsets and validates names", {
  expect_named(dicom_capabilities(c("jpeg", "rle")), c("jpeg", "rle"))
  expect_error(dicom_capabilities("bogus"), "Unknown capabilit")
})

test_that("dicom_capabilities() agrees with dicom_codecs()", {
  cod <- dicom_codecs()
  expect_identical(
    dicom_capabilities("jpeg_lossless")[[1]],
    any(cod$decodable[cod$transfer_syntax %in% c("1.2.840.10008.1.2.4.57", "1.2.840.10008.1.2.4.70")])
  )
})

test_that("jpeg capability tracks DCMTK tool availability", {
  skip_if(dicomtk:::cpp_dcmtk_linked(), "DCMTK library linked")
  local_mocked_bindings(dcmtk_find_bin = function(tool) "")
  caps <- dicom_capabilities()
  expect_false(caps[["jpeg"]])
  expect_false(caps[["dcmtk_tools"]])
  expect_true(caps[["rle"]])
})
