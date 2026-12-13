import CryptoKit
import Darwin
import Foundation

let width = 5120
let height = 2880
let strideBytes = width * 4
let frameBytes = height * strideBytes
enum Fault: String, Error, LocalizedError {
  case bridge =
    "Connect the Macs with Thunderbolt and wait for Thunderbolt Bridge to get an IPv4 address."
  case expired =
    "Could not connect. Check Local Network access on both Macs and try again."
  case closed = "The other Mac disconnected or stopped responding."
  case invalid = "The received data failed validation. Start a new session."
  case busy = "Another session is already listening."
  var errorDescription: String? { rawValue }
}

func randomData(_ count: Int) -> Data {
  var data = Data(count: count)
  data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, count) }
  return data
}

func bridgeAddress() throws -> String {
  var start: UnsafeMutablePointer<ifaddrs>?
  guard getifaddrs(&start) == 0 else { throw Fault.bridge }
  defer { freeifaddrs(start) }
  var cur = start
  while let p = cur {
    let entry = p.pointee
    cur = entry.ifa_next
    if String(cString: entry.ifa_name) == "bridge0", let a = entry.ifa_addr,
      a.pointee.sa_family == AF_INET
    {
      var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
      if getnameinfo(
        a, socklen_t(a.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0
      {
        return String(cString: buf)
      }
    }
  }
  throw Fault.bridge
}

func address(_ ip: String, _ port: UInt16) throws -> sockaddr_in {
  var a = sockaddr_in()
  a.sin_len = 16
  a.sin_family = UInt8(AF_INET)
  a.sin_port = port.bigEndian
  guard inet_pton(AF_INET, ip, &a.sin_addr) == 1 else { throw Fault.invalid }
  return a
}

final class Wire {
  let fd: Int32
  init(fd: Int32) { self.fd = fd }
  deinit { close(fd) }
  func stop() { shutdown(fd, SHUT_RDWR) }
  static func connect(_ ip: String, listen: Bool) throws -> Wire {
    let localIP = try bridgeAddress()
    let sock = socket(AF_INET, SOCK_STREAM, 0)
    guard sock >= 0 else { throw Fault.bridge }
    var owns = true
    defer { if owns { close(sock) } }
    var index = if_nametoindex("bridge0")
    var yes: Int32 = 1
    guard index != 0, setsockopt(sock, IPPROTO_IP, IP_BOUND_IF, &index, 4) == 0 else {
      throw Fault.bridge
    }
    setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, 4)
    var local = try address(localIP, listen ? 49379 : 0)
    let b = withUnsafePointer(to: &local) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(sock, $0, 16) }
    }
    guard b == 0 else { throw Fault.busy }
    if listen {
      guard Darwin.listen(sock, 2) == 0, fcntl(sock, F_SETFL, O_NONBLOCK) == 0 else {
        throw Fault.busy
      }
      owns = false
      return Wire(fd: sock)
    }
    var peer = try address(ip, 49379)
    var seconds: UInt32 = 8
    setsockopt(sock, IPPROTO_TCP, TCP_CONNECTIONTIMEOUT, &seconds, 4)
    let result = withUnsafePointer(to: &peer) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(sock, $0, 16) }
    }
    guard result == 0 else { throw Fault.expired }
    owns = false
    return Wire.configured(sock)
  }
  func incoming() -> (Wire, String)? {
    var a = sockaddr_in()
    var length: socklen_t = 16
    let client = withUnsafeMutablePointer(to: &a) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) { accept(fd, $0, &length) }
    }
    guard client >= 0 else { return nil }
    guard fcntl(client, F_SETFL, 0) == 0 else {
      close(client)
      return nil
    }
    var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
    guard inet_ntop(AF_INET, &a.sin_addr, &buf, socklen_t(buf.count)) != nil else {
      close(client)
      return nil
    }
    return (Wire.configured(client), String(cString: buf))
  }
  static func configured(_ client: Int32) -> Wire {
    var yes: Int32 = 1
    setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4)
    setsockopt(client, IPPROTO_TCP, TCP_NODELAY, &yes, 4)
    setsockopt(client, SOL_SOCKET, SO_KEEPALIVE, &yes, 4)
    var idle: Int32 = 10
    setsockopt(client, IPPROTO_TCP, TCP_KEEPALIVE, &idle, 4)
    var timeout = timeval(tv_sec: 8, tv_usec: 0)
    setsockopt(
      client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
    let wire = Wire(fd: client)
    wire.readTimeout(10)
    return wire
  }
  func readTimeout(_ seconds: Int) {
    var t = timeval(tv_sec: seconds, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout.size(ofValue: t)))
  }
  func send(_ data: Data) throws {
    try data.withUnsafeBytes { bytes in
      var i = 0
      while i < bytes.count {
        let n = write(fd, bytes.baseAddress! + i, bytes.count - i)
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else { throw Fault.closed }
        i += n
      }
    }
  }
  func readExactly(_ count: Int) throws -> Data {
    var data = Data(count: count)
    try data.withUnsafeMutableBytes { bytes in
      var i = 0
      while i < count {
        let n = read(fd, bytes.baseAddress! + i, count - i)
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else { throw Fault.closed }
        i += n
      }
    }
    return data
  }
}

