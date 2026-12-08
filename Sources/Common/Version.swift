import Foundation

public let wmVersion = "1.2.3"

/// The commit that an app was built from, as `build-app.sh` writes it to the `WMCommit` key of its Info.plist: the short hash of
/// `HEAD`, with `-dirty` when the build had changes that were not committed. `nil` for a build without a git checkout, and for
/// anything else in the key: only a hash is printed.
public func buildCommit(infoPlist: URL) -> String? {
    guard let value = NSDictionary(contentsOf: infoPlist)?["WMCommit"] as? String,
          value.range(of: #"^[0-9a-f]{7,40}(-dirty)?$"#, options: .regularExpression) != nil else { return nil }
    return value
}

/// What `wm version` prints. The commit makes an installed wm checkable against the tag of its release (`git rev-parse v1.2.2`
/// starts with it).
public func versionLine(commit: String?) -> String {
    guard let commit else { return "wm \(wmVersion)" }
    return "wm \(wmVersion) (commit \(commit))"
}
