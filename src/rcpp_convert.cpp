#include "rcpp_dcmtk.h"

namespace dicomtk {

static std::string xml_escape(const std::string& s) {
  std::string out;
  out.reserve(s.size());
  for (char c : s) {
    switch (c) {
      case '&': out += "&amp;"; break;
      case '<': out += "&lt;"; break;
      case '>': out += "&gt;"; break;
      case '"': out += "&quot;"; break;
      case '\'': out += "&apos;"; break;
      default:
        if (static_cast<unsigned char>(c) >= 32 || c == '\t' || c == '\n') {
          out.push_back(c);
        }
        break;
    }
  }
  return out;
}

static std::string json_escape(const std::string& s) {
  std::string out;
  out.reserve(s.size());
  for (char c : s) {
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (static_cast<unsigned char>(c) >= 32) {
          out.push_back(c);
        }
        break;
    }
  }
  return out;
}

} // namespace dicomtk

// [[Rcpp::export]]
std::string cpp_dcm_to_xml(const std::string& path) {
  dicomtk::DcmParsedFile dcm = dicomtk::parse_dicom_file(path, true, 4);
  std::ostringstream oss;
  oss << "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n";
  oss << "<NativeDicomModel xml:space=\"preserve\">\n";

  for (const auto& el : dcm.elements) {
    if (el.depth > 0) continue;
    if (el.group == 0x7FE0 && el.element == 0x0010) continue;
    char tag_hex[12];
    std::snprintf(tag_hex, sizeof(tag_hex), "%04X%04X", el.group, el.element);
    oss << "  <DicomAttribute tag=\"" << tag_hex
        << "\" vr=\"" << dicomtk::xml_escape(el.vr)
        << "\" keyword=\"" << dicomtk::xml_escape(el.keyword) << "\">\n";
    if (!el.value_str.empty() && el.vr != "SQ") {
      std::stringstream ss(el.value_str);
      std::string item;
      int idx = 1;
      while (std::getline(ss, item, '\\')) {
        oss << "    <Value number=\"" << idx++ << "\">"
            << dicomtk::xml_escape(item) << "</Value>\n";
      }
    }
    oss << "  </DicomAttribute>\n";
  }

  oss << "</NativeDicomModel>\n";
  return oss.str();
}

// [[Rcpp::export]]
std::string cpp_dcm_to_json(const std::string& path) {
  dicomtk::DcmParsedFile dcm = dicomtk::parse_dicom_file(path, true, 4);
  std::ostringstream oss;
  oss << "{\n";
  bool first = true;

  for (const auto& el : dcm.elements) {
    if (el.depth > 0) continue;
    if (el.group == 0x7FE0 && el.element == 0x0010) continue;
    if (el.element == 0x0000) continue;

    if (!first) oss << ",\n";
    first = false;

    char tag_hex[12];
    std::snprintf(tag_hex, sizeof(tag_hex), "%04X%04X", el.group, el.element);
    oss << "  \"" << tag_hex << "\": {\n";
    oss << "    \"vr\": \"" << dicomtk::json_escape(el.vr) << "\"";

    if (!el.value_str.empty() && el.vr != "SQ") {
      oss << ",\n    \"Value\": [";
      std::stringstream ss(el.value_str);
      std::string item;
      bool first_val = true;
      bool is_num = (el.vr == "US" || el.vr == "SS" || el.vr == "UL" ||
                     el.vr == "SL" || el.vr == "FL" || el.vr == "FD");
      while (std::getline(ss, item, '\\')) {
        if (!first_val) oss << ", ";
        first_val = false;
        if (is_num) {
          try {
            double d = std::stod(item);
            oss << d;
          } catch (...) {
            oss << "\"" << dicomtk::json_escape(item) << "\"";
          }
        } else {
          oss << "\"" << dicomtk::json_escape(item) << "\"";
        }
      }
      oss << "]\n";
    } else {
      oss << "\n";
    }
    oss << "  }";
  }
  oss << "\n}\n";
  return oss.str();
}

// [[Rcpp::export]]
bool cpp_dcm_extract_pdf(const std::string& path, const std::string& out_path) {
  dicomtk::DcmParsedFile dcm = dicomtk::parse_dicom_file(path, true, 1);
  for (const auto& el : dcm.elements) {
    if (el.group == 0x0042 && el.element == 0x0011 && !el.raw_bytes.empty()) {
      std::size_t len = el.raw_bytes.size();
      while (len > 0 && el.raw_bytes[len - 1] == 0) {
        --len;
      }
      std::ofstream ofs(out_path, std::ios::binary | std::ios::trunc);
      if (!ofs.good()) {
        Rcpp::stop("Cannot open output PDF file for writing: " + out_path);
      }
      ofs.write(reinterpret_cast<const char*>(el.raw_bytes.data()), static_cast<std::streamsize>(len));
      return ofs.good();
    }
  }
  Rcpp::stop("No Encapsulated Document (0042,0011) found in DICOM file: " + path);
  return false;
}

