import Foundation

public enum CatalogLoaderError: Error, LocalizedError {
    case catalogNotFound
    case invalidManifest(String)

    public var errorDescription: String? {
        switch self {
        case .catalogNotFound:
            return "Could not locate catalog.json in the app bundle or shared directory."
        case .invalidManifest(let detail):
            return "Invalid catalog manifest: \(detail)"
        }
    }
}

public enum CatalogLoader {
    public static func loadBundledCatalog() throws -> CatalogManifest {
        let candidateURLs: [URL?] = [
            Bundle.module.url(forResource: "catalog", withExtension: "json"),
            Bundle.main.url(forResource: "catalog", withExtension: "json"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("shared/catalog.json")
        ]

        for maybeURL in candidateURLs {
            if let url = maybeURL, FileManager.default.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                return try decode(data: data)
            }
        }
        throw CatalogLoaderError.catalogNotFound
    }

    public static func decode(data: Data) throws -> CatalogManifest {
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(CatalogManifest.self, from: data)
        } catch {
            throw CatalogLoaderError.invalidManifest(error.localizedDescription)
        }
    }
}
