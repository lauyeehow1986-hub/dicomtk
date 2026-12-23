#include "rcpp_dcmtk.h"
#include <algorithm>
#include <cstdio>
#include <thread>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <netdb.h>
#include <unistd.h>
#include <fcntl.h>
#endif

namespace dicomtk {

static void push_u16_be(std::vector<uint8_t>& b, uint16_t v) {
  b.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
  b.push_back(static_cast<uint8_t>(v & 0xFF));
}

static void push_u32_be(std::vector<uint8_t>& b, uint32_t v) {
  b.push_back(static_cast<uint8_t>((v >> 24) & 0xFF));
  b.push_back(static_cast<uint8_t>((v >> 16) & 0xFF));
  b.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
  b.push_back(static_cast<uint8_t>(v & 0xFF));
}

static void push_u16_le(std::vector<uint8_t>& b, uint16_t v) {
  b.push_back(static_cast<uint8_t>(v & 0xFF));
  b.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
}

static void push_u32_le(std::vector<uint8_t>& b, uint32_t v) {
  b.push_back(static_cast<uint8_t>(v & 0xFF));
  b.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
  b.push_back(static_cast<uint8_t>((v >> 16) & 0xFF));
  b.push_back(static_cast<uint8_t>((v >> 24) & 0xFF));
}

static std::vector<uint8_t> build_associate_rq_pdu(const std::string& called_ae,
                                                   const std::string& calling_ae,
                                                   const std::string& abstract_syntax) {
  std::vector<uint8_t> payload;
  push_u16_be(payload, 0x0001); // Protocol version 1
  push_u16_be(payload, 0x0000); // Reserved

  std::string called = called_ae.substr(0, 16);
  called.append(16 - called.size(), ' ');
  payload.insert(payload.end(), called.begin(), called.end());

  std::string calling = calling_ae.substr(0, 16);
  calling.append(16 - calling.size(), ' ');
  payload.insert(payload.end(), calling.begin(), calling.end());

  payload.resize(payload.size() + 32, 0); // 32 reserved bytes

  // Application Context Item (0x10): "1.2.840.10008.3.1.1.1"
  std::string app_ctx = "1.2.840.10008.3.1.1.1";
  payload.push_back(0x10);
  payload.push_back(0x00);
  push_u16_be(payload, static_cast<uint16_t>(app_ctx.size()));
  payload.insert(payload.end(), app_ctx.begin(), app_ctx.end());

  // Presentation Context Item (0x20)
  std::vector<uint8_t> pres_ctx;
  pres_ctx.push_back(0x01); // Context ID = 1
  pres_ctx.push_back(0x00);
  pres_ctx.push_back(0x00);
  pres_ctx.push_back(0x00);

  // Abstract Syntax Sub-item (0x30)
  pres_ctx.push_back(0x30);
  pres_ctx.push_back(0x00);
  push_u16_be(pres_ctx, static_cast<uint16_t>(abstract_syntax.size()));
  pres_ctx.insert(pres_ctx.end(), abstract_syntax.begin(), abstract_syntax.end());

  // Transfer Syntax Sub-item (0x40): Implicit VR Little Endian "1.2.840.10008.1.2"
  std::string ts_uid = "1.2.840.10008.1.2";
  pres_ctx.push_back(0x40);
  pres_ctx.push_back(0x00);
  push_u16_be(pres_ctx, static_cast<uint16_t>(ts_uid.size()));
  pres_ctx.insert(pres_ctx.end(), ts_uid.begin(), ts_uid.end());

  payload.push_back(0x20);
  payload.push_back(0x00);
  push_u16_be(payload, static_cast<uint16_t>(pres_ctx.size()));
  payload.insert(payload.end(), pres_ctx.begin(), pres_ctx.end());

  // User Information Item (0x50) with Max PDU Length (0x51) = 16384
  std::vector<uint8_t> user_info;
  user_info.push_back(0x51);
  user_info.push_back(0x00);
  push_u16_be(user_info, 4);
  push_u32_be(user_info, 16384);

  payload.push_back(0x50);
  payload.push_back(0x00);
  push_u16_be(payload, static_cast<uint16_t>(user_info.size()));
  payload.insert(payload.end(), user_info.begin(), user_info.end());

  std::vector<uint8_t> pdu;
  pdu.push_back(0x01); // A-ASSOCIATE-RQ
  pdu.push_back(0x00);
  push_u32_be(pdu, static_cast<uint32_t>(payload.size()));
  pdu.insert(pdu.end(), payload.begin(), payload.end());
  return pdu;
}

// C-ECHO-RQ, or the C-ECHO-RSP that answers it with `status`
static std::vector<uint8_t> build_cecho_pdu(bool response = false, uint16_t status = 0) {
  std::string uid = "1.2.840.10008.1.1"; // Verification SOP Class
  if (uid.size() % 2 == 1) uid.push_back('\0');

  std::vector<uint8_t> cmd_elems;
  // (0000,0002) AffectedSOPClassUID
  push_u16_le(cmd_elems, 0x0000);
  push_u16_le(cmd_elems, 0x0002);
  push_u32_le(cmd_elems, static_cast<uint32_t>(uid.size()));
  cmd_elems.insert(cmd_elems.end(), uid.begin(), uid.end());

  // (0000,0100) CommandField = 0x0030 (C-ECHO-RQ) or 0x8030 (C-ECHO-RSP)
  push_u16_le(cmd_elems, 0x0000);
  push_u16_le(cmd_elems, 0x0100);
  push_u32_le(cmd_elems, 2);
  push_u16_le(cmd_elems, response ? 0x8030 : 0x0030);

  // (0000,0110) MessageID = 1 or (0000,0120) MessageIDBeingRespondedTo = 1
  push_u16_le(cmd_elems, 0x0000);
  push_u16_le(cmd_elems, response ? 0x0120 : 0x0110);
  push_u32_le(cmd_elems, 2);
  push_u16_le(cmd_elems, 1);

  // (0000,0800) CommandDataSetType = 0x0101 (no dataset)
  push_u16_le(cmd_elems, 0x0000);
  push_u16_le(cmd_elems, 0x0800);
  push_u32_le(cmd_elems, 2);
  push_u16_le(cmd_elems, 0x0101);

  if (response) {
    // (0000,0900) Status
    push_u16_le(cmd_elems, 0x0000);
    push_u16_le(cmd_elems, 0x0900);
    push_u32_le(cmd_elems, 2);
    push_u16_le(cmd_elems, status);
  }

  std::vector<uint8_t> cmd;
  // (0000,0000) CommandGroupLength
  push_u16_le(cmd, 0x0000);
  push_u16_le(cmd, 0x0000);
  push_u32_le(cmd, 4);
  push_u32_le(cmd, static_cast<uint32_t>(cmd_elems.size()));
  cmd.insert(cmd.end(), cmd_elems.begin(), cmd_elems.end());

  // PDV item: length (4 bytes BE) + context ID (1) + message control header (0x03 = command, last fragment)
  std::vector<uint8_t> pdv;
  push_u32_be(pdv, static_cast<uint32_t>(cmd.size() + 2));
  pdv.push_back(0x01);
  pdv.push_back(0x03);
  pdv.insert(pdv.end(), cmd.begin(), cmd.end());

  // P-DATA-TF PDU (0x04)
  std::vector<uint8_t> pdu;
  pdu.push_back(0x04);
  pdu.push_back(0x00);
  push_u32_be(pdu, static_cast<uint32_t>(pdv.size()));
  pdu.insert(pdu.end(), pdv.begin(), pdv.end());
  return pdu;
}

static std::vector<uint8_t> build_release_rq_pdu() {
  std::vector<uint8_t> pdu = {0x05, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00};
  return pdu;
}

// A-ASSOCIATE-AC for the A-ASSOCIATE-RQ with the given body, answering its
// presentation context 1 with `pc_result` (0 = acceptance)
static std::vector<uint8_t> build_associate_ac_pdu(const std::vector<uint8_t>& rq_body,
                                                   uint8_t pc_result) {
  std::vector<uint8_t> payload(rq_body.begin(),
                               rq_body.begin() + std::min<size_t>(rq_body.size(), 68));
  payload.resize(68, 0);
  auto add_item = [&payload](uint8_t type, const std::vector<uint8_t>& item) {
    payload.push_back(type);
    payload.push_back(0x00);
    push_u16_be(payload, static_cast<uint16_t>(item.size()));
    payload.insert(payload.end(), item.begin(), item.end());
  };
  const std::string app_ctx = "1.2.840.10008.3.1.1.1";
  add_item(0x10, std::vector<uint8_t>(app_ctx.begin(), app_ctx.end()));

  const std::string ts_uid = "1.2.840.10008.1.2";
  std::vector<uint8_t> pres_ctx = {0x01, 0x00, pc_result, 0x00, 0x40, 0x00};
  push_u16_be(pres_ctx, static_cast<uint16_t>(ts_uid.size()));
  pres_ctx.insert(pres_ctx.end(), ts_uid.begin(), ts_uid.end());
  add_item(0x21, pres_ctx);

  std::vector<uint8_t> user_info = {0x51, 0x00, 0x00, 0x04};
  push_u32_be(user_info, 16384);
  add_item(0x50, user_info);

  std::vector<uint8_t> pdu = {0x02, 0x00};
  push_u32_be(pdu, static_cast<uint32_t>(payload.size()));
  pdu.insert(pdu.end(), payload.begin(), payload.end());
  return pdu;
}

#ifdef _WIN32
typedef SOCKET socket_t;
#else
typedef int socket_t;
#endif

static bool recv_all(socket_t sock, uint8_t* buf, size_t n) {
  size_t got = 0;
  while (got < n) {
    int r = recv(sock, reinterpret_cast<char*>(buf + got), static_cast<int>(n - got), 0);
    if (r <= 0) return false;
    got += static_cast<size_t>(r);
  }
  return true;
}

// Reads one PDU. False when the peer closed, timed out or sent an absurd length.
static bool recv_pdu(socket_t sock, uint8_t& type, std::vector<uint8_t>& body) {
  uint8_t hdr[6];
  if (!recv_all(sock, hdr, 6)) return false;
  type = hdr[0];
  uint32_t len = (static_cast<uint32_t>(hdr[2]) << 24) | (static_cast<uint32_t>(hdr[3]) << 16) |
                 (static_cast<uint32_t>(hdr[4]) << 8) | static_cast<uint32_t>(hdr[5]);
  if (len > (1u << 20)) return false; // we announce a maximum of 16384 bytes
  body.assign(len, 0);
  return len == 0 || recv_all(sock, body.data(), len);
}

// Result for presentation context 1 in an A-ASSOCIATE-AC body, -1 if absent
static int presentation_context_result(const std::vector<uint8_t>& body) {
  size_t pos = 68;
  while (pos + 4 <= body.size()) {
    size_t len = (static_cast<size_t>(body[pos + 2]) << 8) | body[pos + 3];
    if (pos + 4 + len > body.size()) return -1;
    if (body[pos] == 0x21 && len >= 4 && body[pos + 4] == 0x01) return body[pos + 6];
    pos += 4 + len;
  }
  return -1;
}

// Appends the command fragments of a P-DATA-TF body to `cmd`.
// Returns false if malformed; `last` is set once the last fragment has arrived.
static bool append_command(const std::vector<uint8_t>& body, std::vector<uint8_t>& cmd, bool& last) {
  size_t pos = 0;
  while (pos + 6 <= body.size()) {
    size_t len = (static_cast<size_t>(body[pos]) << 24) | (static_cast<size_t>(body[pos + 1]) << 16) |
                 (static_cast<size_t>(body[pos + 2]) << 8) | body[pos + 3];
    if (len < 2 || len > body.size() - pos - 4) return false;
    uint8_t control = body[pos + 5];
    if (control & 0x01) {
      cmd.insert(cmd.end(), body.begin() + pos + 6, body.begin() + pos + 4 + len);
      if (control & 0x02) last = true;
    }
    pos += 4 + len;
  }
  return pos == body.size();
}

// Value of the US element (0000,element) in an implicit VR little endian
// command set, -1 if absent
static int command_us(const std::vector<uint8_t>& cmd, uint16_t element) {
  size_t pos = 0;
  while (pos + 8 <= cmd.size()) {
    uint16_t g = static_cast<uint16_t>(cmd[pos] | (cmd[pos + 1] << 8));
    uint16_t e = static_cast<uint16_t>(cmd[pos + 2] | (cmd[pos + 3] << 8));
    size_t len = static_cast<size_t>(cmd[pos + 4]) | (static_cast<size_t>(cmd[pos + 5]) << 8) |
                 (static_cast<size_t>(cmd[pos + 6]) << 16) | (static_cast<size_t>(cmd[pos + 7]) << 24);
    pos += 8;
    if (len > cmd.size() - pos) return -1;
    if (g == 0x0000 && e == element && len == 2) return cmd[pos] | (cmd[pos + 1] << 8);
    pos += len;
  }
  return -1;
}

// Waits for the C-ECHO-RSP. Returns an empty string on success, else the reason.
static std::string receive_echo_response(socket_t sock) {
  std::vector<uint8_t> cmd;
  bool last = false;
  while (!last) {
    uint8_t type = 0;
    std::vector<uint8_t> body;
    if (!recv_pdu(sock, type, body)) return "Failed receiving C-ECHO-RSP";
    if (type == 0x07) return "PACS peer aborted the association";
    if (type != 0x04) return "Unexpected PDU type " + std::to_string(type) + " instead of C-ECHO-RSP";
    if (!append_command(body, cmd, last) || cmd.size() > 65536) return "Malformed C-ECHO-RSP";
  }
  int status = command_us(cmd, 0x0900);
  if (command_us(cmd, 0x0100) != 0x8030 || status < 0) {
    return "PACS peer did not answer with a C-ECHO-RSP";
  }
  if (status != 0) {
    char hex[8];
    std::snprintf(hex, sizeof(hex), "0x%04X", status);
    return std::string("PACS peer answered C-ECHO with status ") + hex;
  }
  return "";
}

} // namespace dicomtk

