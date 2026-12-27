public struct GeneralPreferences: Codable, Equatable, Sendable {
    public enum Appearance: String, Codable, CaseIterable, Sendable {
        case system, light, dark
    }

    public var appearance: Appearance = .system
    public var openAtLaunch = true
    public var lowPower = true

    public init() {}

    public func shouldOpenSettings(layout: Config) -> Bool {
        openAtLaunch || layout.barModuleCount == 0
    }
}
