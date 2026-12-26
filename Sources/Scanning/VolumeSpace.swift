import Foundation

enum VolumeSpace {
    /// How much space is used on a volume according to the system. Standard APIs give one figure for all volumes
    /// on the disk, and we need a single one, so we ask through `getattrlist`.
    static func used(at url: URL) -> Int64? {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_SPACEUSED)

        // The answer: 4 bytes of length, then 8 bytes of size.
        let sizeOffset = MemoryLayout<UInt32>.size
        var answer = [UInt8](repeating: 0, count: sizeOffset + MemoryLayout<Int64>.size)
        guard getattrlist(url.path, &request, &answer, answer.count, 0) == 0 else { return nil }
        return answer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: sizeOffset, as: Int64.self) }
    }
}
