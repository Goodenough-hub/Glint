import AppKit
import GlintCore

final class StatusItemView: NSView {
    private var entry: MenuEntry
    private var snapshot = MetricSnapshot()
    private var history = History(capacity: 180)
    private var config = Config()
    private var isExpanded = false
    private var cells: [Cell] = []
    private(set) var preferredWidth: CGFloat = 24

    private struct Cell {
        let module: ModuleID
        let value: String
        let upload: String
        let indent: CGFloat
        let width: CGFloat
    }

    private static let labelFont = NSFont.systemFont(ofSize: 7, weight: .bold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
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
        isExpanded: Bool,
        monitor: MonitorPreferences
    ) {
        self.entry = entry
        self.snapshot = snapshot
        self.history = history
        self.config = config
        self.isExpanded = isExpanded
        cells.removeAll(keepingCapacity: true)
        var width = horizontalPadding * 2
        for module in entry.modules {
            if !cells.isEmpty { width += itemGap * 2 + sepWidth }
            let cell = makeCell(module, monitor: monitor)
            cells.append(cell)
            width += cell.width
        }
        width = max(24, ceil(width))
        if preferredWidth != width {
            preferredWidth = width
            invalidateIntrinsicContentSize()
        }
        needsDisplay = true
    }

    private var fusedShotCPU: Bool {
        entry.kind == .combined && entry.modules.contains(.shot) && entry.modules.contains(.cpu)
    }

    private var soloHome: Bool {
        fusedShotCPU && entry.modules.count == 2
    }

    private var horizontalPadding: CGFloat {
        entry.kind == .combined ? 5 : 4
    }

    // 同一份字符串用于测量和绘制。常见数值预留固定宽度，超出时再按实际字宽扩展。
    private func makeCell(_ module: ModuleID, monitor: MonitorPreferences) -> Cell {
        let compact = config.compact
        let value: String
        let baseline: String
        let indent: CGFloat
        switch module {
        case .shot:
            return Cell(module: module, value: "", upload: "", indent: 0, width: 14)
        case .cpu:
            value = history.cpuUser.isEmpty ? "--" : monitor.cpu.text(snapshot.cpu)
            baseline = monitor.cpu == .split ? "100 / 0%" : "100%"
            indent = compact ? (soloHome ? 0 : 18 + cellGap) : (fusedShotCPU ? 0 : 18)
        case .mem:
            value = monitor.memory.text(snapshot.memory)
            baseline = monitor.memory == .percentage ? "100%" : "99.9G"
            indent = compact ? 3 + cellGap : 18
        case .ssd:
            value = monitor.disk.text(snapshot.disk)
            baseline = monitor.disk == .percentage ? "100%" : "99.9G"
            indent = compact ? 3 + cellGap : 18
        case .net:
            let net = snapshot.network
            let ready = !history.netDown.isEmpty && !net.interface.isEmpty
            let down = ready ? monitor.network.rate(net.downPerSecond, compact: true) : "--"
            let up = ready ? monitor.network.rate(net.upPerSecond, compact: true) : "--"
            let sample = monitor.network == .kilobytes ? "99999K" : "99.9M"
            if compact {
                let width = max(textWidth(sample, font: Self.valueFont),
                                textWidth(down, font: Self.valueFont), textWidth(up, font: Self.valueFont))
                return Cell(module: module, value: down, upload: up, indent: 0, width: 8 + width + 1)
            }
            value = "↓ \(down) ↑ \(up)"
            baseline = "↓ \(sample) ↑ \(sample)"
            indent = 0
        }
        let font = compact ? Self.valueFont : Self.classicFont
        let width = max(textWidth(baseline, font: font), textWidth(value, font: font))
        return Cell(module: module, value: value, upload: "", indent: indent, width: indent + width + 1)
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

        for (index, cell) in cells.enumerated() {
            if index > 0 { drawSeparator(x: &x, y: y) }
            if cell.module == .shot {
                if fusedShotCPU {
                    drawFusedIcon(x: x, y: y + 4, color: Theme.nsFront)
                } else {
                    drawShotIcon(x: x, y: y + 4, color: Theme.nsFront)
                }
            } else if config.compact {
                drawCompactModule(cell, x: x, y: y)
            } else {
                drawClassicModule(cell, x: x, y: y)
            }
            x += cell.width
        }
        context.restoreGState()
    }

