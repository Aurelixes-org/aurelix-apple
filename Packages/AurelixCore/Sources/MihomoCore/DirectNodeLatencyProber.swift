import Darwin
import Foundation
import SystemConfiguration

/// Measures true local-to-node physical 1-RTT using kernel-level POSIX sockets bound directly
/// to the active physical NIC (`IP_BOUND_IF`, e.g. `en0`), guaranteeing 100% bypass of
/// macOS System Proxy (`lo0`) and any active TUN virtual interfaces (`utun*`):
/// - TCP protocols (VLESS / VMess / Trojan / SS): non-blocking TCP `connect()` + `poll()`.
/// - QUIC/UDP protocols (Hysteria2 / TUIC): RFC 9000 QUIC Version Negotiation UDP probe + `poll()`,
///   with direct TCP fallback on the same endpoint.
public enum DirectNodeLatencyProber {
    private static let probeQueue = DispatchQueue(
        label: "link.aurelixes.macos.posix-latency-probe",
        qos: .userInitiated,
        attributes: .concurrent
    )

    /// Probes a single parsed proxy endpoint directly over the physical network interface
    /// and returns RTT in milliseconds (`0` on timeout/failure).
    public static func probe(
        endpoint: MihomoYAMLProxyParser.ParsedProxyEndpoint,
        timeoutMs: Int = 3000
    ) async -> Int {
        let physicalIfIndex = activePhysicalIPv4InterfaceIndex()
        guard let targetIP = await resolveRealIP(
            for: endpoint.server,
            physicalIfIndex: physicalIfIndex,
            timeoutMs: min(timeoutMs, 1500)
        ) else {
            return 0
        }

        if endpoint.isQUICBased {
            let quicRTT = await probeQUICUDP(
                host: targetIP,
                port: endpoint.port,
                timeoutMs: timeoutMs,
                boundInterfaceIndex: physicalIfIndex
            )
            if quicRTT > 0 {
                return quicRTT
            }
            // Graceful fallback if a QUIC server drops Version Negotiation datagrams
            return await probeTCP(
                host: targetIP,
                port: endpoint.port,
                timeoutMs: min(timeoutMs, 2000),
                boundInterfaceIndex: physicalIfIndex
            )
        }

        return await probeTCP(
            host: targetIP,
            port: endpoint.port,
            timeoutMs: timeoutMs,
            boundInterfaceIndex: physicalIfIndex
        )
    }

    /// Direct POSIX TCP 3-way handshake RTT to an IPv4 address (returns `0` on failure/timeout).
    public static func probeTCP(
        host: String,
        port: UInt16,
        timeoutMs: Int = 3000,
        boundInterfaceIndex: UInt32? = nil
    ) async -> Int {
        await withCheckedContinuation { continuation in
            probeQueue.async {
                let ip = isIPv4Literal(host) ? host : (resolveViaSystemDNS(host: host) ?? host)
                let bindIdx: UInt32? = isLoopbackHost(ip) ? nil : (boundInterfaceIndex ?? activePhysicalIPv4InterfaceIndex())
                let rtt = performBlockingTCPProbe(ipv4: ip, port: port, timeoutMs: timeoutMs, boundInterfaceIndex: bindIdx)
                continuation.resume(returning: rtt)
            }
        }
    }

    /// Direct POSIX UDP 1-RTT QUIC Version Negotiation probe to an IPv4 address (returns `0` on failure/timeout).
    public static func probeQUICUDP(
        host: String,
        port: UInt16,
        timeoutMs: Int = 3000,
        boundInterfaceIndex: UInt32? = nil
    ) async -> Int {
        await withCheckedContinuation { continuation in
            probeQueue.async {
                let ip = isIPv4Literal(host) ? host : (resolveViaSystemDNS(host: host) ?? host)
                let bindIdx: UInt32? = isLoopbackHost(ip) ? nil : (boundInterfaceIndex ?? activePhysicalIPv4InterfaceIndex())
                let rtt = performBlockingQUICUDPProbe(ipv4: ip, port: port, timeoutMs: timeoutMs, boundInterfaceIndex: bindIdx)
                continuation.resume(returning: rtt)
            }
        }
    }

