# dicomtk 0.7.0

### New features

* `dicom_decompress()` and `dcmdjpeg()` decode JPEG and JPEG-LS files through DCMTK (linked library or command-line tools), chosen with the new `backend` argument. Deflated and RLE files are decoded natively. `dicom_codecs()` lists what can be decoded in the current session.
* `dicom_capabilities()` reports the optional features available in the current session, like `base::capabilities()`.
* JPEG 2000 (`1.2.840.10008.1.2.4.90`, `.91`) and HTJ2K (`.201`, `.202`,
  `.203`) pixel data can now be decoded by `dicom_decompress()`. DCMTK's own
  JPEG 2000 module is a commercial OFFIS add-on, so decoding uses
  [OpenJPEG](https://www.openjpeg.org) (BSD-2-Clause) as an **optional**
  build-time dependency; HTJ2K needs OpenJPEG >= 2.5.0. `configure` finds it
  with `pkg-config`, failing that by searching the usual prefixes;
  `OPENJPEG_CFLAGS`/`OPENJPEG_LIBS` override the search and
  `DICOMTK_DISABLE_OPENJPEG=1` skips it. Builds without OpenJPEG are
  unaffected and report the codecs as unavailable.
* `dicom_compress()` gains `method = "j2k"` (JPEG 2000 Lossless,
  `1.2.840.10008.1.2.4.90`, reversible 5/3 wavelet) and
  `method = "j2k_lossy"` (`...4.91`, irreversible 9/7 wavelet at the new
  `ratio` argument). Three-sample RGB input uses the multi-component
  transform, so output carries `YBR_RCT`/`YBR_ICT` as PS3.5 A.4.4 requires and
  `dicom_decompress()` converts it back to `RGB`; lossy output also sets
  Lossy Image Compression (0028,2110), its ratio and method. There is no HTJ2K
  method: OpenJPEG decodes HTJ2K but cannot encode it.
* `dicom_info()` gains `openjpeg_version` and `htj2k` columns, and
  `dicom_capabilities()`'s `jpeg2000`/`htj2k` entries now become `TRUE` when
  OpenJPEG is linked in.
* `read_dicom_pixels()` gains `as_rgb`, and converts YBR_FULL, YBR_FULL_422 and PALETTE COLOR images to RGB by default.

### Deprecations

* Arguments of the original `dcmtk` package are accepted again by the legacy wrappers and signal lifecycle deprecations. DCMTK command-line flag strings are an error. See `?"legacy-dcmtk"` for how to migrate.

### Privacy and de-identification fixes

* Anonymized LLM requests no longer include dates, times, person names or free text, and all LLM functions warn before sending identifiable data to a remote endpoint.
* Sequences marked for removal (e.g. OtherPatientIDsSequence) are now removed.
* Random de-identification keys always come from a cryptographically secure generator; `openssl` is now an imported package.
* Pixel de-identification handles 8-, 16- and 32-bit and planar data, and refuses subsampled YBR data instead of leaving burned-in text unmasked.
* `dicom_deid()` no longer overwrites same-named files from different folders.
* The PS3.15 profile covers every attribute of Table E.1-1 (#21).

### Reading and writing fixes

* Deflated and Big Endian files, files without preamble or File Meta, ambiguous implicit VRs, and Specific Character Set (including ISO 2022) are read correctly.
* `read_dicom_pixels()` respects BitsStored, sign, planar configuration and 1-bit packing.
* DICOM SEG frames are packed contiguously, as PS3.5 requires, and segment labels are read.
* Written files are labelled with the transfer syntax actually used.
* GSPS, SR, SEG, RTSTRUCT and burned-in exports keep the source study and series UIDs.
* `validate_readonly_sql()` rejects host-file reads.
* `dicom_send()` over DIMSE no longer reports files as stored when only C-ECHO was performed.
* `dicom_modify()` leaves large binary elements intact (#2). RLE colour images are encoded and decoded with the segment layout PS3.5 requires (#6).
* RLE compression refuses 1-bit and chroma-subsampled images instead of writing a file without pixel data.
* `dicom_get()`, `dicom_send()` and `dicomweb_stow()` no longer overwrite same-named files when storing to a folder (#22).
* `dicom_echo()` checks the presentation context and the C-ECHO status, so a peer that refuses verification is no longer reported as reachable (#18).

### Segmentation, radiotherapy and annotation fixes

* SEG files record the position and segment of every frame, and segments of label maps stay apart (#8). RTSTRUCT contours are read and rasterized (#9).
* RTDOSE grids are read with their own geometry and scaling, and voxels outside the dose grid are left out of the DVH (#10). MR slices are rescaled with their own factors (#11).
* Every segment of a 4D mask is measured on its own (#17).
* The polygon rasterizer includes pixels on the polygon edge on all sides, and `wsi_annotations_to_mask()` no longer swaps rows and columns (#15, #16). `rasterize_polygon_2d()` takes (row, column) vertices, as now documented.
* `plot_dicom()` honours `frame` for grayscale stacks of three slices (#12).
* Burned-in annotations use (column, row) coordinates, and presentation states record the image each annotation belongs to (#14).
* FHIR `ImagingStudy` identifiers use `urn:oid:` values (#19).
* OMOP: unmapped measurements and units get concept 0 with a warning, a patient has one `person_id`, and missing study dates stay missing (#20).

---

# dicomtk 0.6.0

### Whole Slide Imaging (WSI) Pyramids & Sup 222 Annotations (Phase 7)

* **WSI Pyramid Reader & Tile Stitcher (`R/wsi.R`)**:
  - Added `dicom_synthesize_wsi()`, `read_dicom_wsi_pyramid()`, `wsi_extract_tile()`, and `wsi_stitch_region()` supporting `TILED_FULL` and `TILED_SPARSE` multi-resolution WSI pyramids with out-of-core tile extraction and cross-tile region stitching.
  - Added `dicom_wsi_annotations()` and `wsi_annotations_to_mask()` for Supplement 222 Microscopy Bulk Simple Annotations.

# dicomtk 0.5.0

### Interoperability, DuckDB/Parquet Index & OHDSI OMOP MI-CDM (Phase 4)

* **DICOMweb (PS3.18) & OAuth2 (`R/dicomweb.R`, `R/network.R`)**:
  - Extended `dicom_connect()` with Bearer, Basic, and OAuth2 client-credentials authentication (`auth` and custom `headers`) and wired `dicom_find()` / `dicom_send()` to delegate to DICOMweb when `dicomweb_url` is set.
  - Added `as_dicom_json()`, `from_dicom_json()`, `pack_multipart_dicom()`, `unpack_multipart_dicom()`, `dicomweb_qido()`, `dicomweb_wado()`, `dicomweb_stow()`, and `dicomweb_metadata()`.

* **HL7 FHIR R4/R5 Imaging & Synthea Linkage (`R/fhir.R`, `R/fhir-link.R`)**:
  - Added `as_fhir_imaging_study()`, `from_fhir_imaging_study()`, `as_fhir_imaging_selection()`, `as_fhir_diagnostic_report()`, `as_fhir_provenance()`, and `as_w3c_prov()`.
  - Added `fhir_post()`, `fhir_get()`, and `link_synthea_cohort()` for HAPI FHIR / Epic sandboxes and Synthea Coherent Data Set patient-imaging linkage.

* **DuckDB/Parquet Archive Index & Guardrailed NL-to-SQL (`R/archive-index.R`, `R/cohort-nl.R`)**:
  - Added `dicom_index_build()`, `dicom_index_query()`, and `dicom_index_close()` building normalized `studies`, `series`, and `instances` tables with Parquet export and pure-R tibble fallback.
  - Added `validate_readonly_sql()`, `dicom_cohort_nl()`, `export_cohort_spec()`, and `run_cohort_spec()` with strict read-only SQL enforcement blocking DDL/DML, multi-statements, comments, and host-file reader functions.

* **OHDSI OMOP Medical Imaging CDM (`R/omop-micdm.R`, `omop_imaging_concepts`)**:
  - Added `omop_imaging_concepts` dataset, `to_omop_image_occurrence()`, `to_omop_image_feature()`, and `write_omop_micdm()`.

---

# dicomtk 0.4.0

### Segmentation, Radiotherapy, Quantitative SR & Deep Learning Prep (Phase 2)

* **C++17 Scanline Rasterizer & Contour Tracer (`src/rcpp_rasterize.cpp`)**:
  - Added `rasterize_polygon_2d()`, `rasterize_polygons_2d()`, and `trace_contours_2d()` with exact even-odd fill rules, hole handling, and Moore-neighbor contour extraction.

* **DICOM Segmentation (`dicom_seg`)**:
  - Added `dicom_seg()`, `write_dicom_seg()`, and `as_labelmap()` supporting `BINARY` and `FRACTIONAL` DICOM SEG IODs with `SegmentSequence`, `SharedFunctionalGroupsSequence`, and `PerFrameFunctionalGroupsSequence`, inheriting directly from `dicom_volume`.

* **RTSTRUCT & RTDOSE Radiotherapy Suite**:
  - Added `rtstruct_to_seg()` and `seg_to_rtstruct()` for bidirectional conversion between 3D `dicom_seg` labelmaps and DICOM `RTSTRUCT` `ROIContourSequence` world-space polygons.
  - Added `dicom_dvh()` computing cumulative and differential Dose-Volume Histograms (DVH) and clinical dosimetric metrics (`D95`, `D90`, `D50`, `V20`, `min_dose`, `max_dose`, `mean_dose`, `volume_cc`) from `RTDOSE` and `dicom_seg` masks.

* **Quantitative SR (TID 1500) & Grayscale Presentation States (GSPS)**:
  - Added `dicom_sr_tid1500()` and `read_sr_tid1500()` for DICOM TID 1500 Measurement Reports.
  - Added `write_dicom_gsps()` and `read_dicom_gsps()` for Softcopy Presentation State (`PR`) annotations.

* **Deep Learning Prep, Burned-In Annotations, QC & Dataset Exporters**:
  - Added `volume_resample()`, `volume_window()`, and `dicom_patient_splits()` for leak-free 3D trilinear/nearest-neighbor resampling, HU/percentile normalization, and patient-level train/val/test splitting.
  - Added `dicom_burn_annotations()` and `burned_annot()` for rendering segmentations and text overlays onto 2D PNG/DICOM Secondary Capture images.
  - Added `dicom_image_qc()` for automated SNR, CNR, FOV border truncation, spacing/tilt anomaly, and high-frequency ringing artifact detection.
  - Added `export_nnunet()`, `export_monai()`, `export_rocrate()`, and `export_croissant()` for ML-ready dataset and JSON-LD metadata export.

---

# dicomtk 0.3.0

### Research-Grade De-Identification & Privacy Engine (Phase 1)

* **Pure C++17 RFC Cryptography & Pluggable Key Provider**:
  - Implemented standalone C++17 implementations of RFC 6234 SHA-256, RFC 4231 HMAC-SHA256, RFC 2898 PBKDF2-HMAC-SHA256, RFC 5869 HKDF-SHA256, and RFC 8439 ChaCha20-Poly1305 AEAD (`src/rcpp_crypto.h`, `src/rcpp_crypto.cpp`).
  - Added `dicom_key_provider()` S3 class supporting `local`, `broker`, and `ttp` modes with cryptographic subkey derivation, strict credential redaction (`format()`, `print()`, `str()`), deterministic `2.25.<128-bit>` UID pseudonymization (`deid_map_uid()`), and per-patient pseudo-random date shifting (`derive_patient_shift_days()`, `deid_patient_shift()`). Zero external C/Python crypto runtime dependencies.

* **DICOM PS3.15 Profile Compiler & Composable Jurisdictions**:
  - Added `dicom_deid_profile()` and `dicom_list_jurisdictions()` compiling declarative YAML profiles (`ps3.15-basic.yml` + 10 PS3.15 options).
  - Added 8 composable statutory jurisdiction overlays (`hipaa_safe_harbor`, `hipaa_limited_dataset`, `gdpr_eu`, `sg_pdpa_hib`, `my_pdpa_2024`, `au_privacy_act`, `uk_gdpr`, `ca_pipeda`) with strictest-wins monotonic action lattice resolution (`D > Z > X > K`) and safe-private creator allowlisting.

* **Single-Pass Recursive C++17 Dataset & Sequence Mutator**:
  - Implemented `cpp_deid_file()` executing in-memory DICOM de-identification in a single recursive traversal across all dataset tags and arbitrary-depth Sequence of Items (`VR=SQ`).
  - Features Howard Hinnant C++ date shifting (`DA`, `DT`), safe-private block retention with orphan private creator pruning, wildcard tag matching (`(50xx,eeee)`, `(60xx,eeee)`), dummy string/integer substitution, and W3C PROV-compliant De-identification Method sequence logging `(0012,0062)` and `(0012,0063)`.

* **Cohort `dicom_deid()` & Encrypted Crosswalk**:
  - Added `dicom_deid()` supporting file, directory, and vector inputs with progress reporting (`cli`) and optional asynchronous multi-process parallelism via `mirai`.
  - Generates ChaCha20-Poly1305 AEAD-encrypted crosswalk files (`dicomtk_crosswalk.enc`) decryptable via `dicom_crosswalk_read()` using the original key provider.
  - Automatically records input/output checksums, timestamps, applied profiles, and patient mapping tables with full W3C PROV audit metadata.

* **Burned-In Pixel PHI Detection & C++17 Fast Telea Inpainting**:
  - Added `dicom_detect_burned_phi()` and `dicom_clean_pixels()` for identifying and blacking out burned-in text in secondary captures, ultrasound overlays, and scanned radiographs.
  - Implemented C++17 Fast Marching Method (FMM) Telea inpainting (`cpp_telea_inpaint()`) for smooth edge preservation with aspect-ratio bounding-box guardrails and optional OCR verification (`tesseract`).

* **3D Head CT/MR Defacing & WSI Whole Slide Safeguards**:
  - Added `dicom_deface()` performing analytical cutting-plane facial stripping on 3D volumetric CT and MR series in LPS/RAS coordinate space.
  - Added Whole Slide Imaging (WSI) label/macro frame stripping to prevent specimen identifier leakage.

* **Residual-PHI Verifier, Attestations & Re-identification Risk Scorer**:
  - Added `dicom_deid_verify()` scanning processed DICOM datasets for 18 statutory PHI canaries (MRNs, names, free-text patterns, unshifted dates, age cap violations >89y, unsafe private tags, and orphan creators).
  - Added HMAC-SHA256 signed tamper-evident compliance certificates (`dicom_verify_attestation()`).
  - Added `dicom_deid_risk()` computing cohort re-identification risk metrics including equivalence class distribution, $k$-anonymity, $l$-diversity, and prosecutor/markov re-identification probabilities.

* **Synthetic MIDI-B Ground Truth Benchmark Suite**:
  - Extended `dicom_synthesize()` with `phi_profile = c("basic", "midi_b")` planting 18 HIPAA, PS3.15, and international PHI canary categories across structured tags, nested sequences, and free text.
  - Added `tools/run_midib_benchmark.R` producing validated audit scorecards (`inst/extdata/midib_scorecard.json`) demonstrating 100.0% sensitivity, 100.0% specificity, zero residual PHI leaks, and exact longitudinal UID isomorphism.

---

# dicomtk 0.2.0

### 3D/4D Volume Geometry & Foundations (Phase 0)

* **`dicom_volume` S3 Class & Spatial Transforms**:
  - Introduced the `dicom_volume` S3 class encapsulating 3D/4D voxel data arrays, analytical 4x4 coordinate affine matrices, and slice-level metadata.
  - Implemented S3 methods: `print()`, `dim()`, `[` (with affine translation/rescaling update and `drop = FALSE` default), and `as.array()`.
  - Added coordinate orientation helpers `dicom_orientation()`, `dicom_to_lps()`, and `dicom_to_ras()` supporting standard neurological (RAS) and radiological (LPS) conventions.

* **Geometry-Aware `read_dicom_volume()`**:
  - Added `read_dicom_volume()` supporting multi-slice series, enhanced multi-frame DICOM IODs (`SharedFunctionalGroupsSequence` and `PerFrameFunctionalGroupsSequence`), and automatic series splitting on `SeriesInstanceUID`, `FrameOfReferenceUID`, or spatial discontinuities.
  - Retained `read_dicom_series()` as a backward-compatible wrapper returning `dicom_series` / `dicom_volume`.

* **C++ Hierarchical Sequences & SQ Writer**:
  - Extended native C++17 bindings (`cpp_write_dicom_multiframe()`, `cpp_modify_dicom()`, and `cpp_dcm_transcode_rle()`) to read, prune, and write arbitrary nested Sequence of Items (`VR=SQ`) trees from R lists.
  - Added full support for multi-level nested clinical sequences (e.g. `SharedFunctionalGroupsSequence`, `PerFrameFunctionalGroupsSequence`, `RadiopharmaceuticalInformationSequence`).

* **Synthetic Modality Phantom Generator (`dicom_synthesize()`)**:
  - Implemented `dicom_synthesize()` generating standard-compliant synthetic DICOM series across CT, MR, and PET modalities.
  - Full parametric control over geometric orientation (`axial`, `coronal`, `sagittal`, `oblique`), non-orthogonal gantry tilt, slice reverse order, and PHI injection/scrubbing for offline CI testing.

* **Modality Quantitative Transforms**:
  - Added PET Standardized Uptake Value conversion (`dicom_pet_suv()`) with Body Weight (`bw`), Lean Body Mass (`lbm`, James/Janmahasatian formulations), and Body Surface Area (`bsa`) corrections with radionuclide half-life decay compensation.
  - Added Mammography/Radiography VOI LUT non-linear mapping (`dicom_apply_voi_lut()`) supporting both `LINEAR` and `SIGMOID` transfer functions.
  - Added Philips MR precise rescale slope/intercept (`dicom_mr_rescale()`) using private attributes `(2005,100D)` and `(2005,100E)`.

* **NIfTI-1 Export with `dcm2niix` Parity (`write_nifti()`)**:
  - Added `write_nifti()` producing standard NIfTI-1 files with rigorous `qform` (polar SVD decomposition) and `sform` (exact affine mapping) coordinate spaces matching Chris Rorden's `dcm2niix` specification.
  - Generates companion BIDS JSON sidecars (`SliceThickness`, `SpacingBetweenSlices`, `RepetitionTime`, `EchoTime`).
  - Implemented zero-dependency pure R binary NIfTI writer with automatic fallback to `RNifti` backend when installed.
  - Added non-orthogonal gantry tilt detection and user notification when shear is orthogonalized for quaternion storage.

* **CI Fixtures & Parity Validation**:
  - Added `tools/download_fixtures.R` syncing 11 open-license scanner fixtures from `pydicom`, `dcm_qa_ct`, and `dcm_qa_nih`.
  - Added comprehensive `test-p0-dcm2niix-parity.R` ensuring continuous orientation and voxel parity.

* **`dicomtk-lab` Multi-Container Testbed**:
  - Created standalone repository `dicomtk-lab` containing Docker Compose profiles for `core` (Orthanc PACS + Keycloak IAM), `enterprise` (dcm4chee-arc + PostgreSQL + OpenLDAP), `ehr` (HAPI FHIR R4), `ohdsi` (OMOP CDM v5.4), `ttp` (Honest Broker pseudonymization enclave), and `fl` (Federated Learning Flower/OpenFL aggregator).
  - Integrated `test-p0-lab-core.R` smoke test verifying DIMSE C-ECHO and HTTP REST series round-tripping with exact affine preservation.

---

# dicomtk 0.1.0

* Initial release of `dicomtk`, a full rebuild of the `dcmtk` R wrapper synchronized with **OFFIS DCMTK 3.7.1 (`PS 3.6-2026d`)**.
* Bundled the complete 5,354-tag DCMTK 3.7.1 data dictionary, all 23 module header trees (`inst/include/dcmtk/`), and a self-contained C++17 / `Rcpp` engine requiring no external installation.
* Added tidyverse-compliant DICOM I/O and tag functions (`read_dicom()`, `read_dicom_header()`, `read_dicom_pixels()`, `read_dicom_series()`, `write_dicom()`, `dicom_tags()`, `dicom_tag_value()`, `dicom_modify()`, `dicom_tag_lookup()`).
* Added HIPAA Safe Harbor and DICOM PS3.15 de-identification (`dicom_anonymize()`) with date shifting, private tag removal, and UID regeneration.
* Added `ggplot2` visualization (`plot_dicom()`, `ggdicom()`, `dicom_window()` with clinical CT presets), interactive `Shiny` viewer (`dicom_viewer()`), and 3D volume rendering (`render_volume()` with MPR, MIP, and `rgl`).
* Added PACS networking (`dicom_connect()`, `dicom_echo()`, `dicom_find()`, `dicom_get()`, `dicom_send()`, `dicom_receive()`, `dicom_qrdb_index()`, `dicom_worklist()`, `dicom_tls_config()`).
* Added Structured Reporting and specialized IOD interfaces (`read_dicom_sr()`, `create_dicom_sr()`, `read_dicom_rt()`, `read_dicom_seg()`, `read_dicom_pmap()`, `read_dicom_tract()`, `read_dicom_pstate()`, `read_dicom_ect()`, `dicom_verify_signature()`).
* Added unified LLM integration (`dicom_llm()`, `dicom_summarize()`, `dicom_describe_image()`, `dicom_report()`, `dicom_ask()`) supporting local **Ollama** and **OpenAI-compatible** APIs (OpenAI, Anthropic Claude, Azure, vLLM, LM Studio).
* Maintained full backward compatibility with legacy `dcmtk` functions (`dcmdump()`, `dcmhd()`, `wide_hdr()`, `burned_annot()`, `dcmodify()`, `dcm_anon()`, `dcm_subtract_date()`, `dcmj2pnm()`, `dcmdjpeg()`, `dcmdrle()`, `dcmcrle()`).