    private func drawCompactModule(_ cell: Cell, x: CGFloat, y: CGFloat) {
        let label: String
        switch cell.module {
        case .shot: return
        case .cpu:
            if !soloHome { drawSparkline(x: x, y: y + 4) }
            label = "CPU"
        case .mem:
            drawMemoryBar(x: x, y: y + 3.5)
            label = "MEM"
        case .ssd:
            drawDiskBar(x: x, y: y + 3.5)
            label = "SSD"
        case .net:
            drawNetworkCell(cell, x: x, y: y)
            return
        }
        drawLabel(label, x: x + cell.indent, y: y + 1.5)
        drawCompactValue(cell.value, x: x + cell.indent, y: y + 8.8)
    }

    private func drawClassicModule(_ cell: Cell, x: CGFloat, y: CGFloat) {
        let tint: NSColor
        let symbol: String?
        switch cell.module {
        case .shot: return
        case .cpu:
            tint = Theme.nsUsr
            symbol = fusedShotCPU ? nil : "waveform.path.ecg"
        case .mem:
            tint = Theme.nsPurple
            symbol = "memorychip"
        case .ssd:
            tint = Theme.nsWarn
            symbol = "internaldrive"
        case .net:
            tint = Theme.nsKey
            symbol = nil
        }
        let front = config.colorTint ? tint : Theme.nsFront
        if let symbol { drawSymbol(symbol, x: x, y: y + 3.5, size: 13, color: front) }
        drawClassicText(cell.value, x: x + cell.indent, y: y, color: front)
    }

    private func drawSeparator(x: inout CGFloat, y: CGFloat) {
        x += itemGap
        Theme.nsLine.setFill()
        NSRect(x: x, y: y + 4.5, width: sepWidth, height: 13).fill()
        x += sepWidth + itemGap
    }

    private func drawLabel(_ text: String, x: CGFloat, y: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Self.labelFont,
            .foregroundColor: Theme.nsSub,
            .kern: 0.35,
        ]
        (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
    }

    private func drawNetworkCell(_ cell: Cell, x: CGFloat, y: CGFloat) {
        let downColor = config.colorTint ? Theme.nsUsr : Theme.nsFront
        let upColor = config.colorTint ? Theme.nsSys : Theme.nsFront.withAlphaComponent(0.65)

        drawTriangle(
            origin: NSPoint(x: x + 0.5, y: y + 3.5),
            down: true,
            color: downColor
        )
        drawCompactValue(cell.value, x: x + 8, y: y)

        drawTriangle(
            origin: NSPoint(x: x + 0.5, y: y + 12.2),
            down: false,
            color: upColor
        )
        drawCompactValue(cell.upload, x: x + 8, y: y + 8.8)
    }

    private func drawCompactValue(_ text: String, x: CGFloat, y: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Self.valueFont,
            .foregroundColor: config.colorTint && soloHome ? Theme.nsUsr : Theme.nsFront,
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

    private func textWidth(_ text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

final class StatusBarController {
    var onClick: ((MenuEntry, NSStatusBarButton) -> Void)?
    var onRightClick: ((MenuEntry, NSStatusBarButton) -> Void)?

    // AppKit 从右往左添加状态项。按物理位置复用按钮，重排时只换内容和点击目标。
    private struct Slot {
        let item: NSStatusItem
        let view: StatusItemView
        var entry: MenuEntry
    }
    private var slots: [Slot] = []

    func update(
        entries: [MenuEntry],
        snapshot: MetricSnapshot,
        history: History,
        config: Config,
        expandedID: String?,
        monitor: MonitorPreferences
    ) {
        while slots.count > entries.count {
            NSStatusBar.system.removeStatusItem(slots.removeLast().item)
        }
        for (index, entry) in entries.reversed().enumerated() {
            if index == slots.count {
                let item = NSStatusBar.system.statusItem(withLength: 34)
                item.autosaveName = MenuEntry.autosaveName(
                    bundleID: Bundle.main.bundleIdentifier ?? "app.glint", slot: index
                )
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
                slots.append(Slot(item: item, view: view, entry: entry))
            } else {
                slots[index].entry = entry
            }
            let item = slots[index].item
            let view = slots[index].view
            view.update(
                entry: entry,
                snapshot: snapshot,
                history: history,
                config: config,
                isExpanded: expandedID == entry.id,
                monitor: monitor
            )
            if item.length != view.preferredWidth { item.length = view.preferredWidth }
            if let button = item.button {
                button.toolTip = tooltip(for: entry)
            }
        }
    }

    func button(for entryID: String) -> NSStatusBarButton? {
        slots.first { $0.entry.id == entryID }?.item.button
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        guard let entry = slots.first(where: { $0.item.button === sender })?.entry else { return }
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