    // MARK: - Physical Interface Discovery

    /// Finds the interface index (`if_nametoindex`) of the active physical IPv4 interface (e.g. `en0`),
    /// explicitly excluding loopback (`lo*`), TUN (`utun*`), and link-local virtual interfaces.
    public static func activePhysicalIPv4InterfaceIndex() -> UInt32? {
        // 1. Check SystemConfiguration primary IPv4 interface first
        if let store = SCDynamicStoreCreate(nil, "link.aurelixes.macos.probe" as CFString, nil, nil),
           let ipv4 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
           let primaryIf = ipv4["PrimaryInterface"] as? String,
           isPhysicalInterfaceName(primaryIf) {
            let idx = if_nametoindex(primaryIf)
            if idx > 0 {
                return idx
            }
        }

        // 2. If TUN hijacked PrimaryInterface (e.g., utun6), scan active UP+RUNNING IPv4 `en*` interfaces
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
            return nil
        }
        defer { freeifaddrs(first) }

        var candidates: [(name: String, index: UInt32)] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor?.pointee {
            defer { cursor = ifa.ifa_next }

            let flags = Int32(ifa.ifa_flags)
            let isUpAndRunning = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            let isPointToPoint = (flags & IFF_POINTOPOINT) != 0
            guard isUpAndRunning, !isLoopback, !isPointToPoint else { continue }
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(decoding: Data(bytes: ifa.ifa_name, count: strlen(ifa.ifa_name)), as: UTF8.self)
            guard isPhysicalInterfaceName(name) else { continue }

            var sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            var buf = [UInt8](repeating: 0, count: Int(INET_ADDRSTRLEN))
            let ok = buf.withUnsafeMutableBufferPointer { ptr -> Bool in
                guard let base = ptr.baseAddress else { return false }
                return base.withMemoryRebound(to: CChar.self, capacity: ptr.count) { cPtr in
                    inet_ntop(AF_INET, &sin, cPtr, socklen_t(INET_ADDRSTRLEN)) != nil
                }
            }
            guard ok else { continue }
            let ip = decodeCString(buf)
            // Skip link-local 169.254.x.x and Fake-IP 198.18.x.x
            if ip.hasPrefix("169.254.") || isFakeIP(ip) { continue }

            let idx = if_nametoindex(name)
            if idx > 0 {
                candidates.append((name: name, index: idx))
            }
        }

