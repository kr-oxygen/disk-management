import Foundation

extension Int64 {
    /// Size in decimal units, as in Finder: “51.4 GB”.
    var formattedSize: String {
        formatted(.byteCount(style: .file).locale(Language.current.locale))
    }
}
