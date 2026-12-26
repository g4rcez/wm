/// `window layer`: a floating window with a layer stays above every window without one. Layer 0 is the front, and a higher
/// number is further back.
public enum WindowLayer {
    public static let range = 0...Int(Int32.max)
    /// The panels of wm (the palette, the switcher ...) are above every layer. macOS keeps its password and lock screens at 200 and more.
    public static let panelLevel = 99

    /// The level of the macOS Space of each layer in use: a higher level is further to the front, and 0 is where all other windows are.
    public static func levels(of layers: Set<Int>) -> [Int: Int] {
        let backToFront = layers.sorted(by: >)
        return Dictionary(uniqueKeysWithValues: backToFront.enumerated().map { ($0.element, min($0.offset + 1, panelLevel - 1)) })
    }
}
