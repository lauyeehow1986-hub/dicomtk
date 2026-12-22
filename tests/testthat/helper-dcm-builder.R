# Minimal DICOM byte builder (base R), so tests can use files that dicomtk
# itself did not write.

dcm_le16 <- function(x) writeBin(as.integer(x), raw(), size = 2L, endian = "little")
dcm_le32 <- function(x) writeBin(as.integer(x), raw(), size = 4L, endian = "little")

dcm_value_bytes <- function(el) {
  v <- el$value
  if (is.character(v)) {
    v <- charToRaw(paste(v, collapse = "\\"))
    if (length(v) %% 2L) v <- c(v, if (el$vr == "UI") as.raw(0L) else charToRaw(" "))
  }
  v
}

# els: list of list(g, e, vr, value); `value` is character or raw.
make_dcm <- function(path, els, ts = "1.2.840.10008.1.2.1") {
  long_vr <- c("OB", "OW", "OF", "OD", "OL", "SQ", "UT", "UN", "UC", "UR")
  enc <- function(el, implicit = FALSE, big = FALSE) {
    end <- if (big) "big" else "little"
    u16 <- function(x) writeBin(as.integer(x), raw(), size = 2L, endian = end)
    u32 <- function(x) writeBin(as.integer(x), raw(), size = 4L, endian = end)
    v <- dcm_value_bytes(el)
    tag <- c(u16(el$g), u16(el$e))
    if (implicit) return(c(tag, u32(length(v)), v))
    if (el$vr %in% long_vr) return(c(tag, charToRaw(el$vr), raw(2L), u32(length(v)), v))
    c(tag, charToRaw(el$vr), u16(length(v)), v)
  }
  meta <- do.call(c, lapply(list(
    list(g = 2, e = 1, vr = "OB", value = as.raw(c(0, 1))),
    list(g = 2, e = 2, vr = "UI", value = "1.2.840.10008.5.1.4.1.1.7"),
    list(g = 2, e = 3, vr = "UI", value = "1.2.3.4.5.6.7"),
    list(g = 2, e = 0x10, vr = "UI", value = ts)
  ), enc))
  group_len <- enc(list(g = 2, e = 0, vr = "UL", value = dcm_le32(length(meta))))
  ds <- do.call(c, lapply(els, enc,
    implicit = ts == "1.2.840.10008.1.2", big = ts == "1.2.840.10008.1.2.2"))
  writeBin(c(raw(128L), charToRaw("DICM"), group_len, meta, ds), path)
  invisible(path)
}

# One explicit-length, explicit VR little endian sequence item
dcm_item <- function(els) {
  body <- do.call(c, lapply(els, function(el) {
    v <- dcm_value_bytes(el)
    hdr <- c(dcm_le16(el$g), dcm_le16(el$e), charToRaw(el$vr))
    if (el$vr %in% c("SQ", "UT", "OB", "OW", "UN")) {
      c(hdr, raw(2L), dcm_le32(length(v)), v)
    } else {
      c(hdr, dcm_le16(length(v)), v)
    }
  }))
  c(dcm_le16(0xFFFE), dcm_le16(0xE000), dcm_le32(length(body)), body)
}

# Synthetic reference volume on a clean temporary directory
ref_volume <- function(dims, ..., modality = "CT") {
  synth <- dicom_synthesize(out_dir = tempfile("ref_"), modality = modality, dims = dims, ...)
  read_dicom_volume(synth$out_dir, warn = FALSE)
}