// [[Rcpp::export]]
bool cpp_dcm_transcode_rle(const std::string& in_path,
                           const std::string& out_path,
                           bool compress = true) {
  dicomtk::DcmParsedFile dcm = dicomtk::parse_dicom_file(in_path, false, 64);

  auto safe_stoi = [](const std::string& s, int fallback) -> int {
    try {
      return std::stoi(s);
    } catch (...) {
      return fallback;
    }
  };

  int rows = 0, cols = 0, nframes = 1, samples = 1, bits_alloc = 16, planar = 0;
  int pixel_rep = 0;
  std::string photometric;
  for (const auto& el : dcm.elements) {
    if (el.depth > 0) continue;
    if (el.group == 0x0028 && el.element == 0x0010) rows = safe_stoi(el.value_str, 0);
    if (el.group == 0x0028 && el.element == 0x0011) cols = safe_stoi(el.value_str, 0);
    if (el.group == 0x0028 && el.element == 0x0008) nframes = std::max(1, safe_stoi(el.value_str, 1));
    if (el.group == 0x0028 && el.element == 0x0002) samples = std::max(1, safe_stoi(el.value_str, 1));
    if (el.group == 0x0028 && el.element == 0x0006) planar = safe_stoi(el.value_str, 0);
    if (el.group == 0x0028 && el.element == 0x0100) bits_alloc = safe_stoi(el.value_str, 16);
    if (el.group == 0x0028 && el.element == 0x0103) pixel_rep = safe_stoi(el.value_str, 0);
    if (el.group == 0x0028 && el.element == 0x0004) photometric = el.value_str;
  }
  int bytes_per_sample = std::max(1, (bits_alloc + 7) / 8);
  std::size_t pixels_per_frame = static_cast<std::size_t>(rows) * static_cast<std::size_t>(cols);
  std::size_t frame_bytes = pixels_per_frame * samples * bytes_per_sample;

  if (compress) {
    if (dcm.encapsulated_pixels && dcm.transfer_syntax == "1.2.840.10008.1.2.5") {
      // Already RLE compressed
      return dicomtk::write_dicom_file(dcm, out_path);
    }
    if (dcm.pixel_data.empty() || rows <= 0 || cols <= 0) {
      Rcpp::stop("Cannot RLE-compress DICOM without uncompressed pixel data: " + in_path);
    }
    if (bits_alloc == 1) {
      Rcpp::stop("RLE cannot carry 1-bit packed pixel data; its smallest "
                 "sample size is 8 bits.");
    }
    if (dcm.pixel_data.size() < frame_bytes * static_cast<std::size_t>(nframes)) {
      Rcpp::stop(
          "Cannot RLE-compress: pixel data holds " +
          std::to_string(dcm.pixel_data.size()) + " bytes but " +
          std::to_string(nframes) + " frame(s) need " +
          std::to_string(frame_bytes * static_cast<std::size_t>(nframes)) +
          " (truncated or chroma-subsampled image).");
    }
    dcm.pixel_fragments.clear();
    for (int f = 0; f < nframes; ++f) {
      std::size_t offset = static_cast<std::size_t>(f) * frame_bytes;
      dcm.pixel_fragments.push_back(
          dicomtk::encode_rle_frame(&dcm.pixel_data[offset], pixels_per_frame, bytes_per_sample, samples,
                                    planar));
    }
    dcm.pixel_data.clear();
    dcm.encapsulated_pixels = true;
    dcm.transfer_syntax = "1.2.840.10008.1.2.5";
    dcm.explicit_vr = true;
    dcm.big_endian = false;
    return dicomtk::write_dicom_file(dcm, out_path);
  } else {
    // Decompress to Explicit VR Little Endian
    if (dcm.encapsulated_pixels) {
      if (dcm.transfer_syntax == "1.2.840.10008.1.2.5") {
        dcm.pixel_data.clear();
        dcm.pixel_data.reserve(frame_bytes * dcm.pixel_fragments.size());
        for (const auto& frag : dcm.pixel_fragments) {
          std::vector<uint8_t> dec = dicomtk::decode_rle_frame(
              frag, pixels_per_frame, bytes_per_sample, samples, planar);
          dcm.pixel_data.insert(dcm.pixel_data.end(), dec.begin(), dec.end());
        }
        dcm.pixel_fragments.clear();
        dcm.encapsulated_pixels = false;
      } else if (dicomtk::is_j2k_transfer_syntax(dcm.transfer_syntax)) {
        if (!dicomtk::openjpeg_available()) {
          Rcpp::stop(
              "dicomtk was built without OpenJPEG, so transfer syntax " +
              dcm.transfer_syntax +
              " cannot be decoded natively. Install OpenJPEG (>= 2.5 for "
              "HTJ2K) and reinstall dicomtk, or use "
              "dicom_decompress(backend = \"cli\").");
        }
        if (dicomtk::is_htj2k_transfer_syntax(dcm.transfer_syntax) &&
            !dicomtk::openjpeg_has_htj2k()) {
          Rcpp::stop(
              "The OpenJPEG that dicomtk was built against is older than "
              "2.5.0 and cannot decode HTJ2K (" + dcm.transfer_syntax + ").");
        }
        if (dcm.pixel_fragments.empty()) {
          Rcpp::stop("No encapsulated pixel data fragments to decode in: " + in_path);
        }
        // One fragment per frame is the usual encoding; a single frame split
        // over several fragments is concatenated back into one codestream.
        std::vector<std::vector<uint8_t>> frames;
        if (nframes == 1 && dcm.pixel_fragments.size() > 1) {
          std::vector<uint8_t> joined;
          for (const auto& frag : dcm.pixel_fragments) {
            joined.insert(joined.end(), frag.begin(), frag.end());
          }
          frames.push_back(std::move(joined));
        } else if (static_cast<int>(dcm.pixel_fragments.size()) == nframes) {
          frames = dcm.pixel_fragments;
        } else {
          Rcpp::stop(
              "Cannot map " + std::to_string(dcm.pixel_fragments.size()) +
              " JPEG 2000 fragments onto " + std::to_string(nframes) +
              " frames; a Basic Offset Table would be needed.");
        }

        std::vector<uint8_t> decoded;
        dicomtk::J2kFrameInfo info;
        for (const auto& frame : frames) {
          info = dicomtk::decode_j2k_frame_bytes(
              frame.data(), frame.size(), bits_alloc, pixel_rep, decoded);
          if (rows > 0 && cols > 0 &&
              (info.height != rows || info.width != cols)) {
            Rcpp::stop(
                "JPEG 2000 frame is " + std::to_string(info.width) + "x" +
                std::to_string(info.height) + " but the header declares " +
                std::to_string(cols) + "x" + std::to_string(rows) + ".");
          }
          if (info.components != samples) {
            Rcpp::stop(
                "JPEG 2000 frame has " + std::to_string(info.components) +
                " component(s) but SamplesPerPixel is " +
                std::to_string(samples) + ".");
          }
          Rcpp::checkUserInterrupt();
        }

        dcm.pixel_data = std::move(decoded);
        if (dcm.pixel_data.size() % 2 != 0) dcm.pixel_data.push_back(0);
        dcm.pixel_fragments.clear();
        dcm.encapsulated_pixels = false;

        // PS3.5 A.4.4: the multi-component transform is undone during
        // decoding, so YBR_ICT/YBR_RCT data is RGB once decompressed. Samples
        // are written pixel-interleaved regardless of the source layout.
        if (photometric == "YBR_ICT" || photometric == "YBR_RCT") {
          dicomtk::upsert_tag(dcm, 0x0028, 0x0004, "RGB");
        }
        if (samples > 1) {
          dicomtk::upsert_tag(dcm, 0x0028, 0x0006, "0");
        }
      } else {
        Rcpp::stop("Unsupported compressed transfer syntax for native decompression: " + dcm.transfer_syntax);
      }
    }
    dcm.transfer_syntax = "1.2.840.10008.1.2.1";
    dcm.explicit_vr = true;
    dcm.big_endian = false;
    return dicomtk::write_dicom_file(dcm, out_path);
  }
}

