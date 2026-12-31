public struct UTType: Hashable, Sendable {
    public init?(filenameExtension: String) {}
    public init(exportedAs: String) {}
    init() {}
    public static let data = UTType(), midi = UTType(), audio = UTType()
}