// [[Rcpp::export]]
Rcpp::List cpp_dicom_echo(const std::string& host,
                          int port,
                          const std::string& called_ae = "ANY-SCP",
                          const std::string& calling_ae = "DICOMTK",
                          int timeout_ms = 5000) {
#ifdef _WIN32
  WSADATA wsa;
  WSAStartup(MAKEWORD(2, 2), &wsa);
#endif

  auto start_time = std::chrono::steady_clock::now();
  struct addrinfo hints, *res = nullptr;
  std::memset(&hints, 0, sizeof(hints));
  hints.ai_family = AF_UNSPEC;
  hints.ai_socktype = SOCK_STREAM;

  std::string port_str = std::to_string(port);
  int gai = getaddrinfo(host.c_str(), port_str.c_str(), &hints, &res);
  if (gai != 0 || res == nullptr) {
#ifdef _WIN32
    WSACleanup();
#endif
    return Rcpp::List::create(
      Rcpp::_["success"] = false,
      Rcpp::_["status"] = "DNS_RESOLUTION_FAILED",
      Rcpp::_["message"] = "Could not resolve host: " + host,
      Rcpp::_["elapsed_ms"] = NA_REAL
    );
  }

#ifdef _WIN32
  SOCKET sock = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
  if (sock == INVALID_SOCKET) {
    freeaddrinfo(res);
    WSACleanup();
    return Rcpp::List::create(
      Rcpp::_["success"] = false,
      Rcpp::_["status"] = "SOCKET_ERROR",
      Rcpp::_["message"] = "Failed to create TCP socket",
      Rcpp::_["elapsed_ms"] = NA_REAL
    );
  }
  DWORD tv = static_cast<DWORD>(timeout_ms);
  setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&tv), sizeof(tv));
  setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, reinterpret_cast<const char*>(&tv), sizeof(tv));