// One ordered writer and one reader. Separate keys and counters for each direction.
final class Session {
  let wire: Wire
  let tx: SymmetricKey, rx: SymmetricKey
  private var sent: UInt64 = 0, received: UInt64 = 0
  let code: String
  init(_ wire: Wire, identity: Curve25519.KeyAgreement.PrivateKey, peer: Data, host: Bool) throws {
    self.wire = wire
    let other = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer)
    let shared = try identity.sharedSecretFromKeyAgreement(with: other)
    let local = identity.publicKey.rawRepresentation
    // Commit before revealing randomness so neither endpoint can choose the
    // comparison code after seeing the other endpoint's challenge.
    let mine = randomData(32)
    try wire.send(Data(SHA256.hash(data: local + mine)))
    let commitment = try wire.readExactly(32)
    try wire.send(mine)
    let theirs = try wire.readExactly(32)
    guard Data(SHA256.hash(data: peer + theirs)) == commitment else { throw Fault.invalid }
    var context = Data("DSS2".utf8)
    context.append(host ? local + peer : peer + local)
    context.append(host ? mine + theirs : theirs + mine)
    func derive(_ role: String) -> SymmetricKey {
      shared.hkdfDerivedSymmetricKey(
        using: SHA256.self, salt: context, sharedInfo: Data(role.utf8), outputByteCount: 32)
    }
    let number =
      derive("compare").withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).bigEndian) }
      % 1_000_000
    code = String(format: "%06d", number)
    tx = derive(host ? "display" : "input")
    rx = derive(host ? "input" : "display")
    try send(Data("ready".utf8))
    guard try receive(limit: 5) == Data("ready".utf8) else { throw Fault.invalid }
    wire.readTimeout(0)
  }
  private func counter(_ value: UInt64) -> Data {
    withUnsafeBytes(of: value.bigEndian) { Data($0) }
  }
  func send(_ plain: Data) throws {
    let box = try AES.GCM.seal(plain, using: tx, authenticating: counter(sent))
    guard let data = box.combined else { throw Fault.invalid }
    let header = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) }
    try wire.send(header)
    try wire.send(data)
    sent += 1
  }
  func receive(limit: Int) throws -> Data {
    let length = try wire.readExactly(4).withUnsafeBytes {
      Int($0.loadUnaligned(as: UInt32.self).bigEndian)
    }
    guard length >= 28, length <= limit + 28 else { throw Fault.invalid }
    let box = try AES.GCM.SealedBox(combined: wire.readExactly(length))
    let data = try AES.GCM.open(box, using: rx, authenticating: counter(received))
    received += 1
    return data
  }
}
