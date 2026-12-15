#include "rcpp_dcmtk.h"
#include <cctype>
#include <zlib.h>

namespace dicomtk {

static inline uint16_t read_u16(const uint8_t* p, bool big_endian) {
  if (big_endian) {
    return (static_cast<uint16_t>(p[0]) << 8) | static_cast<uint16_t>(p[1]);
  }
  return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

static inline int16_t read_s16(const uint8_t* p, bool big_endian) {
  return static_cast<int16_t>(read_u16(p, big_endian));
}

static inline uint32_t read_u32(const uint8_t* p, bool big_endian) {
  if (big_endian) {
    return (static_cast<uint32_t>(p[0]) << 24) |
           (static_cast<uint32_t>(p[1]) << 16) |
           (static_cast<uint32_t>(p[2]) << 8) |
           static_cast<uint32_t>(p[3]);
  }
  return static_cast<uint32_t>(p[0]) |
         (static_cast<uint32_t>(p[1]) << 8) |
         (static_cast<uint32_t>(p[2]) << 16) |
         (static_cast<uint32_t>(p[3]) << 24);
}

static inline int32_t read_s32(const uint8_t* p, bool big_endian) {
  return static_cast<int32_t>(read_u32(p, big_endian));
}

static inline float read_f32(const uint8_t* p, bool big_endian) {
  uint32_t u = read_u32(p, big_endian);
  float f = 0.0f;
  std::memcpy(&f, &u, sizeof(float));
  return f;
}

static inline double read_f64(const uint8_t* p, bool big_endian) {
  uint64_t u = 0;
  if (big_endian) {
    for (int i = 0; i < 8; ++i) u = (u << 8) | p[i];
  } else {
    for (int i = 7; i >= 0; --i) u = (u << 8) | p[i];
  }
  double d = 0.0;
  std::memcpy(&d, &u, sizeof(double));
  return d;
}

static bool is_valid_vr_code(const char* vr) {
  static const char* const kValidVRs[] = {
    "AE", "AS", "AT", "CS", "DA", "DS", "DT", "FL", "FD", "IS",
    "LO", "LT", "OB", "OD", "OF", "OL", "OV", "OW", "PN", "SH",
    "SL", "SQ", "SS", "ST", "SV", "TM", "UC", "UI", "UL", "UN",
    "UR", "US", "UT", "UV", "ox", "xs"
  };
  for (const char* v : kValidVRs) {
    if (vr[0] == v[0] && vr[1] == v[1]) return true;
  }
  return false;
}

static bool is_long_length_vr(const std::string& vr) {
  return (vr == "OB" || vr == "OD" || vr == "OF" || vr == "OL" ||
          vr == "OV" || vr == "OW" || vr == "SQ" || vr == "SV" ||
          vr == "UC" || vr == "UN" || vr == "UR" || vr == "UT" ||
          vr == "UV");
}

static bool is_string_vr(const std::string& vr) {
  return (vr == "AE" || vr == "AS" || vr == "CS" || vr == "DA" ||
          vr == "DS" || vr == "DT" || vr == "IS" || vr == "LO" ||
          vr == "LT" || vr == "PN" || vr == "SH" || vr == "ST" ||
          vr == "TM" || vr == "UC" || vr == "UI" || vr == "UR" ||
          vr == "UT");
}

static std::string decode_element_value(const std::string& vr,
                                        const uint8_t* data,
                                        uint32_t len,
                                        bool big_endian) {
  if (len == 0 || data == nullptr) return "";

  if (is_string_vr(vr)) {
    std::string s(reinterpret_cast<const char*>(data), len);
    while (!s.empty() && (s.back() == '\0' || s.back() == ' ' || s.back() == '\r' || s.back() == '\n')) {
      s.pop_back();
    }
    while (!s.empty() && s.front() == ' ' && vr != "LT" && vr != "UT" && vr != "ST") {
      s.erase(s.begin());
    }
    // Replace internal NULs if any
    for (char& c : s) {
      if (c == '\0') c = ' ';
    }
    return s;
  }

  std::ostringstream oss;
  if (vr == "US") {
    uint32_t n = len / 2;
    for (uint32_t i = 0; i < n && i < 64; ++i) {
      if (i > 0) oss << "\\";
      oss << read_u16(data + i * 2, big_endian);
    }
    return oss.str();
  }
  if (vr == "SS") {
    uint32_t n = len / 2;
    for (uint32_t i = 0; i < n && i < 64; ++i) {
      if (i > 0) oss << "\\";
      oss << read_s16(data + i * 2, big_endian);
    }
    return oss.str();
  }
  if (vr == "UL") {
    uint32_t n = len / 4;
    for (uint32_t i = 0; i < n && i < 64; ++i) {
      if (i > 0) oss << "\\";
      oss << read_u32(data + i * 4, big_endian);
    }
    return oss.str();
  }
  if (vr == "SL") {
    uint32_t n = len / 4;
    for (uint32_t i = 0; i < n && i < 64; ++i) {
      if (i > 0) oss << "\\";
      oss << read_s32(data + i * 4, big_endian);
    }
    return oss.str();
  }
  if (vr == "FL" || vr == "OF") {
    uint32_t n = len / 4;
    for (uint32_t i = 0; i < n && i < 32; ++i) {
      if (i > 0) oss << "\\";
      oss << read_f32(data + i * 4, big_endian);
    }
    return oss.str();
  }
  if (vr == "FD" || vr == "OD") {
    uint32_t n = len / 8;
    for (uint32_t i = 0; i < n && i < 32; ++i) {
      if (i > 0) oss << "\\";
      oss << read_f64(data + i * 8, big_endian);
    }
    return oss.str();
  }
  if (vr == "AT") {
    uint32_t n = len / 4;
    for (uint32_t i = 0; i < n && i < 32; ++i) {
      if (i > 0) oss << "\\";
      uint16_t g = read_u16(data + i * 4, big_endian);
      uint16_t e = read_u16(data + i * 4 + 2, big_endian);
      oss << format_tag(g, e);
    }
    return oss.str();
  }

  // For UN/OB/OW: if all bytes are printable ASCII, return string; otherwise hex preview
  bool all_printable = (len <= 128);
  if (all_printable) {
    for (uint32_t i = 0; i < len; ++i) {
      uint8_t b = data[i];
      if (b != 0 && (b < 32 || b > 126)) {
        all_printable = false;
        break;
      }
    }
  }
  if (all_printable && len > 0) {
    std::string s(reinterpret_cast<const char*>(data), len);
    while (!s.empty() && (s.back() == '\0' || s.back() == ' ')) s.pop_back();
    if (!s.empty()) return s;
  }

  uint32_t show = std::min<uint32_t>(len, 16);
  oss << std::hex << std::uppercase << std::setfill('0');
  for (uint32_t i = 0; i < show; ++i) {
    if (i > 0) oss << "\\";
    oss << std::setw(2) << static_cast<int>(data[i]);
  }
  if (len > show) oss << "...";
  return oss.str();
}

// Byte width of the numeric units of a VR (1 = no byte swapping needed).
static int vr_swap_unit(const std::string& vr) {
  if (vr == "US" || vr == "SS" || vr == "OW" || vr == "AT") return 2;
  if (vr == "UL" || vr == "SL" || vr == "FL" || vr == "OF" || vr == "OL") return 4;
  if (vr == "FD" || vr == "OD" || vr == "OV" || vr == "SV" || vr == "UV") return 8;
  return 1;
}

static void swap_units(std::vector<uint8_t>& b, int unit) {
  if (unit <= 1) return;
  const std::size_t u = static_cast<std::size_t>(unit);
  for (std::size_t i = 0; i + u <= b.size(); i += u) {
    std::reverse(b.begin() + static_cast<std::ptrdiff_t>(i),
                 b.begin() + static_cast<std::ptrdiff_t>(i + u));
  }
}

static bool plausible_first_group(uint16_t g) {
  return g == 0x0002 || g == 0x0004 || g == 0x0008 || g == 0x0010 ||
         g == 0x0018 || g == 0x0020 || g == 0x0028;
}

// Detect the encoding of a data set that starts without a preamble (and
// possibly without File Meta Information): Explicit VR Little Endian,
// Implicit VR Little Endian or Explicit VR Big Endian.
static bool detect_raw_stream(const uint8_t* h, std::size_t n,
                              bool& explicit_vr, bool& big_endian) {
  if (n < 8) return false;
  for (int be = 0; be < 2; ++be) {
    uint16_t g = read_u16(h, be == 1);
    if (!plausible_first_group(g)) continue;
    if (std::isupper(h[4]) && std::isupper(h[5])) {
      char vr[3] = {static_cast<char>(h[4]), static_cast<char>(h[5]), '\0'};
      if (is_valid_vr_code(vr)) {
        explicit_vr = true;
        big_endian = (be == 1);
        return true;
      }
    }
    if (be == 1) continue; // Implicit VR Big Endian does not exist
    uint32_t len = read_u32(h + 4, false);
    if (len < 1024U) {
      // The next tag (if within the bytes we have) must not go backwards.
      if (8U + len + 2U <= n) {
        uint16_t g2 = read_u16(h + 8 + len, false);
        if (g2 < g || (g2 % 2U) != 0U) continue;
      }
      explicit_vr = false;
      big_endian = false;
      return true;
    }
  }
  return false;
}

// Walk the (always Explicit VR Little Endian) File Meta group starting at
// `pos`; returns the offset just past it and its Transfer Syntax UID.
static std::size_t scan_file_meta(const std::vector<uint8_t>& buf, std::size_t pos,
                                  std::string& ts) {
  while (pos + 8 <= buf.size()) {
    if (read_u16(&buf[pos], false) != 0x0002) break;
    uint16_t e = read_u16(&buf[pos + 2], false);
    char vr_c[3] = {static_cast<char>(buf[pos + 4]), static_cast<char>(buf[pos + 5]), '\0'};
    std::size_t hdr = 8;
    uint32_t len = 0;
    if (is_valid_vr_code(vr_c)) {
      if (is_long_length_vr(std::string(vr_c))) {
        if (pos + 12 > buf.size()) break;
        len = read_u32(&buf[pos + 8], false);
        hdr = 12;
      } else {
        len = read_u16(&buf[pos + 6], false);
      }
    } else {
      len = read_u32(&buf[pos + 4], false);
    }
    if (len == 0xFFFFFFFFU || pos + hdr + len > buf.size()) break;
    if (e == 0x0010) {
      ts.assign(reinterpret_cast<const char*>(&buf[pos + hdr]), len);
      while (!ts.empty() && (ts.back() == '\0' || ts.back() == ' ')) ts.pop_back();
    }
    pos += hdr + len;
  }
  return pos;
}

// Inflate a raw (RFC 1951) deflate stream; also accepts a zlib header.
static bool inflate_bytes(const uint8_t* data, std::size_t len, std::vector<uint8_t>& out) {
  for (int window_bits : {-MAX_WBITS, MAX_WBITS}) {
    z_stream zs;
    std::memset(&zs, 0, sizeof(zs));
    if (inflateInit2(&zs, window_bits) != Z_OK) return false;
    zs.next_in = const_cast<Bytef*>(reinterpret_cast<const Bytef*>(data));
    zs.avail_in = static_cast<uInt>(len);
    out.clear();
    std::vector<uint8_t> chunk(1 << 16);
    int ret = Z_OK;
    do {
      zs.next_out = chunk.data();
      zs.avail_out = static_cast<uInt>(chunk.size());
      ret = inflate(&zs, Z_NO_FLUSH);
      if (ret != Z_OK && ret != Z_STREAM_END) break;
      out.insert(out.end(), chunk.begin(), chunk.begin() + (chunk.size() - zs.avail_out));
    } while (ret != Z_STREAM_END && zs.avail_in > 0);
    inflateEnd(&zs);
    if (ret == Z_STREAM_END || (ret == Z_OK && zs.avail_in == 0 && !out.empty())) {
      return true;
    }
  }
  return false;
}

// Resolve the dictionary's placeholder VRs for Implicit VR data sets
// (PS3.5 A.1, PS3.6 section 6): "US or SS", "OB or OW", LUT data, pointers.
static std::string resolve_implicit_vr(const std::string& vr, uint16_t group,
                                       uint16_t element, const DcmParsedFile& out) {
  if (vr == "xs") {
    // LUT Descriptors are always read as US (as DCMTK and pydicom do).
    bool lut_descriptor = group == 0x0028 &&
        ((element >= 0x1101 && element <= 0x1103) || element == 0x3002);
    return (!lut_descriptor && out.pixel_representation == 1) ? "SS" : "US";
  }
  if (vr == "ox") return out.bits_allocated > 8 ? "OW" : "OB";
  if (vr == "px" || vr == "lt") return "OW";
  if (vr == "up") return "UL";
  if (vr == "na") return "UN";
  return vr;
}

bool check_is_dicom_file(const std::string& path) {
  std::ifstream ifs(path, std::ios::binary);
  if (!ifs.good()) return false;

  uint8_t header[136];
  std::memset(header, 0, sizeof(header));
  ifs.read(reinterpret_cast<char*>(header), sizeof(header));
  std::streamsize n = ifs.gcount();
  if (n < 8) return false;

  if (n >= 132 && header[128] == 'D' && header[129] == 'I' &&
      header[130] == 'C' && header[131] == 'M') {
    return true;
  }

  bool explicit_vr = true, big_endian = false;
  return detect_raw_stream(header, static_cast<std::size_t>(n), explicit_vr, big_endian);
}

static constexpr int kMaxStreamNesting = 64;

static void parse_dataset_range(const std::vector<uint8_t>& buf,
                                std::size_t& pos,
                                std::size_t end_pos,
                                DcmParsedFile& out,
                                std::vector<DcmElementRecord>* current_item_elems,
                                bool stop_at_pixels,
                                int depth,
                                int max_depth,
                                const std::string& seq_prefix);

static void parse_sequence_items(const std::vector<uint8_t>& buf,
                                 std::size_t& pos,
                                 std::size_t sq_end,
                                 bool undefined_sq,
                                 DcmParsedFile& out,
                                 std::vector<std::vector<DcmElementRecord>>& sq_items,
                                 bool stop_at_pixels,
                                 int depth,
                                 int max_depth,
                                 const std::string& seq_tag_prefix) {
  if (depth > kMaxStreamNesting) {
    Rcpp::stop("DICOM sequence nesting exceeds maximum allowed depth (64).");
  }

  const std::size_t limit = std::min<std::size_t>(sq_end, buf.size());
  int item_idx = 0;
  bool big_endian = out.big_endian;
  const bool emit_children = (depth < max_depth);

  while (pos + 8 <= limit) {
    uint16_t ig = read_u16(&buf[pos], big_endian);
    uint16_t ie = read_u16(&buf[pos + 2], big_endian);

    if (ig == 0xFFFE) {
      uint32_t ilen = read_u32(&buf[pos + 4], big_endian);
      pos += 8;

      if (ie == 0xE0DD) {
        // Sequence Delimitation Item — end of undefined-length sequence
        break;
      }
      if (ie == 0xE00D) {
        // Stray Item Delimitation Item at sequence level
        continue;
      }
      if (ie == 0xE000) {
        std::string item_prefix = emit_children
                                    ? (seq_tag_prefix + "[" + std::to_string(item_idx) + "]")
                                    : "";
        ++item_idx;
        std::vector<DcmElementRecord> item_elems;

        if (ilen == 0xFFFFFFFFU) {
          // Pass max_depth unchanged; parse_dataset_range scans past (FFFE,E00D) without recording if depth > max_depth
          parse_dataset_range(
              buf, pos, limit, out,
              emit_children ? &item_elems : nullptr,
              stop_at_pixels, depth + 1, max_depth, item_prefix);
        } else {
          std::size_t item_end = (ilen <= limit - pos) ? (pos + ilen) : limit;
          if (emit_children && ilen > 0) {
            parse_dataset_range(
                buf, pos, item_end, out, &item_elems,
                stop_at_pixels, depth + 1, max_depth, item_prefix);
          }
          pos = item_end;
        }

        if (emit_children) {
          sq_items.push_back(std::move(item_elems));
        }
        continue;
      }

      if (ilen != 0xFFFFFFFFU) {
        pos = (ilen <= limit - pos) ? (pos + ilen) : limit;
      }
      continue;
    }

    // Fallback for non-standard explicit-length sequence lacking (FFFE,E000) item wrapper
    if (!undefined_sq && item_idx == 0) {
      std::string item_prefix = emit_children ? (seq_tag_prefix + "[0]") : "";
      ++item_idx;
      std::vector<DcmElementRecord> item_elems;
      if (emit_children) {
        parse_dataset_range(
            buf, pos, limit, out, &item_elems,
            stop_at_pixels, depth + 1, max_depth, item_prefix);
        sq_items.push_back(std::move(item_elems));
      }
      pos = limit;
    }
    break;
  }
}

static void parse_dataset_range(const std::vector<uint8_t>& buf,
                                std::size_t& pos,
                                std::size_t end_pos,
                                DcmParsedFile& out,
                                std::vector<DcmElementRecord>* current_item_elems,
                                bool stop_at_pixels,
                                int depth,
                                int max_depth,
                                const std::string& seq_prefix) {
  if (depth > kMaxStreamNesting) {
    Rcpp::stop("DICOM sequence nesting exceeds maximum allowed depth (64).");
  }

  const std::size_t limit = std::min<std::size_t>(end_pos, buf.size());
  const bool record_elem = (depth <= max_depth);

  // A sequence item may declare its own Specific Character Set; it applies
  // to that item only.
  struct CharsetScope {
    DcmParsedFile& f;
    CharsetSpec saved;
    bool restore;
    ~CharsetScope() { if (restore) f.charset = saved; }
  } charset_scope{out, out.charset, depth > 0};

  while (pos + 8 <= limit) {
    uint16_t group_le = read_u16(&buf[pos], false);
    bool in_meta = (group_le == 0x0002 && depth == 0);
    bool big_endian = in_meta ? false : out.big_endian;
    bool explicit_vr = in_meta ? true : out.explicit_vr;

    uint16_t group = read_u16(&buf[pos], big_endian);
    uint16_t element = read_u16(&buf[pos + 2], big_endian);
    pos += 4;

    // Handle Item / Sequence Delimitation tags (FFFE,E000 / FFFE,E00D / FFFE,E0DD)
    if (group == 0xFFFE) {
      if (pos + 4 > limit) break;
      uint32_t item_len = read_u32(&buf[pos], big_endian);
      pos += 4;
      if (element == 0xE00D) {
        // End of undefined-length item
        break;
      }
      if (element == 0xE0DD) {
        // Undefined-length item hit Sequence Delimitation Item directly (missing E00D)
        if (depth > 0) {
          pos -= 8; // Rewind so enclosing parse_sequence_items consumes (FFFE,E0DD)
        }
        break;
      }
      if (element == 0xE000) {
        if (item_len == 0xFFFFFFFFU) {
          parse_dataset_range(buf, pos, limit, out, current_item_elems, stop_at_pixels, depth + 1, max_depth, seq_prefix);
        } else {
          std::size_t item_end = (item_len <= limit - pos) ? (pos + item_len) : limit;
          parse_dataset_range(buf, pos, item_end, out, current_item_elems, stop_at_pixels, depth + 1, max_depth, seq_prefix);
          pos = item_end;
        }
        continue;
      }
    }

    const DcmDictEntry* dict = lookup_dict_tag(group, element);
    std::string vr;
    uint32_t length = 0;

    // Group length (gggg,0000) is always UL
    if (explicit_vr) {
      char vr_chars[3] = {
        static_cast<char>(buf[pos]),
        static_cast<char>(buf[pos + 1]),
        '\0'
      };
      if (is_valid_vr_code(vr_chars)) {
        vr = vr_chars;
        pos += 2;
        if (is_long_length_vr(vr)) {
          if (pos + 6 > limit) break;
          pos += 2; // skip 2 reserved bytes
          length = read_u32(&buf[pos], big_endian);
          pos += 4;
        } else {
          length = read_u16(&buf[pos], big_endian);
          pos += 2;
        }
      } else {
        // Fallback if implicit VR encountered inside explicit stream
        vr = dict ? resolve_implicit_vr(dict->vr, group, element, out) : (element == 0x0000 ? "UL" : "UN");
        length = read_u32(&buf[pos], big_endian);
        pos += 4;
      }
    } else {
      vr = dict ? resolve_implicit_vr(dict->vr, group, element, out) : (element == 0x0000 ? "UL" : "UN");
      length = read_u32(&buf[pos], big_endian);
      pos += 4;
    }

    // Handle Pixel Data (7FE0,0010) at top level
    if (group == 0x7FE0 && element == 0x0010 && depth == 0) {
      if (stop_at_pixels) {
        DcmElementRecord rec;
        rec.group = group;
        rec.element = element;
        rec.vr = vr;
        rec.length = length;
        rec.name = dict ? dict->name : "Pixel Data";
        rec.keyword = dict ? dict->keyword : "PixelData";
        rec.vm = dict ? dict->vm : "1";
        rec.value_str = "[Pixel Data]";
        rec.depth = depth;
        rec.seq_path = seq_prefix;
        out.elements.push_back(std::move(rec));
        return;
      }

      if (length == 0xFFFFFFFFU) {
        out.encapsulated_pixels = true;
        // Parse encapsulated fragments (FFFE,E000) until Sequence Delimitation (FFFE,E0DD)
        bool first_item = true;
        while (pos + 8 <= limit) {
          uint16_t fg = read_u16(&buf[pos], big_endian);
          uint16_t fe = read_u16(&buf[pos + 2], big_endian);
          uint32_t flen = read_u32(&buf[pos + 4], big_endian);
          pos += 8;
          if (fg == 0xFFFE && fe == 0xE0DD) {
            break;
          }
          if (fg == 0xFFFE && fe == 0xE000) {
            if (flen > limit - pos) flen = static_cast<uint32_t>(limit - pos);
            if (!first_item && flen > 0) {
              out.pixel_fragments.emplace_back(buf.begin() + pos, buf.begin() + pos + flen);
            }
            first_item = false;
            pos += flen;
          } else {
            break;
          }
        }
        DcmElementRecord rec;
        rec.group = group;
        rec.element = element;
        rec.vr = vr;
        rec.length = static_cast<uint32_t>(out.pixel_fragments.size());
        rec.name = dict ? dict->name : "Pixel Data";
        rec.keyword = dict ? dict->keyword : "PixelData";
        rec.vm = dict ? dict->vm : "1";
        rec.value_str = "[Encapsulated Pixel Data]";
        rec.depth = depth;
        rec.seq_path = seq_prefix;
        out.elements.push_back(std::move(rec));
        continue;
      } else {
        std::size_t avail = (pos <= limit) ? (limit - pos) : 0;
        std::size_t actual_len = std::min<std::size_t>(length, avail);
        out.pixel_data.assign(buf.begin() + pos, buf.begin() + pos + actual_len);
        pos += actual_len;

        DcmElementRecord rec;
        rec.group = group;
        rec.element = element;
        rec.vr = vr;
        rec.length = static_cast<uint32_t>(actual_len);
        rec.name = dict ? dict->name : "Pixel Data";
        rec.keyword = dict ? dict->keyword : "PixelData";
        rec.vm = dict ? dict->vm : "1";
        rec.value_str = "[Pixel Data]";
        rec.depth = depth;
        rec.seq_path = seq_prefix;
        out.elements.push_back(std::move(rec));
        continue;
      }
    }

    // Sequence (SQ) or undefined length element
    if (vr == "SQ" || length == 0xFFFFFFFFU) {
      std::size_t sq_flat_idx = 0;
      DcmElementRecord rec;
      if (record_elem) {
        rec.group = group;
        rec.element = element;
        rec.vr = "SQ";
        rec.length = (length == 0xFFFFFFFFU) ? 0 : length;
        rec.name = dict ? dict->name : "Sequence";
        rec.keyword = dict ? dict->keyword : "Sequence";
        rec.vm = dict ? dict->vm : "1";
        rec.value_str = "[Sequence]";
        rec.depth = depth;
        rec.seq_path = seq_prefix;

        sq_flat_idx = out.elements.size();
        out.elements.push_back(rec);
      }

      std::string seq_tag_prefix = (depth < max_depth)
                                     ? (seq_prefix.empty()
                                          ? format_tag(group, element)
                                          : (seq_prefix + "/" + format_tag(group, element)))
                                     : "";
      std::vector<std::vector<DcmElementRecord>> sq_items;

      if (length == 0xFFFFFFFFU) {
        std::size_t sq_start = pos;
        parse_sequence_items(
            buf, pos, limit, true, out, sq_items,
            stop_at_pixels, depth, max_depth, seq_tag_prefix);
        if (record_elem) {
          out.elements[sq_flat_idx].length = static_cast<uint32_t>(pos >= sq_start ? (pos - sq_start) : 0);
        }
      } else {
        std::size_t sq_end = (length <= limit - pos) ? (pos + length) : limit;
        if (depth < max_depth && length > 0) {
          parse_sequence_items(
              buf, pos, sq_end, false, out, sq_items,
              stop_at_pixels, depth, max_depth, seq_tag_prefix);
        }
        pos = sq_end;
      }

      if (record_elem) {
        out.elements[sq_flat_idx].items = sq_items;
        if (current_item_elems != nullptr) {
          rec.length = out.elements[sq_flat_idx].length;
          rec.items = std::move(sq_items);
          current_item_elems->push_back(std::move(rec));
        }
      }
      continue;
    }

    if (length > limit - pos) {
      break;
    }

    if (!record_elem) {
      // O(1) skip when advancing past an undefined-length item beyond max_depth
      pos += length;
      continue;
    }

    DcmElementRecord rec;
    rec.group = group;
    rec.element = element;
    rec.vr = vr;
    rec.length = length;
    if (dict) {
      rec.name = dict->name;
      rec.keyword = dict->keyword;
      rec.vm = dict->vm;
    } else if (element == 0x0000) {
      rec.name = "Group Length";
      rec.keyword = "GroupLength";
      rec.vm = "1";
    } else if (group % 2 == 1) {
      rec.name = "Private Tag";
      rec.keyword = "PrivateTag";
      rec.vm = "1";
    } else {
      rec.name = "Unknown Tag & Data";
      rec.keyword = "UnknownTag";
      rec.vm = "1";
    }
    rec.depth = depth;
    rec.seq_path = seq_prefix;
    const uint8_t* vptr = &buf[pos];
    uint32_t vlen = length;
    std::string utf8_text;
    bool converted = false;
    if (is_charset_vr(vr) && needs_charset_decode(vptr, vlen)) {
      utf8_text = decode_to_utf8(std::string(reinterpret_cast<const char*>(vptr), vlen),
                                 out.charset, vr == "PN");
      vptr = reinterpret_cast<const uint8_t*>(utf8_text.data());
      vlen = static_cast<uint32_t>(utf8_text.size());
      converted = true;
    }
    rec.value_str = decode_element_value(vr, vptr, vlen, big_endian);
    if (converted) {
      rec.raw_bytes.assign(vptr, vptr + vlen);
    } else if (length <= 65536 || depth > 0 || (group == 0x0042 && element == 0x0011) ||
               group == 0x0028) {
      // Group 0028 holds LUT data (palette, modality, VOI) that can exceed 64 KiB.
      rec.raw_bytes.assign(buf.begin() + pos, buf.begin() + pos + length);
      // Keep raw bytes little endian so they can be re-emitted by the writer.
      if (big_endian) swap_units(rec.raw_bytes, vr_swap_unit(vr));
    }

    if (group == 0x0008 && element == 0x0005) {
      out.charset = parse_charset(rec.value_str);
    }
    if (depth == 0 && group == 0x0028 && (element == 0x0100 || element == 0x0103)) {
      try {
        (element == 0x0100 ? out.bits_allocated : out.pixel_representation) = std::stoi(rec.value_str);
      } catch (...) {}
    }

    // Update transfer syntax from (0002,0010)
    if (group == 0x0002 && element == 0x0010) {
      out.transfer_syntax = rec.value_str;
      if (out.transfer_syntax == "1.2.840.10008.1.2") {
        out.explicit_vr = false;
        out.big_endian = false;
      } else if (out.transfer_syntax == "1.2.840.10008.1.2.2") {
        out.explicit_vr = true;
        out.big_endian = true;
      } else {
        // Explicit VR Little Endian, Deflated (inflated before parsing) and
        // all encapsulated syntaxes.
        out.explicit_vr = true;
        out.big_endian = false;
      }
    }

    if (current_item_elems != nullptr) {
      current_item_elems->push_back(rec);
    }
    out.elements.push_back(std::move(rec));
    pos += length;
  }
}

DcmParsedFile parse_dicom_file(const std::string& path, bool stop_at_pixels, int max_depth) {
  DcmParsedFile result;
  result.filepath = path;

  std::ifstream ifs(path, std::ios::binary | std::ios::ate);
  if (!ifs.good()) {
    Rcpp::stop("Cannot open DICOM file: " + path);
  }
  std::streamsize file_size = ifs.tellg();
  if (file_size < 8) {
    Rcpp::stop("File is too small to be a valid DICOM file: " + path);
  }
  ifs.seekg(0, std::ios::beg);

  std::vector<uint8_t> buf(static_cast<std::size_t>(file_size));
  if (!ifs.read(reinterpret_cast<char*>(buf.data()), file_size)) {
    Rcpp::stop("Failed reading DICOM file: " + path);
  }

  std::size_t pos = 0;
  if (buf.size() >= 132 && buf[128] == 'D' && buf[129] == 'I' &&
      buf[130] == 'C' && buf[131] == 'M') {
    result.has_preamble = true;
    result.valid_dicom = true;
    pos = 132;
  } else {
    bool explicit_vr = true, big_endian = false;
    if (!detect_raw_stream(buf.data(), buf.size(), explicit_vr, big_endian)) {
      Rcpp::stop("File does not appear to be a valid DICOM file (missing DICM magic or valid initial tag): " + path);
    }
    result.has_preamble = false;
    result.valid_dicom = true;
    result.explicit_vr = explicit_vr;
    result.big_endian = big_endian;
    result.transfer_syntax = !explicit_vr ? "1.2.840.10008.1.2"
                           : big_endian ? "1.2.840.10008.1.2.2"
                                        : "1.2.840.10008.1.2.1";
    pos = 0;
  }

  // Deflated Explicit VR Little Endian: everything after the File Meta group
  // is a raw deflate stream (PS3.5 A.5). Inflate it in place.
  std::string meta_ts;
  std::size_t meta_end = scan_file_meta(buf, pos, meta_ts);
  if (meta_ts == "1.2.840.10008.1.2.1.99" && meta_end < buf.size()) {
    std::vector<uint8_t> inflated;
    if (!inflate_bytes(&buf[meta_end], buf.size() - meta_end, inflated)) {
      Rcpp::stop("Failed to inflate Deflated Explicit VR Little Endian data set: " + path);
    }
    buf.resize(meta_end);
    buf.insert(buf.end(), inflated.begin(), inflated.end());
    result.deflated = true;
  }

  parse_dataset_range(buf, pos, buf.size(), result, nullptr, stop_at_pixels, 0, max_depth, "");

  // Store native Big Endian pixel data little endian so every consumer (and
  // the writer, which always emits Little Endian) sees one byte order.
  // Samples of > 8 bits are swapped per sample; <= 8-bit data encoded as OW
  // is swapped in 16-bit words (PS3.5 section 8.1.1).
  if (result.big_endian && !result.encapsulated_pixels && !result.pixel_data.empty()) {
    int bits_alloc = 16;
    std::string pixel_vr = "OW";
    for (const auto& el : result.elements) {
      if (el.depth != 0) continue;
      if (el.group == 0x0028 && el.element == 0x0100) {
        try { bits_alloc = std::stoi(el.value_str); } catch (...) {}
      }
      if (el.group == 0x7FE0 && el.element == 0x0010) pixel_vr = el.vr;
    }
    int unit = (bits_alloc > 8) ? bits_alloc / 8 : (pixel_vr == "OW" ? 2 : 1);
    swap_units(result.pixel_data, unit);
  }
  return result;
}

} // namespace dicomtk

// [[Rcpp::export]]
bool cpp_is_dicom(const std::string& path) {
  return dicomtk::check_is_dicom_file(path);
}

// [[Rcpp::export]]
Rcpp::DataFrame cpp_read_dicom_header(const std::string& path,
                                      bool include_sequences = false,
                                      bool stop_at_pixels = true) {
  dicomtk::DcmParsedFile dcm = dicomtk::parse_dicom_file(path, stop_at_pixels, include_sequences ? 8 : 0);

  std::vector<std::string> files;
  std::vector<std::string> tags;
  std::vector<std::string> groups;
  std::vector<std::string> elements;
  std::vector<std::string> vrs;
  std::vector<int> lengths;
  std::vector<std::string> vms;
  std::vector<std::string> keywords;
  std::vector<std::string> names;
  std::vector<std::string> values;
  std::vector<int> depths;
  std::vector<std::string> seq_paths;

  for (const auto& el : dcm.elements) {
    if (!include_sequences && el.depth > 0) continue;
    char g_buf[8], e_buf[8];
    std::snprintf(g_buf, sizeof(g_buf), "%04X", el.group);
    std::snprintf(e_buf, sizeof(e_buf), "%04X", el.element);

    files.push_back(path);
    tags.push_back(dicomtk::format_tag(el.group, el.element));
    groups.push_back(g_buf);
    elements.push_back(e_buf);
    vrs.push_back(el.vr);
    lengths.push_back(static_cast<int>(el.length));
    vms.push_back(el.vm);
    keywords.push_back(el.keyword);
    names.push_back(el.name);
    values.push_back(el.value_str);
    depths.push_back(el.depth);
    seq_paths.push_back(el.seq_path);
  }

  // Text values are UTF-8 (see rcpp_charset.cpp); mark them so R does not
  // reinterpret them in a non-UTF-8 native locale.
  Rcpp::CharacterVector values_utf8(values.size());
  for (std::size_t i = 0; i < values.size(); ++i) {
    values_utf8[i] = Rf_mkCharCE(values[i].c_str(), CE_UTF8);
  }

  return Rcpp::DataFrame::create(
    Rcpp::_["file"] = files,
    Rcpp::_["tag"] = tags,
    Rcpp::_["group"] = groups,
    Rcpp::_["element"] = elements,
    Rcpp::_["vr"] = vrs,
    Rcpp::_["length"] = lengths,
    Rcpp::_["vm"] = vms,
    Rcpp::_["keyword"] = keywords,
    Rcpp::_["name"] = names,
    Rcpp::_["value"] = values_utf8,
    Rcpp::_["depth"] = depths,
    Rcpp::_["sequence_path"] = seq_paths,
    Rcpp::_["stringsAsFactors"] = false
  );
}

// [[Rcpp::export]]
Rcpp::CharacterVector cpp_get_tag_values(const std::string& path,
                                         const Rcpp::CharacterVector& queries) {
  dicomtk::DcmParsedFile dcm = dicomtk::parse_dicom_file(path, true, 2);
  Rcpp::CharacterVector out(queries.size(), NA_STRING);
  Rcpp::CharacterVector out_names(queries.size());

  for (R_xlen_t i = 0; i < queries.size(); ++i) {
    std::string q = Rcpp::as<std::string>(queries[i]);
    out_names[i] = q;

    uint16_t target_g = 0, target_e = 0;
    bool has_tag = dicomtk::parse_tag_string(q, target_g, target_e);
    if (!has_tag) {
      const auto* entry = dicomtk::lookup_dict_keyword(q);
      if (entry) {
        target_g = entry->group;
        target_e = entry->element;
        has_tag = true;
      }
    }

    auto matches = [&](const dicomtk::DcmElementRecord& el) {
      if (has_tag) {
        return el.group == target_g && el.element == target_e;
      }
      return el.keyword == q || el.name == q;
    };

    bool found = false;
    // Search top-level (depth == 0) attributes first before falling back to sequence items
    for (const auto& el : dcm.elements) {
      if (el.depth == 0 && matches(el)) {
        out[i] = Rf_mkCharCE(el.value_str.c_str(), CE_UTF8);
        found = true;
        break;
      }
    }
    if (!found) {
      for (const auto& el : dcm.elements) {
        if (el.depth > 0 && matches(el)) {
          out[i] = Rf_mkCharCE(el.value_str.c_str(), CE_UTF8);
          break;
        }
      }
    }
  }
  out.attr("names") = out_names;
  return out;
}
