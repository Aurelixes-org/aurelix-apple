import AurelixShared
import Foundation

var socketPath = AppPaths.default.helperSocketPath
let args = CommandLine.arguments
if let idx = args.firstIndex(of: "--socket"), idx + 1 < args.count {
    socketPath = args[idx + 1]
}

do {
    let server = HelperDaemonServer(socketPath: socketPath)
    try server.run()
} catch {
    fputs("aurelix-helper fatal error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