        // Prefer en0 (primary Wi-Fi/Ethernet), then lowest en* number
        candidates.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return candidates.first?.index
    }

    private static func isPhysicalInterfaceName(_ name: String) -> Bool {
        name.hasPrefix("en") && !name.hasPrefix("en_fake")
    }

    // MARK: - POSIX TCP & QUIC-UDP Probes

    private static func performBlockingTCPProbe(
        ipv4: String,
        port: UInt16,
        timeoutMs: Int,
        boundInterfaceIndex: UInt32?
    ) -> Int {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ipv4, &addr.sin_addr) == 1 else { return 0 }

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return 0 }
        defer { close(fd) }

        if var ifIdx = boundInterfaceIndex, ifIdx > 0 {
            _ = setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &ifIdx, socklen_t(MemoryLayout<UInt32>.size))
        }

        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        // Set non-blocking for precise connect timeout via poll()
        let flags = fcntl(fd, F_GETFL, 0)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return 0 }

        let startNs = DispatchTime.now().uptimeNanoseconds
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if rc == 0 {
            let elapsed = Int((DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000)
            return max(1, elapsed)
        }

        guard errno == EINPROGRESS else { return 0 }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pollRes = poll(&pfd, 1, Int32(max(300, timeoutMs)))
        guard pollRes > 0 else { return 0 }

        var soError: Int32 = 0
        var soLen = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &soLen) == 0, soError == 0 else {
            return 0
        }

        let elapsed = Int((DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000)
        return max(1, elapsed)
    }

    private static func performBlockingQUICUDPProbe(
        ipv4: String,
        port: UInt16,
        timeoutMs: Int,
        boundInterfaceIndex: UInt32?
    ) -> Int {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ipv4, &addr.sin_addr) == 1 else { return 0 }

        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return 0 }
        defer { close(fd) }

        if var ifIdx = boundInterfaceIndex, ifIdx > 0 {
            _ = setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &ifIdx, socklen_t(MemoryLayout<UInt32>.size))
        }

        let connectRC = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connectRC == 0 else { return 0 }

        let packet = makeQUICVersionNegotiationProbePacket()
        let startNs = DispatchTime.now().uptimeNanoseconds
        let sent = packet.withUnsafeBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return send(fd, base, packet.count, 0)
        }
        guard sent == packet.count else { return 0 }

        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let pollRes = poll(&pfd, 1, Int32(max(300, timeoutMs)))
        guard pollRes > 0, (pfd.revents & Int16(POLLIN)) != 0 else { return 0 }

        var recvBuf = [UInt8](repeating: 0, count: 2048)
        let received = recv(fd, &recvBuf, recvBuf.count, 0)
        guard received > 0 else { return 0 }

        let elapsed = Int((DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000)
        return max(1, elapsed)
    }

    // MARK: - Direct Physical DNS Resolution (Fake-IP Safe)

    static func resolveRealIP(
        for host: String,
        physicalIfIndex: UInt32?,
        timeoutMs: Int = 1500
    ) async -> String? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if isIPv4Literal(trimmed) || isLoopbackHost(trimmed) {
            return trimmed
        }

        return await withCheckedContinuation { continuation in
            probeQueue.async {
                // 1. Prefer direct physical-NIC UDP DNS query so TUN Fake-IP (198.18.x.x) can never poison resolution
                if let ip = queryDirectDNSARecord(
                    domain: trimmed,
                    dnsServer: "223.5.5.5",
                    boundInterfaceIndex: physicalIfIndex,
                    timeoutMs: timeoutMs
                ) {
                    continuation.resume(returning: ip)
                    return
                }
                if let ip = queryDirectDNSARecord(
                    domain: trimmed,
                    dnsServer: "119.29.29.29",
                    boundInterfaceIndex: physicalIfIndex,
                    timeoutMs: timeoutMs
                ) {
                    continuation.resume(returning: ip)
                    return
                }
                // 2. Fallback to system resolver (filtering out 198.18.0.0/15 Fake-IP)
                continuation.resume(returning: resolveViaSystemDNS(host: trimmed))
            }
        }
    }

    private static func queryDirectDNSARecord(
        domain: String,
        dnsServer: String,
        boundInterfaceIndex: UInt32?,
        timeoutMs: Int
    ) -> String? {
        guard let queryPacket = makeDNSAQueryPacket(domain: domain) else { return nil }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(53).bigEndian
        guard inet_pton(AF_INET, dnsServer, &addr.sin_addr) == 1 else { return nil }

        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        if var ifIdx = boundInterfaceIndex, ifIdx > 0 {
            _ = setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &ifIdx, socklen_t(MemoryLayout<UInt32>.size))
        }

        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0 else { return nil }

        let sent = queryPacket.withUnsafeBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return send(fd, base, queryPacket.count, 0)
        }
        guard sent == queryPacket.count else { return nil }

        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard poll(&pfd, 1, Int32(max(300, timeoutMs))) > 0, (pfd.revents & Int16(POLLIN)) != 0 else {
            return nil
        }

        var recvBuf = [UInt8](repeating: 0, count: 1024)
        let n = recv(fd, &recvBuf, recvBuf.count, 0)
        guard n >= 12 else { return nil }

        return parseFirstARecord(from: Data(recvBuf.prefix(n)))
    }

    private static func resolveViaSystemDNS(host: String) -> String? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM

        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else {
            return nil
        }
        defer { freeaddrinfo(first) }

        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let info = cursor {
            if info.pointee.ai_family == AF_INET, let sa = info.pointee.ai_addr {
                var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                var buf = [UInt8](repeating: 0, count: Int(INET_ADDRSTRLEN))
                let ok = buf.withUnsafeMutableBufferPointer { ptr -> Bool in
                    guard let base = ptr.baseAddress else { return false }
                    return base.withMemoryRebound(to: CChar.self, capacity: ptr.count) { cPtr in
                        inet_ntop(AF_INET, &addr, cPtr, socklen_t(INET_ADDRSTRLEN)) != nil
                    }
                }
                if ok {
                    let ip = decodeCString(buf)
                    if !isFakeIP(ip) {
                        return ip
                    }
                }
            }
            cursor = info.pointee.ai_next
        }
        return nil
    }

    // MARK: - Helpers

    private static func isLoopbackHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        return lower == "127.0.0.1" || lower == "::1" || lower == "localhost"
    }

    private static func isIPv4Literal(_ host: String) -> Bool {
        var sin4 = in_addr()
        return inet_pton(AF_INET, host, &sin4) == 1
    }

    private static func isFakeIP(_ ipv4: String) -> Bool {
        ipv4.hasPrefix("198.18.") || ipv4.hasPrefix("198.19.")
    }

    private static func decodeCString(_ buffer: [UInt8]) -> String {
        if let zeroIdx = buffer.firstIndex(of: 0) {
            return String(decoding: buffer[..<zeroIdx], as: UTF8.self)
        }
        return String(decoding: buffer, as: UTF8.self)
    }

    private static func makeDNSAQueryPacket(domain: String) -> Data? {
        var bytes: [UInt8] = [
            UInt8.random(in: 0...255), UInt8.random(in: 0...255),
            0x01, 0x00,
            0x00, 0x01,
            0x00, 0x00,
            0x00, 0x00,
            0x00, 0x00,
        ]
        for label in domain.split(separator: ".") {
            let utf8 = Array(label.utf8)
            guard !utf8.isEmpty, utf8.count <= 63 else { return nil }
            bytes.append(UInt8(utf8.count))
            bytes.append(contentsOf: utf8)
        }
        bytes.append(0x00)
        bytes.append(contentsOf: [0x00, 0x01]) // A
        bytes.append(contentsOf: [0x00, 0x01]) // IN
        return Data(bytes)
    }

    private static func parseFirstARecord(from data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else { return nil }
        let qdCount = Int(bytes[4]) << 8 | Int(bytes[5])
        let anCount = Int(bytes[6]) << 8 | Int(bytes[7])
        guard anCount > 0 else { return nil }

        var offset = 12
        func skipName() -> Bool {
            var jumps = 0
            while offset < bytes.count && jumps < 32 {
                let len = bytes[offset]
                if len == 0 {
                    offset += 1
                    return true
                }
                if (len & 0xC0) == 0xC0 {
                    offset += 2
                    return offset <= bytes.count
                }
                offset += 1 + Int(len)
                jumps += 1
            }
            return false
        }

        for _ in 0..<qdCount {
            guard skipName(), offset + 4 <= bytes.count else { return nil }
            offset += 4
        }

        for _ in 0..<anCount {
            guard skipName(), offset + 10 <= bytes.count else { return nil }
            let type = Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
            let rdLength = Int(bytes[offset + 8]) << 8 | Int(bytes[offset + 9])
            offset += 10
            guard offset + rdLength <= bytes.count else { return nil }
            if type == 1 && rdLength == 4 {
                let ip = "\(bytes[offset]).\(bytes[offset + 1]).\(bytes[offset + 2]).\(bytes[offset + 3])"
                if !isFakeIP(ip) {
                    return ip
                }
            }
            offset += rdLength
        }
        return nil
    }

    /// Builds a 1200-byte RFC 9000 QUIC Long Header packet with a reserved GREASE version (`0x0A0A0A0A`)
    /// to elicit an immediate 1-RTT Version Negotiation response from any QUIC/Hysteria2 listener.
    static func makeQUICVersionNegotiationProbePacket() -> Data {
        var bytes = [UInt8](repeating: 0, count: 1200)
        bytes[0] = 0xC0
        bytes[1] = 0x0A
        bytes[2] = 0x0A
        bytes[3] = 0x0A
        bytes[4] = 0x0A
        bytes[5] = 8
        for i in 0..<8 {
            bytes[6 + i] = UInt8.random(in: 1...254)
        }
        bytes[14] = 8
        for i in 0..<8 {
            bytes[15 + i] = UInt8.random(in: 1...254)
        }
        return Data(bytes)
    }
}
