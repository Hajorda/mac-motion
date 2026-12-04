/// Compares release version numbers such as "v0.3" and "0.2.1".
public enum Release {
    /// False when either side is not a plain dotted number, so odd tags never nag anyone.
    public static func isNewer(_ tag: String, than current: String) -> Bool {
        guard let new = numbers(tag), let old = numbers(current) else { return false }
        for i in 0..<max(new.count, old.count) {
            let a = i < new.count ? new[i] : 0, b = i < old.count ? old[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int]? {
        let text = version.hasPrefix("v") ? version.dropFirst() : Substring(version)
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(nil) ? nil : parts.compactMap { $0 }
    }
}
