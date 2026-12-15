import Foundation

public enum ConfigCodec {
    public static let currentVersion = 1

    public enum CodecError: Error, LocalizedError {
        case newerVersion(Int)
        public var errorDescription: String? {
            switch self {
            case let .newerVersion(v):
                return "This settings file was written by a newer EditMouse (schema \(v)). Update the app to load it."
            }
        }
    }

    public static func encode(_ config: AppConfig) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var copy = config
        copy.schemaVersion = currentVersion
        return try encoder.encode(copy)
    }

    public static func decode(_ data: Data) throws -> AppConfig {
        var config = try JSONDecoder().decode(AppConfig.self, from: data)
        if config.schemaVersion > currentVersion {
            throw CodecError.newerVersion(config.schemaVersion)
        }
        // Migrations from older schema versions go here.
        config.schemaVersion = currentVersion
        config.normalize()
        return config
    }
}
