import AurelixShared
import Darwin
import Foundation
import PrivilegedHelperClient
import XCTest

final class PrivilegedHelperClientTests: XCTestCase {
    func testPingAndStartMihomoOverRealUDS() async throws {
        let socketPath = "/tmp/aurelix-helper-test-\(getpid())-\(Int.random(in: 1000...9999)).sock"
        unlink(socketPath)
        defer { unlink(socketPath) }

        let serverFD = try bindAndListenUDS(at: socketPath)
        defer { close(serverFD) }

        let serverTask = Task.detached {
            for _ in 0..<2 {
                let clientFD = accept(serverFD, nil, nil)
                guard clientFD >= 0 else { break }
                defer { close(clientFD) }

                var buf = [UInt8](repeating: 0, count: 4096)
                let n = read(clientFD, &buf, buf.count)
                guard n > 0 else { continue }
                let raw = Data(buf[0..<n])
                let trimmed = raw.firstIndex(of: 0x0A).map { Data(raw[..<$0]) } ?? raw

                let request = try? JSONDecoder().decode(HelperIPCRequest.self, from: trimmed)
                let response: HelperIPCResponse
                switch request?.command {
                case .ping:
                    response = HelperIPCResponse(ok: true, helperVersion: "1.0.0", mihomoRunning: false)
                case .startMihomo:
                    response = HelperIPCResponse(
                        ok: true,
                        helperVersion: "1.0.0",
                        mihomoRunning: true,
                        mihomoPid: 4242,
                        mihomoSocketPath: request?.mihomoSocketPath
                    )
                default:
                    response = HelperIPCResponse(ok: false, errorMessage: "Unexpected command")
                }

                var out = (try? JSONEncoder().encode(response)) ?? Data()
                out.append(0x0A)
                _ = out.withUnsafeBytes { write(clientFD, $0.baseAddress!, out.count) }
            }
        }

        let client = PrivilegedHelperClient(socketPath: socketPath)

        let pingResp = try await client.ping()
        XCTAssertTrue(pingResp.ok)
        XCTAssertEqual(pingResp.helperVersion, "1.0.0")
        XCTAssertFalse(pingResp.mihomoRunning)

        let startResp = try await client.startMihomo(
            binaryPath: "/Applications/Aurelix.app/Contents/Helpers/aurelix-core",
            configPath: "/tmp/config.runtime.yaml",
            workingDirectory: "/tmp",
            mihomoSocketPath: "/var/run/aurelix-mihomo.sock"
        )
        XCTAssertTrue(startResp.ok)
        XCTAssertTrue(startResp.mihomoRunning)
        XCTAssertEqual(startResp.mihomoPid, 4242)
        XCTAssertEqual(startResp.mihomoSocketPath, "/var/run/aurelix-mihomo.sock")

        await serverTask.value
    }

    func testMissingSocketThrowsSocketNotFound() async {
        let client = PrivilegedHelperClient(socketPath: "/tmp/aurelix-nonexistent-\(UUID().uuidString).sock")
        do {
            _ = try await client.ping()
            XCTFail("Expected socketNotFound")
        } catch let error as PrivilegedHelperError {
            if case .socketNotFound = error {
                // Expected
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    private func bindAndListenUDS(at path: String) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard rc == 0, listen(fd, 4) == 0 else {
            let err = errno
            close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }
        return fd
    }
}