// Formats a ratio for the DS (Decimal String) VR: at most 16 characters, no
// trailing zeros, which keeps LossyImageCompressionRatio (0028,2112) valid.
static std::string j2k_decimal_string(double v) {
  char buf[32];
  std::snprintf(buf, sizeof(buf), "%.4f", v);
  std::string s(buf);
  if (s.find('.') != std::string::npos) {
    while (!s.empty() && s.back() == '0') s.pop_back();
    if (!s.empty() && s.back() == '.') s.pop_back();
  }
  if (s.empty()) s = "0";
  if (s.size() > 16) s.resize(16);
  return s;
}

// Compress native pixel data into JPEG 2000, either Lossless Only
// (1.2.840.10008.1.2.4.90) or lossy (1.2.840.10008.1.2.4.91), one codestream
// per frame. Needs OpenJPEG; HTJ2K encoding is not available from OpenJPEG.
// [[Rcpp::export]]
bool cpp_dcm_transcode_j2k(const std::string& in_path,
                           const std::string& out_path,
                           bool lossless = true,
                           double rate = 10.0) {
  if (!dicomtk::openjpeg_available()) {
    Rcpp::stop(
        "dicomtk was built without OpenJPEG, so JPEG 2000 compression is not "
        "available. Install OpenJPEG (brew install openjpeg, apt install "
        "libopenjp2-7-dev, dnf install openjpeg2-devel) and reinstall dicomtk "
        "from source.");
  }

  dicomtk::DcmParsedFile dcm = dicomtk::parse_dicom_file(in_path, false, 64);

  auto safe_stoi = [](const std::string& s, int fallback) -> int {
    try {
      return std::stoi(s);
    } catch (...) {
      return fallback;
    }
  };

  int rows = 0, cols = 0, nframes = 1, samples = 1;
  int bits_alloc = 16, bits_stored = 0, high_bit = -1, pixel_rep = 0, planar = 0;
  std::string photometric, image_type;
  for (const auto& el : dcm.elements) {
    if (el.depth > 0) continue;
    if (el.group == 0x0008 && el.element == 0x0008) image_type = el.value_str;
    if (el.group != 0x0028) continue;
    switch (el.element) {
      case 0x0010: rows = safe_stoi(el.value_str, 0); break;
      case 0x0011: cols = safe_stoi(el.value_str, 0); break;
      case 0x0008: nframes = std::max(1, safe_stoi(el.value_str, 1)); break;
      case 0x0002: samples = std::max(1, safe_stoi(el.value_str, 1)); break;
      case 0x0100: bits_alloc = safe_stoi(el.value_str, 16); break;
      case 0x0101: bits_stored = safe_stoi(el.value_str, 0); break;
      case 0x0102: high_bit = safe_stoi(el.value_str, -1); break;
      case 0x0103: pixel_rep = safe_stoi(el.value_str, 0); break;
      case 0x0006: planar = safe_stoi(el.value_str, 0); break;
      case 0x0004: photometric = el.value_str; break;
      default: break;
    }
  }

  if (dcm.encapsulated_pixels) {
    if (dicomtk::is_j2k_transfer_syntax(dcm.transfer_syntax)) {
      Rcpp::stop("'" + in_path + "' is already JPEG 2000 compressed (" +
                 dcm.transfer_syntax + ").");
    }
    Rcpp::stop(
        "'" + in_path + "' is compressed (" + dcm.transfer_syntax +
        "); decompress it with dicom_decompress() before JPEG 2000 "
        "compression.");
  }
  if (dcm.pixel_data.empty() || rows <= 0 || cols <= 0) {
    Rcpp::stop("Cannot JPEG 2000 compress a DICOM file without uncompressed "
               "pixel data: " + in_path);
  }
  if (bits_alloc == 1) {
    Rcpp::stop("JPEG 2000 cannot carry 1-bit packed pixel data; its smallest "
               "sample size is 8 bits.");
  }

  // Only the trailing bits actually matter; BitsStored drives the codestream
  // precision, so a missing or nonsensical value falls back to BitsAllocated.
  if (bits_stored <= 0 || bits_stored > bits_alloc) bits_stored = bits_alloc;

  const int bytes_per_sample = (bits_alloc + 7) / 8;
  const std::size_t pixels_per_frame =
      static_cast<std::size_t>(rows) * static_cast<std::size_t>(cols);
  const std::size_t frame_bytes = pixels_per_frame *
                                  static_cast<std::size_t>(samples) *
                                  static_cast<std::size_t>(bytes_per_sample);
  if (frame_bytes == 0) {
    Rcpp::stop("Computed a zero-byte frame; check Rows, Columns and "
               "BitsAllocated.");
  }
  if (dcm.pixel_data.size() < frame_bytes * static_cast<std::size_t>(nframes)) {
    Rcpp::stop(
        "Pixel data holds " + std::to_string(dcm.pixel_data.size()) +
        " bytes but " + std::to_string(nframes) + " frame(s) need " +
        std::to_string(frame_bytes * static_cast<std::size_t>(nframes)) + ".");
  }

  dicomtk::J2kEncodeSpec spec;
  spec.width = cols;
  spec.height = rows;
  spec.samples = samples;
  spec.bits_allocated = bits_alloc;
  spec.bits_stored = bits_stored;
  spec.high_bit = high_bit >= 0 ? high_bit : bits_stored - 1;
  spec.pixel_representation = pixel_rep;
  spec.planar = (planar == 1);
  spec.lossless = lossless;
  spec.rate = rate;
  // PS3.5 A.4.4: with the MCT applied, RGB is carried as YBR_RCT (reversible)
  // or YBR_ICT (irreversible). Only convert data that really is RGB.
  spec.use_mct = (samples == 3 && photometric == "RGB");

  std::vector<std::vector<uint8_t>> frags;
  frags.reserve(static_cast<std::size_t>(nframes));
  for (int f = 0; f < nframes; ++f) {
    const std::size_t offset = static_cast<std::size_t>(f) * frame_bytes;
    frags.push_back(dicomtk::encode_j2k_frame(
        dcm.pixel_data.data() + offset, frame_bytes, spec));
    Rcpp::checkUserInterrupt();
  }

  dcm.pixel_data.clear();
  dcm.pixel_fragments = std::move(frags);
  dcm.encapsulated_pixels = true;
  dcm.transfer_syntax = lossless ? "1.2.840.10008.1.2.4.90"
                                 : "1.2.840.10008.1.2.4.91";
  dcm.explicit_vr = true;
  dcm.big_endian = false;

  if (spec.use_mct) {
    dicomtk::upsert_tag(dcm, 0x0028, 0x0004,
                        lossless ? "YBR_RCT" : "YBR_ICT");
  }
  if (samples > 1) {
    // Encapsulated pixel data is always sample-interleaved per PS3.5 A.4.
    dicomtk::upsert_tag(dcm, 0x0028, 0x0006, "0");
  }
  dicomtk::upsert_tag(dcm, 0x0028, 0x0101, std::to_string(bits_stored));
  dicomtk::upsert_tag(dcm, 0x0028, 0x0102, std::to_string(bits_stored - 1));
  if (!lossless) {
    // Lossy compression must be declared, with the ratio actually requested.
    dicomtk::upsert_tag(dcm, 0x0028, 0x2110, "01");
    dicomtk::upsert_tag(dcm, 0x0028, 0x2112, j2k_decimal_string(rate));
    dicomtk::upsert_tag(dcm, 0x0028, 0x2114, "ISO_15444_1");
    // The pixels differ from the source, so this is a new, derived instance.
    const std::string sop_uid = dicomtk::generate_dicom_uid();
    dicomtk::upsert_tag(dcm, 0x0008, 0x0018, sop_uid);
    dicomtk::upsert_tag(dcm, 0x0002, 0x0003, sop_uid);
    const std::size_t sep = image_type.find('\\');
    dicomtk::upsert_tag(dcm, 0x0008, 0x0008,
                        sep == std::string::npos
                            ? std::string("DERIVED\\PRIMARY")
                            : "DERIVED" + image_type.substr(sep));
  }

  return dicomtk::write_dicom_file(dcm, out_path);
}

