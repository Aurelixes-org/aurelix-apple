import Darwin
import Foundation

public struct GeoDataSeedReport: Sendable, Equatable {
    public let seededFiles: [String]
    public let alreadyValidFiles: [String]
    public let missingBundledFiles: [String]

    public init(
        seededFiles: [String] = [],
        alreadyValidFiles: [String] = [],
        missingBundledFiles: [String] = []
    ) {
        self.seededFiles = seededFiles
        self.alreadyValidFiles = alreadyValidFiles
        self.missingBundledFiles = missingBundledFiles
    }
}

/// Ensures official `GeoSite.dat` and `GeoIP.dat` exist and are non-corrupt inside
/// Mihomo's `-d` data directory before the kernel starts, preventing first-launch hangs
/// when `geodata-mode: true` attempts to download them over an unproxied network.
public enum GeoDataSeeder {
    public static let requiredFileNames: [String] = [
        "GeoSite.dat",
        "GeoIP.dat",
    ]

    /// Files smaller than 64 KiB are treated as truncated / corrupt downloads and replaced.
    public static let minimumValidFileSize: Int64 = 64 * 1024

    /// Checks `dataDirectory` for `GeoSite.dat` and `GeoIP.dat`. Any missing file or file
    /// smaller than `minimumValidFileSize` is atomically copied from the bundled resource
    /// directory (or `Bundle.main` / derived app bundle resources).
    @discardableResult
    public static func seedIfNeeded(
        into dataDirectory: URL,
        bundledDirectory: URL? = nil,
        bundle: Bundle = .main,
        derivedFromMihomoBinaryPath: String? = nil
    ) throws -> GeoDataSeedReport {
        let fm = FileManager.default
        try fm.createDirectory(at: dataDirectory, withIntermediateDirectories: true)

        let searchDirectories = resolveSearchDirectories(
            explicitDirectory: bundledDirectory,
            bundle: bundle,
            mihomoBinaryPath: derivedFromMihomoBinaryPath
        )

        var seeded: [String] = []
        var valid: [String] = []
        var missingSources: [String] = []

        for fileName in requiredFileNames {
            let destination = dataDirectory.appendingPathComponent(fileName, isDirectory: false)
            if isValidGeoDataFile(at: destination, fileManager: fm) {
                valid.append(fileName)
                continue
            }

            guard let source = findBundledFile(
                named: fileName,
                in: searchDirectories,
                fileManager: fm
            ) else {
                missingSources.append(fileName)
                continue
            }

            try atomicCopy(from: source, to: destination, fileManager: fm)
            seeded.append(fileName)
        }

        return GeoDataSeedReport(
            seededFiles: seeded,
            alreadyValidFiles: valid,
            missingBundledFiles: missingSources
        )
    }

    public static func isValidGeoDataFile(
        at url: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return false
        }
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.int64Value else {
            return false
        }
        return size >= minimumValidFileSize
    }

    /// Resolves candidate directories that may contain bundled `GeoSite.dat` / `GeoIP.dat`.
    public static func resolveSearchDirectories(
        explicitDirectory: URL? = nil,
        bundle: Bundle = .main,
        mihomoBinaryPath: String? = nil
    ) -> [URL] {
        var dirs: [URL] = []

        if let explicitDirectory {
            dirs.append(explicitDirectory)
        }

        if let resourceURL = bundle.resourceURL {
            dirs.append(resourceURL)
            dirs.append(resourceURL.appendingPathComponent("Geodata", isDirectory: true))
        }

        // Helper daemon runs outside the main app bundle, but receives
        // `<App>.app/Contents/Helpers/mihomo` — derive `<App>.app/Contents/Resources`.
        if let mihomoBinaryPath {
            let binaryURL = URL(fileURLWithPath: mihomoBinaryPath).standardizedFileURL
            let contentsURL = binaryURL.deletingLastPathComponent().deletingLastPathComponent()
            let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
            dirs.append(resourcesURL)
            dirs.append(resourcesURL.appendingPathComponent("Geodata", isDirectory: true))
        }

        // Deduplicate while preserving priority order.
        var seen = Set<String>()
        return dirs.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private static func findBundledFile(
        named fileName: String,
        in directories: [URL],
        fileManager: FileManager
    ) -> URL? {
        for directory in directories {
            let candidate = directory.appendingPathComponent(fileName, isDirectory: false)
            if isValidGeoDataFile(at: candidate, fileManager: fileManager) {
                return candidate
            }
        }
        return nil
    }

    private static func atomicCopy(
        from source: URL,
        to destination: URL,
        fileManager: FileManager
    ) throws {
        let directory = destination.deletingLastPathComponent()
        let tempName = ".\(destination.lastPathComponent).\(UUID().uuidString.lowercased()).tmp"
        let tempURL = directory.appendingPathComponent(tempName, isDirectory: false)

        defer {
            if fileManager.fileExists(atPath: tempURL.path) {
                try? fileManager.removeItem(at: tempURL)
            }
        }

        try fileManager.copyItem(at: source, to: tempURL)

        // POSIX `rename` within the same directory is atomic whether or not `destination` exists.
        if Darwin.rename(tempURL.path, destination.path) != 0 {
            let code = errno
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(code),
                userInfo: [
                    NSLocalizedDescriptionKey: "Atomic rename failed for \(destination.lastPathComponent): \(String(cString: strerror(code)))",
                ]
            )
        }
    }
}
