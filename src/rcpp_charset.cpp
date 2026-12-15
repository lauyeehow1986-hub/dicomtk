// Specific Character Set (0008,0005) decoding to UTF-8 (DICOM PS3.5 section 6.1).
//
// dicomtk keeps every text value in memory as UTF-8. Values of the VRs affected
// by Specific Character Set (SH, LO, ST, LT, PN, UC, UT) are converted when a
// file is parsed, and write_dicom_file() labels output containing non-ASCII
// text as ISO_IR 192. Conversion uses R's iconv wrapper (R_ext/Riconv.h); if
// an encoding is unavailable or a value is invalid, bytes are decoded as
// ISO 8859-1 so that the result is always valid UTF-8.
#include "rcpp_dcmtk.h"
#include <R_ext/Riconv.h>

namespace dicomtk {

namespace {

// How one run of bytes is decoded.
enum class SegKind {
  Ascii,     // pass through (G0 ASCII / JIS X 0201 romaji)
  Iconv,     // decode high-byte runs with `enc`, ASCII passes through
  Jis7Bit    // 7-bit two-byte JIS set: wrap with its escape for ISO-2022-JP
};

struct SegMode {
  SegKind kind = SegKind::Ascii;
  std::string enc;      // iconv encoding name
  std::string escape;   // escape sequence to re-emit for Jis7Bit
};

bool iconv_to_utf8(const std::string& in, const char* from, std::string& out) {
  void* cd = Riconv_open("UTF-8", from);
  if (cd == reinterpret_cast<void*>(-1)) return false;
  const char* inbuf = in.data();
  size_t inleft = in.size();
  std::string res(in.size() * 4 + 16, '\0');
  char* outbuf = &res[0];
  size_t outleft = res.size();
  size_t r = Riconv(cd, &inbuf, &inleft, &outbuf, &outleft);
  if (r != static_cast<size_t>(-1)) {
    // Flush any shift state (ISO-2022-*).
    r = Riconv(cd, nullptr, nullptr, &outbuf, &outleft);
  }
  Riconv_close(cd);
  if (r == static_cast<size_t>(-1) || inleft != 0) return false;
  res.resize(res.size() - outleft);
  out = res;
  return true;
}

std::string latin1_to_utf8(const std::string& in) {
  std::string out;
  out.reserve(in.size() * 2);
  for (unsigned char c : in) {
    if (c < 0x80) {
      out.push_back(static_cast<char>(c));
    } else {
      out.push_back(static_cast<char>(0xC0 | (c >> 6)));
      out.push_back(static_cast<char>(0x80 | (c & 0x3F)));
    }
  }
  return out;
}

bool is_valid_utf8(const std::string& s) {
  size_t i = 0;
  const size_t n = s.size();
  while (i < n) {
    unsigned char c = static_cast<unsigned char>(s[i]);
    int extra = 0;
    if (c < 0x80) { ++i; continue; }
    if ((c & 0xE0) == 0xC0 && c >= 0xC2) extra = 1;
    else if ((c & 0xF0) == 0xE0) extra = 2;
    else if ((c & 0xF8) == 0xF0 && c <= 0xF4) extra = 3;
    else return false;
    if (i + extra >= n) return false;
    for (int k = 1; k <= extra; ++k) {
      if ((static_cast<unsigned char>(s[i + k]) & 0xC0) != 0x80) return false;
    }
    i += extra + 1;
  }
  return true;
}

// Defined term (without "ISO_IR " / "ISO 2022 IR " prefix handling) -> mode.
bool term_mode(const std::string& term_in, SegMode& mode) {
  std::string term = term_in;
  while (!term.empty() && term.back() == ' ') term.pop_back();
  while (!term.empty() && term.front() == ' ') term.erase(term.begin());
  if (term.empty()) { mode = SegMode(); return true; }

  std::string num;
  if (term.rfind("ISO_IR ", 0) == 0) num = term.substr(7);
  else if (term.rfind("ISO 2022 IR ", 0) == 0) num = term.substr(12);

  static const std::map<std::string, std::string> kSingle = {
    {"6", ""}, {"100", "ISO-8859-1"}, {"101", "ISO-8859-2"},
    {"109", "ISO-8859-3"}, {"110", "ISO-8859-4"}, {"144", "ISO-8859-5"},
    {"127", "ISO-8859-6"}, {"126", "ISO-8859-7"}, {"138", "ISO-8859-8"},
    {"148", "ISO-8859-9"}, {"203", "ISO-8859-15"}, {"166", "TIS-620"},
    {"13", "SHIFT_JIS"}, {"192", "UTF-8"}, {"149", "EUC-KR"}, {"58", "GB2312"}
  };
  if (!num.empty()) {
    if (num == "87" || num == "159") {
      mode.kind = SegKind::Jis7Bit;
      mode.enc = (num == "87") ? "ISO-2022-JP" : "ISO-2022-JP-2";
      mode.escape = (num == "87") ? "\x1b$B" : "\x1b$(D";
      return true;
    }
    auto it = kSingle.find(num);
    if (it == kSingle.end()) return false;
    mode.kind = it->second.empty() ? SegKind::Ascii : SegKind::Iconv;
    mode.enc = it->second;
    return true;
  }
  if (term == "GB18030" || term == "GBK") {
    mode.kind = SegKind::Iconv;
    mode.enc = term;
    return true;
  }
  return false;
}

// Escape sequence (bytes after ESC) -> mode. Returns consumed length or 0.
size_t escape_mode(const std::string& s, size_t i, SegMode& mode) {
  struct Esc { const char* seq; SegKind kind; const char* enc; };
  static const Esc kEsc[] = {
    {"$(D", SegKind::Jis7Bit, "ISO-2022-JP-2"},
    {"$)C", SegKind::Iconv, "EUC-KR"},
    {"$)A", SegKind::Iconv, "GB2312"},
    {"$B", SegKind::Jis7Bit, "ISO-2022-JP"},
    {"$@", SegKind::Jis7Bit, "ISO-2022-JP"},
    {"(B", SegKind::Ascii, ""},
    {"(J", SegKind::Ascii, ""},
    {")I", SegKind::Iconv, "SHIFT_JIS"},
    {"-A", SegKind::Iconv, "ISO-8859-1"},
    {"-B", SegKind::Iconv, "ISO-8859-2"},
    {"-C", SegKind::Iconv, "ISO-8859-3"},
    {"-D", SegKind::Iconv, "ISO-8859-4"},
    {"-L", SegKind::Iconv, "ISO-8859-5"},
    {"-G", SegKind::Iconv, "ISO-8859-6"},
    {"-F", SegKind::Iconv, "ISO-8859-7"},
    {"-H", SegKind::Iconv, "ISO-8859-8"},
    {"-M", SegKind::Iconv, "ISO-8859-9"},
    {"-b", SegKind::Iconv, "ISO-8859-15"},
    {"-T", SegKind::Iconv, "TIS-620"}
  };
  for (const auto& e : kEsc) {
    size_t len = std::strlen(e.seq);
    if (s.compare(i, len, e.seq) == 0) {
      mode.kind = e.kind;
      mode.enc = e.enc;
      mode.escape = std::string("\x1b") + e.seq;
      return len;
    }
  }
  return 0;
}

void append_decoded(std::string& out, const std::string& seg, const SegMode& mode) {
  if (seg.empty()) return;
  std::string dec;
  switch (mode.kind) {
    case SegKind::Jis7Bit:
      if (iconv_to_utf8(mode.escape + seg + "\x1b(B", mode.enc.c_str(), dec) ||
          iconv_to_utf8(mode.escape + seg + "\x1b(B", "ISO-2022-JP-2", dec)) {
        out += dec;
      } else {
        out += latin1_to_utf8(seg);
      }
      return;
    case SegKind::Ascii:
      out += latin1_to_utf8(seg);
      return;
    case SegKind::Iconv: {
      // ASCII bytes pass through; runs of high bytes use the G1 encoding.
      size_t i = 0;
      while (i < seg.size()) {
        size_t j = i;
        bool high = static_cast<unsigned char>(seg[i]) >= 0x80;
        while (j < seg.size() && (static_cast<unsigned char>(seg[j]) >= 0x80) == high) ++j;
        std::string run = seg.substr(i, j - i);
        if (!high) {
          out += run;
        } else if (iconv_to_utf8(run, mode.enc.c_str(), dec)) {
          out += dec;
        } else {
          out += latin1_to_utf8(run);
        }
        i = j;
      }
      return;
    }
  }
}

std::string decode_iso2022(const std::string& in, const SegMode& initial, bool is_pn) {
  std::string out;
  std::string seg;
  SegMode mode = initial;
  for (size_t i = 0; i < in.size(); ++i) {
    char c = in[i];
    if (c == '\x1b') {
      SegMode next;
      size_t used = escape_mode(in, i + 1, next);
      if (used > 0) {
        append_decoded(out, seg, mode);
        seg.clear();
        mode = next;
        i += used;
        continue;
      }
    }
    bool delim = (c == '\\' || c == '\r' || c == '\n' || c == '\t' || c == '\f' ||
                  (is_pn && (c == '^' || c == '=')));
    // Inside a 7-bit two-byte set these bytes are part of characters.
    if (delim && mode.kind != SegKind::Jis7Bit) {
      append_decoded(out, seg, mode);
      seg.clear();
      out.push_back(c);
      mode = initial;
      continue;
    }
    seg.push_back(c);
  }
  append_decoded(out, seg, mode);
  return out;
}

} // namespace

CharsetSpec parse_charset(const std::string& value) {
  CharsetSpec cs;
  std::string term;
  std::vector<std::string> terms;
  for (char c : value) {
    if (c == '\\') { terms.push_back(term); term.clear(); }
    else term.push_back(c);
  }
  terms.push_back(term);
  for (auto& t : terms) {
    while (!t.empty() && (t.back() == ' ' || t.back() == '\0')) t.pop_back();
    while (!t.empty() && t.front() == ' ') t.erase(t.begin());
  }
  cs.terms = terms;
  for (const auto& t : terms) {
    if (t.rfind("ISO 2022", 0) == 0) cs.iso2022 = true;
  }
  return cs;
}

bool is_charset_vr(const std::string& vr) {
  return vr == "SH" || vr == "LO" || vr == "ST" || vr == "LT" ||
         vr == "PN" || vr == "UC" || vr == "UT";
}

bool needs_charset_decode(const uint8_t* data, std::size_t len) {
  for (std::size_t i = 0; i < len; ++i) {
    if (data[i] >= 0x80 || data[i] == 0x1b) return true;
  }
  return false;
}

std::string decode_to_utf8(const std::string& bytes, const CharsetSpec& cs, bool is_pn) {
  SegMode initial;
  const std::string first = cs.terms.empty() ? std::string() : cs.terms[0];
  bool known = term_mode(first, initial);

  if (cs.iso2022 || cs.terms.size() > 1) {
    if (!known) initial = SegMode();
    return decode_iso2022(bytes, initial, is_pn);
  }

  std::string dec;
  if (!known || initial.kind == SegKind::Ascii) {
    // No (or unknown) Specific Character Set but non-ASCII bytes: accept
    // UTF-8 if valid, otherwise assume ISO 8859-1 (the common legacy case).
    return is_valid_utf8(bytes) ? bytes : latin1_to_utf8(bytes);
  }
  if (initial.enc == "UTF-8") {
    return is_valid_utf8(bytes) ? bytes : latin1_to_utf8(bytes);
  }
  if (iconv_to_utf8(bytes, initial.enc.c_str(), dec)) return dec;
  return latin1_to_utf8(bytes);
}

} // namespace dicomtk