#else
  int sock = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
  if (sock < 0) {
    freeaddrinfo(res);
    return Rcpp::List::create(
      Rcpp::_["success"] = false,
      Rcpp::_["status"] = "SOCKET_ERROR",
      Rcpp::_["message"] = "Failed to create TCP socket",
      Rcpp::_["elapsed_ms"] = NA_REAL
    );
  }
#ifdef SO_NOSIGPIPE
  int nosig = 1;
  setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &nosig, sizeof(nosig));
#endif
  struct timeval tv;
  tv.tv_sec = timeout_ms / 1000;
  tv.tv_usec = (timeout_ms % 1000) * 1000;
  setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
  setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
#endif

  int conn = connect(sock, res->ai_addr, static_cast<int>(res->ai_addrlen));
  freeaddrinfo(res);
  if (conn != 0) {
#ifdef _WIN32
    closesocket(sock);
    WSACleanup();
#else
    close(sock);
#endif
    return Rcpp::List::create(
      Rcpp::_["success"] = false,
      Rcpp::_["status"] = "CONNECTION_REFUSED",
      Rcpp::_["message"] = "Could not connect to " + host + ":" + port_str,
      Rcpp::_["elapsed_ms"] = NA_REAL
    );
  }

  // Send A-ASSOCIATE-RQ for Verification SOP Class (1.2.840.10008.1.1)
  std::vector<uint8_t> assoc_rq = dicomtk::build_associate_rq_pdu(called_ae, calling_ae, "1.2.840.10008.1.1");
  send(sock, reinterpret_cast<const char*>(assoc_rq.data()), static_cast<int>(assoc_rq.size()), 0);

  uint8_t pdu_type = 0;
  std::vector<uint8_t> assoc_body;
  if (!dicomtk::recv_pdu(sock, pdu_type, assoc_body) || pdu_type != 0x02) { // 0x02 = A-ASSOCIATE-AC
#ifdef _WIN32
    closesocket(sock);
    WSACleanup();
#else
    close(sock);
#endif
    return Rcpp::List::create(
      Rcpp::_["success"] = false,
      Rcpp::_["status"] = "ASSOCIATION_REJECTED",
      Rcpp::_["message"] = "PACS peer did not accept association (PDU type: " +
                           std::to_string(pdu_type > 0 ? static_cast<int>(pdu_type) : -1) + ")",
      Rcpp::_["elapsed_ms"] = NA_REAL
    );
  }

  // The peer may accept the association but not the Verification SOP Class
  std::string status = "SUCCESS";
  std::string message = "C-ECHO succeeded";
  int pc_result = dicomtk::presentation_context_result(assoc_body);
  if (pc_result != 0) {
    status = "PRESENTATION_CONTEXT_REJECTED";
    message = "PACS peer does not accept the Verification SOP Class (result: " +
              std::to_string(pc_result) + ")";
  } else {
    std::vector<uint8_t> echo_rq = dicomtk::build_cecho_pdu();
    send(sock, reinterpret_cast<const char*>(echo_rq.data()), static_cast<int>(echo_rq.size()), 0);
    std::string failure = dicomtk::receive_echo_response(sock);
    if (!failure.empty()) {
      status = "ECHO_FAILED";
      message = failure;
    }
  }

  // Send A-RELEASE-RQ and drain A-RELEASE-RP
  std::vector<uint8_t> rel_rq = dicomtk::build_release_rq_pdu();
  send(sock, reinterpret_cast<const char*>(rel_rq.data()), static_cast<int>(rel_rq.size()), 0);
  uint8_t rel_rp_buf[10];
  recv(sock, reinterpret_cast<char*>(rel_rp_buf), 10, 0);

