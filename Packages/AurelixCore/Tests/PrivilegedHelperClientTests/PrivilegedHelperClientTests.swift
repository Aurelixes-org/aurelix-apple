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

        let serverFD = try Self.bindAndListenUDS(at: socketPath)
        defer { close(serverFD) }

        let serverTask = Task.detached {
            for _ in 0..<3 {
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
                    response = HelperIPCResponse(
                        ok: true,
                        helperVersion: HelperConstants.helperVersion,
                        protocolVersion: HelperConstants.protocolVersion,
                        mihomoRunning: false
                    )
                case .startMihomo:
                    response = HelperIPCResponse(
                        ok: true,
                        helperVersion: HelperConstants.helperVersion,
                        protocolVersion: HelperConstants.protocolVersion,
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

        let client = PrivilegedHelperClient(socketPath: socketPath, retryDelaysNanoseconds: [50_000_000])

        let pingResp = try await client.ping()
        XCTAssertTrue(pingResp.ok)
        XCTAssertEqual(pingResp.helperVersion, HelperConstants.helperVersion)
        XCTAssertEqual(pingResp.protocolVersion, HelperConstants.protocolVersion)
        XCTAssertFalse(pingResp.mihomoRunning)

        let compatResp = try await client.checkCompatibility()
        XCTAssertTrue(compatResp.ok)

        let startResp = try await client.startMihomo(
            binaryPath: "/Applications/Aurelix.app/Contents/Helpers/aurelix-core",
            configPath: "/tmp/config.runtime.yaml",
            workingDirectory: "/tmp",
            mihomoSocketPath: "/var/run/aurelix-core.sock"
        )
        XCTAssertTrue(startResp.ok)
        XCTAssertTrue(startResp.mihomoRunning)
        XCTAssertEqual(startResp.mihomoPid, 4242)
        XCTAssertEqual(startResp.mihomoSocketPath, "/var/run/aurelix-core.sock")

        await serverTask.value
    }

    func testLegacyHelperWithoutProtocolVersionThrowsProtocolIncompatible() async throws {
        let socketPath = "/tmp/aurelix-helper-legacy-\(getpid())-\(Int.random(in: 1000...9999)).sock"
        unlink(socketPath)
        defer { unlink(socketPath) }

        let serverFD = try Self.bindAndListenUDS(at: socketPath)
        defer { close(serverFD) }

        let serverTask = Task.detached {
            let clientFD = accept(serverFD, nil, nil)
            guard clientFD >= 0 else { return }
            defer { close(clientFD) }

            var buf = [UInt8](repeating: 0, count: 4096)
            _ = read(clientFD, &buf, buf.count)

            // Exact legacy v1.0.0 JSON format without `protocolVersion` or `errorCode`.
            let legacyJSON = "{\"ok\":true,\"helperVersion\":\"1.0.0\",\"mihomoRunning\":false}\n"
            let data = Data(legacyJSON.utf8)
            _ = data.withUnsafeBytes { write(clientFD, $0.baseAddress!, data.count) }
        }

        let client = PrivilegedHelperClient(socketPath: socketPath, retryDelaysNanoseconds: [])
        do {
            _ = try await client.checkCompatibility()
            XCTFail("Expected protocolIncompatible")
        } catch let error as PrivilegedHelperError {
            XCTAssertEqual(
                error,
                .protocolIncompatible(
                    installedVersion: "1.0.0",
                    expectedVersion: HelperConstants.helperVersion
                )
            )
        }

        await serverTask.value
    }

    func testLegacyBinaryPathRejectionMapsToProtocolIncompatible() async throws {
        let socketPath = "/tmp/aurelix-helper-reject-\(getpid())-\(Int.random(in: 1000...9999)).sock"
        unlink(socketPath)
        defer { unlink(socketPath) }

        let serverFD = try Self.bindAndListenUDS(at: socketPath)
        defer { close(serverFD) }

        let serverTask = Task.detached {
            let clientFD = accept(serverFD, nil, nil)
            guard clientFD >= 0 else { return }
            defer { close(clientFD) }

            var buf = [UInt8](repeating: 0, count: 4096)
            _ = read(clientFD, &buf, buf.count)

            let legacyJSON = "{\"ok\":false,\"helperVersion\":\"1.0.0\",\"mihomoRunning\":false,\"errorMessage\":\"Invalid Mihomo helper binary path.\"}\n"
            let data = Data(legacyJSON.utf8)
            _ = data.withUnsafeBytes { write(clientFD, $0.baseAddress!, data.count) }
        }

        let client = PrivilegedHelperClient(socketPath: socketPath, retryDelaysNanoseconds: [])
        do {
            _ = try await client.startMihomo(
                binaryPath: "/Applications/Aurelix.app/Contents/Helpers/aurelix-core",
                configPath: "/tmp/config.runtime.yaml",
                workingDirectory: "/tmp"
            )
            XCTFail("Expected protocolIncompatible")
        } catch let error as PrivilegedHelperError {
            XCTAssertEqual(
                error,
                .protocolIncompatible(
                    installedVersion: "1.0.0",
                    expectedVersion: HelperConstants.helperVersion
                )
            )
        }

        await serverTask.value
    }

    func testDelayedSocketCreationSucceedsWithBackoffRetry() async throws {
        let socketPath = "/tmp/aurelix-helper-delayed-\(getpid())-\(Int.random(in: 1000...9999)).sock"
        unlink(socketPath)
        defer { unlink(socketPath) }

        let serverTask = Task.detached {
            // Simulate post-reboot LaunchDaemon taking ~200ms before binding & listening.
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard let serverFD = try? Self.bindAndListenUDS(at: socketPath) else { return }
            defer { close(serverFD) }

            let clientFD = accept(serverFD, nil, nil)
            guard clientFD >= 0 else { return }
            defer { close(clientFD) }

            var buf = [UInt8](repeating: 0, count: 4096)
            _ = read(clientFD, &buf, buf.count)

            let response = HelperIPCResponse(
                ok: true,
                helperVersion: HelperConstants.helperVersion,
                protocolVersion: HelperConstants.protocolVersion,
                mihomoRunning: false
            )
            var out = (try? JSONEncoder().encode(response)) ?? Data()
            out.append(0x0A)
            _ = out.withUnsafeBytes { write(clientFD, $0.baseAddress!, out.count) }
        }

        let client = PrivilegedHelperClient(
            socketPath: socketPath,
            retryDelaysNanoseconds: [100_000_000, 150_000_000, 250_000_000]
        )
        let response = try await client.checkCompatibility()
        XCTAssertTrue(response.ok)
        XCTAssertEqual(response.protocolVersion, HelperConstants.protocolVersion)

        await serverTask.value
    }

    func testMissingSocketThrowsSocketNotFound() async {
        let client = PrivilegedHelperClient(
            socketPath: "/tmp/aurelix-nonexistent-\(UUID().uuidString).sock",
            retryDelaysNanoseconds: [20_000_000]
        )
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

    private static func bindAndListenUDS(at path: String) throws -> Int32 {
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
