# Regression tests for the bug-assessment fixes.

test_that("operational de-identification profiles compile", {
  for (nm in c("operational", "identity_preserve", "none")) {
    prof <- dicom_deid_profile(nm)
    expect_s3_class(prof, "dicom_deid_profile")
    expect_false(isTRUE(prof$patient_deid), info = nm)
  }
})

test_that("vol_uid() reads the field names read_dicom_volume() stores", {
  vol <- list(uids = list(study_uid = "1.2.3", series_uid = "1.2.3.4"))
  expect_equal(dicomtk:::vol_uid(vol, "study"), "1.2.3")
  expect_equal(dicomtk:::vol_uid(vol, "series"), "1.2.3.4")
  expect_null(dicomtk:::vol_uid(list(uids = list(study_uid = NA_character_)), "study"))
})

test_that("LLM local detection parses the host instead of prefix-matching", {
  is_local <- dicomtk:::llm_url_is_local
  expect_true(is_local("http://localhost:11434"))
  expect_true(is_local("http://127.0.0.1:8000/v1"))
  expect_false(is_local("http://localhost.example.com"))
  expect_false(is_local("http://127.0.0.1.example.net"))
  expect_false(dicom_llm("ollama", base_url = "https://ollama.example.com")$is_local)
  expect_true(dicom_llm("ollama", base_url = "127.0.0.1:11434")$is_local)
})

test_that("anonymized LLM metadata drops dates, times and person names", {
  dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")
  skip_if(!nzchar(dcm_file))
  ctx <- dicomtk:::prepare_llm_metadata_context(dcm_file, anonymize = TRUE)
  expect_false(grepl("\\((DA|DT|TM|PN)\\):", ctx))
})

test_that("dicom_ask() offline keyword fallback returns no NA rows", {
  dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")
  skip_if(!nzchar(dcm_file))
  ans <- dicom_ask(dcm_file, "What is the modality and rows?", llm = dicom_llm("offline"))
  expect_false(grepl("NA (NA)", ans, fixed = TRUE))
})

test_that("read-only SQL guard rejects replacement-scan file reads", {
  expect_error(validate_readonly_sql("SELECT * FROM '/etc/passwd'"))
  expect_error(validate_readonly_sql("SELECT * FROM series JOIN 'x.csv' USING (a)"))
  expect_error(validate_readonly_sql("SELECT * FROM read_ndjson('/tmp/x.json')"))
  expect_true(validate_readonly_sql("SELECT Modality FROM series WHERE Modality = 'CT'"))
})

test_that("archive index tolerates missing SOP/Series UIDs", {
  df <- data.frame(
    file = c("a.dcm", "b.dcm", "c.dcm"),
    StudyInstanceUID = c("1.1", "1.1", "1.1"),
    SeriesInstanceUID = c("1.1.1", NA, "1.1.1"),
    stringsAsFactors = FALSE
  )
  idx <- dicom_index_build(df, engine = "tibble")
  expect_equal(nrow(idx$tables$instances), 3L)
  expect_equal(sum(idx$tables$series$n_instances), 3L)
  expect_false(anyNA(idx$tables$series$SeriesInstanceUID))
})

test_that("de-identification keeps distinct outputs for same-named inputs", {
  rel <- dicomtk:::deid_common_relpaths(c("/a/b/pt1/IM1", "/a/b/pt2/IM1"))
  expect_equal(rel, c("pt1/IM1", "pt2/IM1"))
})

test_that("dicom_send() does not report un-sent files as successful", {
  dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")
  skip_if(!nzchar(dcm_file))
  conn <- dicom_connect("127.0.0.1", 11112L)
  expect_warning(res <- dicom_send(dcm_file, conn), "not implemented")
  expect_false(any(res$success))
})

test_that("sequence-level X action removes the whole sequence", {
  in_dcm <- tempfile(fileext = ".dcm")
  out_dcm <- tempfile(fileext = ".dcm")
  on.exit(unlink(c(in_dcm, out_dcm)), add = TRUE)
  dicomtk:::cpp_write_dicom_multiframe(
    pixels = as.double(1:16), dims = c(4L, 4L, 1L), out_path = in_dcm,
    meta_tags = c("Modality", "PatientID"), meta_values = c("CT", "PID1"),
    extra_sequences = list("(0010,1002)" = list(list(PatientID = "OTHER-ID-123")))
  )
  kp <- dicom_key_provider(passphrase = "test-secret", salt = "test-salt")
  dicomtk:::cpp_deid_file(
    in_path = in_dcm, out_path = out_dcm, profile_spec = dicom_deid_profile(),
    uid_key = dicomtk:::deid_get_subkey(kp, "uid"),
    pid_key = dicomtk:::deid_get_subkey(kp, "pid"),
    date_key = dicomtk:::deid_get_subkey(kp, "date")
  )
  hdr <- read_dicom(out_dcm, include_sequences = TRUE)
  expect_false(any(hdr$tag == "(0010,1002)"))
})
