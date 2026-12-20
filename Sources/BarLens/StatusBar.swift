import AppKit
import BarLensCore

final class StatusItemView: NSView {
    private var entry: MenuEntry
    private var snapshot = MetricSnapshot()
    private var history = History(capacity: 180)
    private var config = Config()
    private var isExpanded = false

    private static let labelFont = NSFont.systemFont(ofSize: 7, weight: .bold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
    private static let unitFont = NSFont.systemFont(ofSize: 8, weight: .semibold)
    private static let netFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)
    private static let classicFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)

    private let contentHeight: CGFloat = 22
    private let cellGap: CGFloat = 4
    private let itemGap: CGFloat = 7
    private let sepWidth: CGFloat = 1

    init(entry: MenuEntry) {
        self.entry = entry
        super.init(frame: NSRect(x: 0, y: 0, width: 40, height: 22))
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: preferredWidth, height: contentHeight)
    }

    func update(
        entry: MenuEntry,
        snapshot: MetricSnapshot,
        history: History,
        config: Config,
        isExpanded: Bool
    ) {
        self.entry = entry
        self.snapshot = snapshot
        self.history = history
        self.config = config
        self.isExpanded = isExpanded
        needsDisplay = true
    }

    private var fusedShotCPU: Bool {
        entry.kind == .combined && entry.modules.contains(.shot) && entry.modules.contains(.cpu)
    }

    private var visibleModules: [ModuleID] {
        if fusedShotCPU {
            return entry.modules.filter { $0 != .shot }
        }
        return entry.modules
    }

    private var soloHome: Bool {
        fusedShotCPU && visibleModules == [.cpu]
    }

    private var horizontalPadding: CGFloat {
        entry.kind == .combined ? 5 : 4
    }

    var preferredWidth: CGFloat {
        var width = horizontalPadding * 2
        if config.compact {
            width += compactModulesWidth
        } else {
            width += classicModulesWidth
        }
        return max(24, ceil(width))
    }

    private var compactModulesWidth: CGFloat {
        let modules = visibleModules
        guard !modules.isEmpty else { return 0 }
        var width: CGFloat = 0
        let includeFusedIcon = soloHome
        for (index, module) in modules.enumerated() {
            if index > 0 || includeFusedIcon {
                width += itemGap * 2 + sepWidth
            }
            if fusedShotCPU && module == .cpu && !soloHome {
                width += 14 + itemGap
            }
            switch module {
            case .shot: width += 14
            case .cpu:
                if !soloHome { width += 18 + cellGap }
                width += cpuCellWidth
            case .mem:
                width += 3 + cellGap + memoryCellWidth
            case .ssd:
                width += 3 + cellGap + diskCellWidth
            case .net:
                width += networkCellWidth
            }
        }
        if includeFusedIcon && modules.isEmpty {
            width += 14
        }
        return width
    }

    private var classicModulesWidth: CGFloat {
        let modules = visibleModules
        guard !modules.isEmpty else { return 14 }
        var width: CGFloat = 0
        let includeFusedIcon = soloHome
        for (index, module) in modules.enumerated() {
            if index > 0 || includeFusedIcon {
                width += itemGap * 2 + sepWidth
            }
            if fusedShotCPU && module == .cpu && !soloHome {
                width += 14 + itemGap
            }
            switch module {
            case .shot: width += 14
            case .cpu:
                if !soloHome && !fusedShotCPU { width += 14 + 4 }
                width += textWidth("100%", font: Self.classicFont)
            case .mem:
                width += 14 + 4 + textWidth("999G", font: Self.classicFont)
            case .ssd:
                width += 14 + 4 + textWidth("999G", font: Self.classicFont)
            case .net:
                width += 14 + 4 + textWidth("999M", font: Self.classicFont)
            }
        }
        return width
    }

    private var cpuCellWidth: CGFloat {
        max(
            textWidth("CPU", font: Self.labelFont),
            textWidth("100%", font: Self.valueFont)
        ) + 1
    }

    private var memoryCellWidth: CGFloat {
        max(
            textWidth("MEM", font: Self.labelFont),
            textWidth("999.9", font: Self.valueFont) + textWidth("G", font: Self.unitFont)
        ) + 1
    }

    private var diskCellWidth: CGFloat {
        max(
            textWidth("SSD", font: Self.labelFont),
            textWidth("999.9", font: Self.valueFont) + textWidth("G", font: Self.unitFont)
        ) + 1
    }

    private var networkCellWidth: CGFloat {
        6 + 2 + textWidth("999M", font: Self.netFont) + 1
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        let originY = max(0, (bounds.height - contentHeight) / 2)

        let pillRect = NSRect(x: 1, y: originY + 0.5, width: bounds.width - 2, height: contentHeight - 1)
        if isExpanded {
            Theme.nsSelected.setFill()
            NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6).fill()
        } else if entry.kind == .combined {
            Theme.nsSoft.setFill()
            NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6).fill()
            Theme.nsSoftBorder.setStroke()
            let border = NSBezierPath(roundedRect: pillRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
            border.lineWidth = 1
            border.stroke()
        }

        var x = horizontalPadding
        let y = originY

        if config.compact {
            drawCompact(in: &x, y: y)
        } else {
            drawClassic(in: &x, y: y)
        }
        context.restoreGState()
    }

    private func drawCompact(in x: inout CGFloat, y: CGFloat) {
        let modules = visibleModules
        if soloHome {
            drawFusedIcon(x: x, y: y + 4, color: Theme.nsFront)
            x += 14
            if let first = modules.first {
                drawSeparator(x: &x, y: y)
                drawCompactModule(first, x: &x, y: y, first: false)
            }
            return
        }
        if modules.isEmpty {
            drawFusedIcon(x: x, y: y + 4, color: Theme.nsFront)
            x += 14
            return
        }

        var drawFusedPrefix = fusedShotCPU
        for (index, module) in modules.enumerated() {
            if index > 0 || drawFusedPrefix {
                drawSeparator(x: &x, y: y)
            }
            if fusedShotCPU && module == .cpu {
                if drawFusedPrefix {
                    drawFusedIcon(x: x, y: y + 4, color: Theme.nsFront)
                    x += 14
                    drawFusedPrefix = false
                    drawSeparator(x: &x, y: y)
                }
            }
            drawCompactModule(module, x: &x, y: y, first: index == 0)
        }
    }

    private func drawCompactModule(_ module: ModuleID, x: inout CGFloat, y: CGFloat, first: Bool) {
        switch module {
        case .shot:
            drawShotIcon(x: x, y: y + 4, color: Theme.nsFront)
            x += 14
        case .cpu:
            if !soloHome {
                drawSparkline(x: x, y: y + 4)
                x += 18 + cellGap
            }
            drawCPUValue(x: x, y: y, width: cpuCellWidth)
            x += cpuCellWidth
        case .mem:
            drawMemoryBar(x: x, y: y + 3.5)
            x += 3 + cellGap
            drawTwoLine(
                x: x,
                y: y,
                label: "MEM",
                number: numberText(snapshot.memory.used),
                unit: unitText(snapshot.memory.used),
                width: memoryCellWidth
            )
            x += memoryCellWidth
        case .ssd:
            drawDiskBar(x: x, y: y + 3.5)
            x += 3 + cellGap
            drawTwoLine(
                x: x,
                y: y,
                label: "SSD",
                number: numberText(snapshot.disk.available),
                unit: unitText(snapshot.disk.available),
                width: diskCellWidth
            )
            x += diskCellWidth
        case .net:
            drawNetworkCell(x: x, y: y, width: networkCellWidth)
            x += networkCellWidth
        }
    }

    private func drawClassic(in x: inout CGFloat, y: CGFloat) {
        let modules = visibleModules
        let front = Theme.nsFront
        if soloHome {
            drawFusedIcon(x: x, y: y + 4, color: front)
            x += 14
            if let first = modules.first {
                drawSeparator(x: &x, y: y)
                drawClassicModule(first, x: &x, y: y)
            }
            return
        }
        if modules.isEmpty {
            drawFusedIcon(x: x, y: y + 4, color: front)
            x += 14
            return
        }
        var drawFusedPrefix = fusedShotCPU
        for (index, module) in modules.enumerated() {
            if index > 0 || drawFusedPrefix {
                drawSeparator(x: &x, y: y)
            }
            if fusedShotCPU && module == .cpu && drawFusedPrefix && !soloHome {
                drawFusedIcon(x: x, y: y + 4, color: front)
                x += 14
                drawFusedPrefix = false
                drawSeparator(x: &x, y: y)
            }
            drawClassicModule(module, x: &x, y: y)
        }
    }

    private func drawClassicModule(_ module: ModuleID, x: inout CGFloat, y: CGFloat) {
        let front = Theme.nsFront
        switch module {
        case .shot:
            drawShotIcon(x: x, y: y + 4, color: front)
            x += 14
        case .cpu:
            if !soloHome && !fusedShotCPU {
                drawSymbol("waveform.path.ecg", x: x, y: y + 3.5, size: 13, color: front)
                x += 18
            }
            let text = snapshot.cpu.idle >= 100 && history.cpuUser.isEmpty ? "--" : ByteFormat.percent(snapshot.cpu.active)
            drawClassicText(text, x: x, y: y, color: front)
            x += textWidth("100%", font: Self.classicFont)
        case .mem:
            drawSymbol("memorychip", x: x, y: y + 3.5, size: 13, color: front)
            x += 18
            let text = snapshot.memory.total > 0 ? ByteFormat.compact(Double(snapshot.memory.used)) : "--"
            drawClassicText(text, x: x, y: y, color: front)
            x += textWidth("999G", font: Self.classicFont)
        case .ssd:
            drawSymbol("internaldrive", x: x, y: y + 3.5, size: 13, color: front)
            x += 18
            let text = snapshot.disk.total > 0 ? ByteFormat.compact(Double(snapshot.disk.available)) : "--"
            drawClassicText(text, x: x, y: y, color: front)
            x += textWidth("999G", font: Self.classicFont)
        case .net:
            drawSymbol("arrow.up.arrow.down", x: x, y: y + 3.5, size: 13, color: front)
            x += 18
            let text = history.netDown.isEmpty ? "--" : ByteFormat.compact(snapshot.network.downPerSecond)
            drawClassicText(text, x: x, y: y, color: front)
            x += textWidth("999M", font: Self.classicFont)
        }
    }

    private func drawSeparator(x: inout CGFloat, y: CGFloat) {
        x += itemGap
        Theme.nsLine.setFill()
        NSRect(x: x, y: y + 4.5, width: sepWidth, height: 13).fill()
        x += sepWidth + itemGap
    }

    private func drawCPUValue(x: CGFloat, y: CGFloat, width: CGFloat) {
        drawLabel("CPU", x: x, y: y + 1.5)
        let hasData = !history.cpuUser.isEmpty
        let text = hasData ? ByteFormat.percent(snapshot.cpu.active) : "--"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Self.valueFont,
            .foregroundColor: Theme.nsFront,
        ]
        (text as NSString).draw(at: NSPoint(x: x, y: y + 8.8), withAttributes: attrs)
    }

    private func drawTwoLine(x: CGFloat, y: CGFloat, label: String, number: String, unit: String, width: CGFloat) {
        drawLabel(label, x: x, y: y + 1.5)
        let value = NSMutableAttributedString(string: number, attributes: [
            .font: Self.valueFont,
            .foregroundColor: Theme.nsFront,
        ])
        if !unit.isEmpty {
            value.append(NSAttributedString(string: unit, attributes: [
                .font: Self.unitFont,
                .foregroundColor: Theme.nsSub,
            ]))
        }
        value.draw(at: NSPoint(x: x, y: y + 8.8))
    }

    private func drawLabel(_ text: String, x: CGFloat, y: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Self.labelFont,
            .foregroundColor: Theme.nsSub,
            .kern: 0.35,
        ]
        (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
    }

    private func drawNetworkCell(x: CGFloat, y: CGFloat, width: CGFloat) {
        let downColor = config.colorTint ? Theme.nsUsr : Theme.nsFront
        let upColor = config.colorTint ? Theme.nsSys : Theme.nsFront.withAlphaComponent(0.65)
        let hasData = !history.netDown.isEmpty
        let downText = hasData ? ByteFormat.compact(snapshot.network.downPerSecond) : "--"
        let upText = hasData ? ByteFormat.compact(snapshot.network.upPerSecond) : "--"

        drawTriangle(
            origin: NSPoint(x: x + 0.5, y: y + 4.5),
            down: true,
            color: downColor
        )
        drawNetText(downText, x: x + 8, y: y + 2.2, color: downColor)

        drawTriangle(
            origin: NSPoint(x: x + 0.5, y: y + 12.2),
            down: false,
            color: upColor
        )
        drawNetText(upText, x: x + 8, y: y + 10.0, color: upColor)
    }

    private func drawNetText(_ text: String, x: CGFloat, y: CGFloat, color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Self.netFont,
            .foregroundColor: color,
        ]
        (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
    }

    private func drawTriangle(origin: NSPoint, down: Bool, color: NSColor) {
        let path = NSBezierPath()
        if down {
            path.move(to: origin)
            path.line(to: NSPoint(x: origin.x + 5.2, y: origin.y))
            path.line(to: NSPoint(x: origin.x + 2.6, y: origin.y + 4.2))
        } else {
            path.move(to: NSPoint(x: origin.x + 2.6, y: origin.y))
            path.line(to: NSPoint(x: origin.x + 5.2, y: origin.y + 4.2))
            path.line(to: NSPoint(x: origin.x, y: origin.y + 4.2))
        }
        path.close()
        color.setFill()
        path.fill()
    }

    private func drawSparkline(x: CGFloat, y: CGFloat) {
        let bars = 6
        let barWidth: CGFloat = 2
        let gap: CGFloat = 1.2
        let height: CGFloat = 14
        let userHistory = history.cpuUser
        let systemHistory = history.cpuSystem
        let userColor = config.colorTint ? Theme.nsUsr : Theme.nsFront
        let systemColor = config.colorTint ? Theme.nsSys : Theme.nsFront.withAlphaComponent(0.55)

        for index in 0..<bars {
            let bx = x + CGFloat(index) * (barWidth + gap)
            let track = NSRect(x: bx, y: y, width: barWidth, height: height)
            Theme.nsFront.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: track, xRadius: 1, yRadius: 1).fill()

            let historyIndex = userHistory.count - bars + index
            guard historyIndex >= 0, historyIndex < userHistory.count else { continue }
            let user = userHistory[historyIndex]
            let system = historyIndex < systemHistory.count ? systemHistory[historyIndex] : 0
            guard user.isFinite, system.isFinite else { continue }
            let active = max(0, min(100, user + system))
            guard active > 0.5 else { continue }
            let barHeight = max(2, height * CGFloat(active / 100))
            let bottom = y + height

            let systemShare = active > 0 ? max(0, min(1, system / active)) : 0
            let sysHeight = barHeight * CGFloat(systemShare)
            let userHeight = barHeight - sysHeight

            if userHeight > 0.2 {
                let rect = NSRect(x: bx, y: bottom - userHeight, width: barWidth, height: userHeight)
                userColor.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1).fill()
            }
            if sysHeight > 0.2 {
                let rect = NSRect(x: bx, y: bottom - barHeight, width: barWidth, height: sysHeight)
                systemColor.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1).fill()
            }
        }
    }

    private func drawMemoryBar(x: CGFloat, y: CGFloat) {
        let width: CGFloat = 3
        let height: CGFloat = 15
        let track = NSRect(x: x, y: y, width: width, height: height)
        Theme.nsFront.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()

        let memory = snapshot.memory
        guard memory.total > 0 else { return }
        let total = Double(memory.total)
        let bottom = y + height
        let appHeight = CGFloat(Double(memory.app) / total) * height
        let wiredHeight = CGFloat(Double(memory.wired) / total) * height
        let compHeight = CGFloat(Double(memory.compressed) / total) * height
        let appColor = config.colorTint ? Theme.nsUsr : Theme.nsFront
        let wiredColor = config.colorTint ? Theme.nsWarn : Theme.nsFront.withAlphaComponent(0.7)
        let compColor = config.colorTint ? Theme.nsPurple : Theme.nsFront.withAlphaComponent(0.45)
        var cursor = bottom

        func segment(_ h: CGFloat, _ color: NSColor) {
            guard h > 0.3 else { return }
            let clamped = max(0, min(cursor - y, h))
            guard clamped > 0.3 else { return }
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: cursor - clamped, width: width, height: clamped), xRadius: 1.2, yRadius: 1.2).fill()
            cursor -= clamped
        }
        segment(appHeight, appColor)
        segment(wiredHeight, wiredColor)
        segment(compHeight, compColor)
    }

    private func drawDiskBar(x: CGFloat, y: CGFloat) {
        let width: CGFloat = 3
        let height: CGFloat = 15
        let track = NSRect(x: x, y: y, width: width, height: height)
        Theme.nsFront.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
        let ratio = snapshot.disk.usedRatio
        guard ratio > 0 else { return }
        let fillHeight = max(2, height * CGFloat(ratio))
        let color = config.colorTint ? Theme.nsKey : Theme.nsFront
        color.setFill()
        NSBezierPath(
            roundedRect: NSRect(x: x, y: y + height - fillHeight, width: width, height: fillHeight),
            xRadius: 1.5,
            yRadius: 1.5
        ).fill()
    }

    private func drawFusedIcon(x: CGFloat, y: CGFloat, color: NSColor) {
        let path = NSBezierPath()
        let len: CGFloat = 4.2
        let inset: CGFloat = 1
        let maxX = x + 13
        let maxY = y + 13
        path.move(to: NSPoint(x: x + inset, y: y + inset + len))
        path.line(to: NSPoint(x: x + inset, y: y + inset))
        path.line(to: NSPoint(x: x + inset + len, y: y + inset))
        path.move(to: NSPoint(x: maxX - len, y: y + inset))
        path.line(to: NSPoint(x: maxX, y: y + inset))
        path.line(to: NSPoint(x: maxX, y: y + inset + len))
        path.move(to: NSPoint(x: x + inset, y: maxY - len))
        path.line(to: NSPoint(x: x + inset, y: maxY))
        path.line(to: NSPoint(x: x + inset + len, y: maxY))
        path.move(to: NSPoint(x: maxX - len, y: maxY))
        path.line(to: NSPoint(x: maxX, y: maxY))
        path.line(to: NSPoint(x: maxX, y: maxY - len))
        // 脉搏线
        let midY = y + 6.5
        path.move(to: NSPoint(x: x + 3.2, y: midY))
        path.line(to: NSPoint(x: x + 5.2, y: midY))
        path.line(to: NSPoint(x: x + 6.4, y: y + 3.8))
        path.line(to: NSPoint(x: x + 8.0, y: y + 9.4))
        path.line(to: NSPoint(x: x + 9.1, y: midY))
        path.line(to: NSPoint(x: x + 10.8, y: midY))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }

    private func drawShotIcon(x: CGFloat, y: CGFloat, color: NSColor) {
        let path = NSBezierPath()
        let len: CGFloat = 4.2
        let inset: CGFloat = 1
        let maxX = x + 13
        let maxY = y + 13
        path.move(to: NSPoint(x: x + inset, y: y + inset + len))
        path.line(to: NSPoint(x: x + inset, y: y + inset))
        path.line(to: NSPoint(x: x + inset + len, y: y + inset))
        path.move(to: NSPoint(x: maxX - len, y: y + inset))
        path.line(to: NSPoint(x: maxX, y: y + inset))
        path.line(to: NSPoint(x: maxX, y: y + inset + len))
        path.move(to: NSPoint(x: x + inset, y: maxY - len))
        path.line(to: NSPoint(x: x + inset, y: maxY))
        path.line(to: NSPoint(x: x + inset + len, y: maxY))
        path.move(to: NSPoint(x: maxX - len, y: maxY))
        path.line(to: NSPoint(x: maxX, y: maxY))
        path.line(to: NSPoint(x: maxX, y: maxY - len))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }

    private func drawSymbol(_ name: String, x: CGFloat, y: CGFloat, size: CGFloat, color: NSColor) {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        let imageSize = image.size
        image.draw(in: NSRect(
            x: x + (14 - imageSize.width) / 2,
            y: y + (14 - imageSize.height) / 2,
            width: imageSize.width,
            height: imageSize.height
        ))
    }

    private func drawClassicText(_ text: String, x: CGFloat, y: CGFloat, color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Self.classicFont,
            .foregroundColor: color,
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: x, y: y + (contentHeight - size.height) / 2), withAttributes: attrs)
    }

    private func numberText(_ bytes: UInt64) -> String {
        guard bytes > 0 else { return "--" }
        let parts = ByteFormat.parts(Double(bytes))
        return parts.unit == "B" ? parts.number : parts.number
    }

    private func unitText(_ bytes: UInt64) -> String {
        guard bytes > 0 else { return "" }
        let parts = ByteFormat.parts(Double(bytes))
        return parts.unit
    }

    private func textWidth(_ text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

final class StatusBarController {
    var onClick: ((MenuEntry, NSStatusBarButton) -> Void)?
    var onRightClick: ((MenuEntry, NSStatusBarButton) -> Void)?

    private var items: [String: NSStatusItem] = [:]
    private var views: [String: StatusItemView] = [:]
    private var entriesByButton: [ObjectIdentifier: MenuEntry] = [:]

    func update(
        entries: [MenuEntry],
        snapshot: MetricSnapshot,
        history: History,
        config: Config,
        expandedID: String?
    ) {
        let ids = Set(entries.map(\.id))
        for (id, item) in items where !ids.contains(id) {
            NSStatusBar.system.removeStatusItem(item)
            items[id] = nil
            views[id] = nil
        }
        entriesByButton.removeAll()

        for entry in entries {
            let item: NSStatusItem
            if let existing = items[entry.id] {
                item = existing
            } else {
                item = NSStatusBar.system.statusItem(withLength: 34)
                item.autosaveName = "barlens.status.\(entry.id)"
                let view = StatusItemView(entry: entry)
                if let button = item.button {
                    button.title = ""
                    button.image = nil
                    button.imagePosition = .noImage
                    button.target = self
                    button.action = #selector(handleClick(_:))
                    button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                    button.addSubview(view)
                    NSLayoutConstraint.activate([
                        view.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                        view.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                        view.topAnchor.constraint(equalTo: button.topAnchor),
                        view.bottomAnchor.constraint(equalTo: button.bottomAnchor),
                    ])
                }
                items[entry.id] = item
                views[entry.id] = view
            }
            guard let view = views[entry.id] else { continue }
            view.update(
                entry: entry,
                snapshot: snapshot,
                history: history,
                config: config,
                isExpanded: expandedID == entry.id
            )
            item.length = view.preferredWidth
            if let button = item.button {
                button.toolTip = tooltip(for: entry)
                entriesByButton[ObjectIdentifier(button)] = entry
            }
        }
    }

    var totalWidth: CGFloat {
        views.values.reduce(0) { $0 + $1.preferredWidth }
    }

    func button(for entryID: String) -> NSStatusBarButton? {
        items[entryID]?.button
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        guard let entry = entriesByButton[ObjectIdentifier(sender)] else { return }
        let event = NSApp.currentEvent
        let isRight = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)
        if isRight {
            onRightClick?(entry, sender)
        } else {
            onClick?(entry, sender)
        }
    }

    private func tooltip(for entry: MenuEntry) -> String {
        switch entry.kind {
        case .combined:
            return entry.modules.map(\.title).joined(separator: " · ")
        case .single(let module):
            return module.pageTitle
        }
    }
}
