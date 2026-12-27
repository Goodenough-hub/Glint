import Foundation

public enum ModuleID: String, CaseIterable, Codable, Sendable {
    case shot, cpu, mem, ssd, net

    public var title: String {
        switch self {
        case .shot: return "截图"
        case .cpu: return "CPU"
        case .mem: return "内存"
        case .ssd: return "SSD"
        case .net: return "网络"
        }
    }

    public var pageTitle: String {
        switch self {
        case .shot: return "截图与贴图"
        case .cpu: return "CPU"
        case .mem: return "内存"
        case .ssd: return "SSD"
        case .net: return "网络"
        }
    }
}

public enum Placement: Int, CaseIterable, Codable, Sendable {
    case combined = 0
    case panelOnly = 1
    case independent = 2

    public var title: String {
        switch self {
        case .combined: return "合并"
        case .panelOnly: return "仅面板"
        case .independent: return "独立"
        }
    }
}

public enum PanelPage: String, Equatable, Sendable, CaseIterable {
    case home, shot, cpu, mem, ssd, net

    public init?(entryID: String) {
        if entryID == "home" || (entryID.hasPrefix("home.") && ModuleID(rawValue: String(entryID.dropFirst(5))) != nil) {
            self = .home
        } else if let module = ModuleID(rawValue: entryID) {
            self = PanelPage(module: module)
        } else {
            return nil
        }
    }

    public init(module: ModuleID) {
        switch module {
        case .shot: self = .shot
        case .cpu: self = .cpu
        case .mem: self = .mem
        case .ssd: self = .ssd
        case .net: self = .net
        }
    }

    public var module: ModuleID? {
        switch self {
        case .home: return nil
        case .shot: return .shot
        case .cpu: return .cpu
        case .mem: return .mem
        case .ssd: return .ssd
        case .net: return .net
        }
    }

    public var title: String {
        switch self {
        case .home: return "系统概览"
        default: return module?.pageTitle ?? ""
        }
    }
}

public struct MenuEntry: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        case combined
        case single(ModuleID)
    }

    public let kind: Kind
    public let modules: [ModuleID]

    public let id: String

    // 系统记住的是按钮所在的槽位，调整模块顺序时不应跟着内容换名。
    package static func autosaveName(bundleID: String, slot: Int) -> String {
        "\(bundleID).status.\(slot)"
    }

    public var page: PanelPage {
        switch kind {
        case .combined: return .home
        case .single(let module): return PanelPage(module: module)
        }
    }

    public init(kind: Kind, modules: [ModuleID]) {
        self.kind = kind
        self.modules = modules
        switch kind {
        case .combined: id = "home"
        case .single(let module): id = module.rawValue
        }
    }

    fileprivate init(group: [ModuleID], first: Bool) {
        kind = .combined
        modules = group
        id = first ? "home" : "home.\(group[0].rawValue)"
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var shot: Placement
    public var cpu: Placement
    public var mem: Placement
    public var ssd: Placement
    public var net: Placement
    public var compact: Bool
    public var colorTint: Bool
    public private(set) var order = ModuleID.allCases
    private var hiddenIndependent: Set<ModuleID> = []

    public init(
        shot: Placement = .combined,
        cpu: Placement = .combined,
        mem: Placement = .panelOnly,
        ssd: Placement = .panelOnly,
        net: Placement = .panelOnly,
        compact: Bool = true,
        colorTint: Bool = true
    ) {
        self.shot = shot
        self.cpu = cpu
        self.mem = mem
        self.ssd = ssd
        self.net = net
        self.compact = compact
        self.colorTint = colorTint
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            shot: try values.decode(Placement.self, forKey: .shot),
            cpu: try values.decode(Placement.self, forKey: .cpu),
            mem: try values.decode(Placement.self, forKey: .mem),
            ssd: try values.decode(Placement.self, forKey: .ssd),
            net: try values.decode(Placement.self, forKey: .net),
            compact: try values.decode(Bool.self, forKey: .compact),
            colorTint: try values.decode(Bool.self, forKey: .colorTint)
        )
        hiddenIndependent = try values.decodeIfPresent(Set<ModuleID>.self, forKey: .hiddenIndependent) ?? []
        if let saved = try values.decodeIfPresent([ModuleID].self, forKey: .order) {
            var seen = Set<ModuleID>()
            order = (saved + ModuleID.allCases).filter { seen.insert($0).inserted }
        } else {
            // 旧布局总把合并入口放在所有独立入口之前。
            order = ModuleID.allCases.filter { self[$0] == .combined }
                + ModuleID.allCases.filter { self[$0] != .combined }
        }
    }

    public mutating func move(_ module: ModuleID, to index: Int) {
        guard order.indices.contains(index), let from = order.firstIndex(of: module), from != index else { return }
        order.remove(at: from)
        order.insert(module, at: index)
    }

    public mutating func setVisible(_ visible: Bool, for module: ModuleID) {
        guard visible == (self[module] == .panelOnly) else { return }
        if visible {
            self[module] = hiddenIndependent.remove(module) != nil ? .independent : .combined
        } else {
            if self[module] == .independent { hiddenIndependent.insert(module) }
            self[module] = .panelOnly
        }
    }

    public subscript(module: ModuleID) -> Placement {
        get {
            switch module {
            case .shot: return shot
            case .cpu: return cpu
            case .mem: return mem
            case .ssd: return ssd
            case .net: return net
            }
        }
        set {
            switch module {
            case .shot: shot = newValue
            case .cpu: cpu = newValue
            case .mem: mem = newValue
            case .ssd: ssd = newValue
            case .net: net = newValue
            }
        }
    }

    public var menuEntries: [MenuEntry] {
        var entries: [MenuEntry] = []
        var group: [ModuleID] = []
        var first = true
        for module in order {
            switch self[module] {
            case .panelOnly: continue
            case .combined: group.append(module)
            case .independent:
                if !group.isEmpty {
                    entries.append(MenuEntry(group: group, first: first))
                    group = []
                    first = false
                }
                entries.append(MenuEntry(kind: .single(module), modules: [module]))
            }
        }
        if !group.isEmpty { entries.append(MenuEntry(group: group, first: first)) }
        return entries
    }

    public var barModuleCount: Int {
        ModuleID.allCases.filter { self[$0] != .panelOnly }.count
    }

    public var entryCount: Int {
        menuEntries.count
    }

    public static let presets: [Preset] = [
        Preset(id: "one", title: "默认", config: Config()),
        Preset(id: "stack", title: "四项合并", config: Config(
            shot: .combined, cpu: .combined, mem: .combined, ssd: .combined, net: .panelOnly
        )),
        Preset(id: "mix", title: "混合", config: Config(
            shot: .independent, cpu: .combined, mem: .combined, ssd: .independent, net: .panelOnly
        )),
        Preset(id: "four", title: "四项独立", config: Config(
            shot: .independent, cpu: .independent, mem: .independent, ssd: .independent, net: .panelOnly
        )),
    ]
}

public struct Preset: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let config: Config

    public init(id: String, title: String, config: Config) {
        self.id = id
        self.title = title
        self.config = config
    }
}
