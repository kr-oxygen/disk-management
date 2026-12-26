import Foundation

struct DockerImage: Identifiable, Equatable, Sendable {
    let imageID: String
    /// `name:tag`, or nil for an unnamed image.
    let name: String?
    /// Space taken by this image alone. Layers shared with others are not included.
    let uniqueSize: Int64
    let containerCount: Int
    /// DD/MM/YYYY
    let created: String

    /// An image can have several names, and each one is a separate row.
    var id: String { "\(imageID) \(name ?? "")" }

    /// Docker Desktop's own images, including its Kubernetes.
    var isPartOfDocker: Bool {
        guard let name else { return false }
        return name.hasPrefix("registry.k8s.io/") || name.hasPrefix("docker/desktop-")
    }

    var risk: Risk {
        if isPartOfDocker || containerCount > 0 { return .keep }
        return name == nil ? .safe : .review
    }

    /// Why it cannot be deleted. nil means it can.
    var protection: String? {
        if isPartOfDocker { return tr("Needed by Docker Desktop itself", "Нужен самому Docker Desktop") }
        return containerCount > 0 ? tr("Used by a container", "Используется контейнером") : nil
    }
}

struct DockerVolume: Identifiable, Equatable, Sendable {
    let name: String
    let size: Int64
    let isUsed: Bool

    var id: String { name }
}

/// What takes up space inside Docker.
struct DockerReport: Equatable, Sendable {
    /// Largest first.
    let images: [DockerImage]
    let volumes: [DockerVolume]
    /// Without layers shared with images: cleaning the cache would not free those.
    let buildCacheSize: Int64

    var volumesSize: Int64 { volumes.reduce(0) { $0 + $1.size } }

    /// Parses the output of `docker system df -v --format '{{json .}}'`.
    init(json: Data) throws {
        let raw = try JSONDecoder().decode(Raw.self, from: json)
        images = (raw.Images ?? []).map { image in
            let isNamed = image.Repository != "<none>" && image.Tag != "<none>"
            return DockerImage(
                imageID: image.ID, name: isNamed ? "\(image.Repository):\(image.Tag)" : nil,
                uniqueSize: Self.bytes(image.UniqueSize),
                // If the number cannot be parsed, treat the image as in use: that is safer.
                containerCount: Int(image.Containers) ?? 1, created: Self.date(image.CreatedAt))
        }.sorted { $0.uniqueSize > $1.uniqueSize }
        volumes = (raw.Volumes ?? []).map {
            DockerVolume(name: $0.Name, size: Self.bytes($0.Size), isUsed: $0.Links != "0")
        }.sorted { $0.size > $1.size }
        buildCacheSize = (raw.BuildCache ?? [])
            .filter { $0.Shared != "true" && $0.InUse != "true" }
            .reduce(0) { $0 + Self.bytes($1.Size) }
    }

    /// Docker prints sizes as text: “20.75GB”, “36.9kB”, “0B”.
    static func bytes(_ text: String) -> Int64 {
        let number = text.prefix { $0.isNumber || $0 == "." }
        let units: [String: Double] = ["B": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
        let unit = text.dropFirst(number.count).trimmingCharacters(in: .whitespaces).uppercased()
        guard let value = Double(number), let scale = units[unit] else { return 0 }
        return Int64(value * scale)
    }

    /// «2026-11-13 17:55:16 +0200 EET» → «13/11/2026».
    static func date(_ text: String) -> String {
        text.prefix(10).split(separator: "-").reversed().joined(separator: "/")
    }

    /// Field names are as in Docker's response.
    private struct Raw: Decodable {
        struct Image: Decodable {
            let ID, Repository, Tag, UniqueSize, Containers, CreatedAt: String
        }
        struct Volume: Decodable {
            let Name, Size, Links: String
        }
        struct Cache: Decodable {
            let Size, Shared, InUse: String
        }
        let Images: [Image]?
        let Volumes: [Volume]?
        let BuildCache: [Cache]?
    }
}
