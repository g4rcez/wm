/// What `wm notify` shows, and where.
public struct NotifyRequest: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        /// The message of wm on the screen.
        case wm
        /// A notification of macOS, which stays in Notification Center.
        case native
    }

    public var type = Kind.wm
    public var text = ""
    public var seconds = 2.0
}

public struct NotifyError: Error, Equatable, CustomStringConvertible {
    public let description: String
}

/// The words after `notify`: `[--type|-t wm|native] [--seconds=n] <text>`.
public func parseNotify(_ words: [String]) throws(NotifyError) -> NotifyRequest {
    var request = NotifyRequest()
    var seconds: Double?
    var text: [String] = []
    var rest = words[...]
    while let word = rest.popFirst() {
        if word == "-t" || word == "--type" || word.hasPrefix("--type=") {
            let name = word.hasPrefix("--type=") ? String(word.dropFirst(7)) : rest.popFirst() ?? ""
            guard let type = NotifyRequest.Kind(rawValue: name) else { throw NotifyError(description: "\(word.prefix(6)) needs wm or native") }
            request.type = type
        } else if word.hasPrefix("--seconds=") {
            guard let value = Double(word.dropFirst(10)), value.isFinite, value > 0 else { throw NotifyError(description: "--seconds needs a positive number") }
            seconds = min(value, 60)
        } else if word.hasPrefix("--") {
            throw NotifyError(description: "unknown option \(word)")
        } else {
            text.append(word)
        }
    }
    guard !text.isEmpty else { throw NotifyError(description: "notify needs a text") }
    if let seconds {
        guard request.type == .wm else { throw NotifyError(description: "--seconds is only for --type=wm: macOS decides how long its notification stays") }
        request.seconds = seconds
    }
    request.text = text.joined(separator: " ")
    return request
}