#ifdef _WIN32
  closesocket(sock);
  WSACleanup();
#else
  close(sock);
#endif

  auto end_time = std::chrono::steady_clock::now();
  double elapsed_ms = std::chrono::duration<double, std::milli>(end_time - start_time).count();

  return Rcpp::List::create(
    Rcpp::_["success"] = status == "SUCCESS",
    Rcpp::_["status"] = status,
    Rcpp::_["message"] = message,
    Rcpp::_["elapsed_ms"] = elapsed_ms
  );
}

// [[Rcpp::export]]
Rcpp::List cpp_dicom_echo_loopback_test(const std::string& called_ae = "ORTHANC",
                                        const std::string& calling_ae = "DICOMTK",
                                        int pc_result = 0,
                                        int echo_status = 0) {
#ifdef _WIN32
  WSADATA wsa;
  WSAStartup(MAKEWORD(2, 2), &wsa);
  SOCKET srv = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
#else
  int srv = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
#endif
  sockaddr_in addr;
  std::memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  addr.sin_port = 0; // Ephemeral port

  if (bind(srv, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0 ||
      listen(srv, 1) != 0) {
#ifdef _WIN32
    closesocket(srv);
    WSACleanup();
#else
    close(srv);
#endif
    return Rcpp::List::create(Rcpp::_["success"] = false, Rcpp::_["status"] = "BIND_FAILED");
  }

#ifdef _WIN32
  int addrlen = sizeof(addr);
#else
  socklen_t addrlen = sizeof(addr);
#endif
  getsockname(srv, reinterpret_cast<sockaddr*>(&addr), &addrlen);
  int bound_port = ntohs(addr.sin_port);

  std::thread scp_thread([srv, pc_result, echo_status]() {
    sockaddr_in cli_addr;
#ifdef _WIN32
    int cli_len = sizeof(cli_addr);
    SOCKET conn = accept(srv, reinterpret_cast<sockaddr*>(&cli_addr), &cli_len);
    if (conn == INVALID_SOCKET) {
      closesocket(srv);
      return;
    }
#else
    socklen_t cli_len = sizeof(cli_addr);
    int conn = accept(srv, reinterpret_cast<sockaddr*>(&cli_addr), &cli_len);
    if (conn < 0) {
      close(srv);
      return;
    }
#ifdef SO_NOSIGPIPE
    int nosig = 1;
    setsockopt(conn, SOL_SOCKET, SO_NOSIGPIPE, &nosig, sizeof(nosig));
#endif
#endif
    int send_flags = 0;
#ifdef MSG_NOSIGNAL
    send_flags = MSG_NOSIGNAL;
#endif
    uint8_t type = 0;
    std::vector<uint8_t> body;
    // 1. Receive A-ASSOCIATE-RQ (0x01) and reply A-ASSOCIATE-AC (0x02)
    if (dicomtk::recv_pdu(conn, type, body) && type == 0x01) {
      std::vector<uint8_t> ac = dicomtk::build_associate_ac_pdu(body, static_cast<uint8_t>(pc_result));
      send(conn, reinterpret_cast<const char*>(ac.data()), static_cast<int>(ac.size()), send_flags);

      // 2. Receive P-DATA-TF C-ECHO-RQ (0x04) and reply C-ECHO-RSP (0x04)
      bool more = dicomtk::recv_pdu(conn, type, body);
      if (more && type == 0x04) {
        std::vector<uint8_t> rsp = dicomtk::build_cecho_pdu(true, static_cast<uint16_t>(echo_status));
        send(conn, reinterpret_cast<const char*>(rsp.data()), static_cast<int>(rsp.size()), send_flags);
        dicomtk::recv_pdu(conn, type, body);
      }

      // 3. Receive A-RELEASE-RQ (0x05) and reply A-RELEASE-RP (0x06)
      uint8_t rel_rp[10] = {0x06, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00};
      send(conn, reinterpret_cast<const char*>(rel_rp), 10, send_flags);
    }
#ifdef _WIN32
    closesocket(conn);
    closesocket(srv);
#else
    close(conn);
    close(srv);
#endif
  });

  Rcpp::List res = cpp_dicom_echo("127.0.0.1", bound_port, called_ae, calling_ae, 3000);
  if (scp_thread.joinable()) {
    scp_thread.join();
  }
#ifdef _WIN32
  WSACleanup();
#endif
  res["port"] = bound_port;
  return res;
}