// Decompress any transfer syntax whose decoder is registered with the linked
// DCMTK library (JPEG baseline/extended/lossless, JPEG-LS, RLE, ...) into
// Explicit VR Little Endian. Only available when compiled against DCMTK.
// [[Rcpp::export]]
bool cpp_dcmtk_lib_decompress(const std::string& in_path,
                              const std::string& out_path) {
#ifdef DICOMTK_HAVE_DCMTK
  std::unique_ptr<DcmFileFormat> ff(new DcmFileFormat());
  OFCondition cond = ff->loadFile(in_path.c_str());
  if (cond.bad()) {
    Rcpp::stop("DCMTK could not read '" + in_path + "': " + cond.text());
  }
  DcmDataset* ds = ff->getDataset();
  cond = ds->chooseRepresentation(EXS_LittleEndianExplicit, NULL);
  if (cond.bad()) {
    Rcpp::stop("DCMTK could not decompress '" + in_path + "': " + cond.text());
  }
  if (!ds->canWriteXfer(EXS_LittleEndianExplicit)) {
    Rcpp::stop("No registered DCMTK decoder for the transfer syntax of '" + in_path + "'.");
  }
  // Drop any stale encapsulated-pixel bookkeeping before saving.
  ds->removeAllButCurrentRepresentations();
  cond = ff->saveFile(out_path.c_str(), EXS_LittleEndianExplicit);
  if (cond.bad()) {
    Rcpp::stop("DCMTK could not write '" + out_path + "': " + cond.text());
  }
  return true;
#else
  Rcpp::stop("dicomtk was not compiled against the DCMTK library.");
  return false;
#endif
}
