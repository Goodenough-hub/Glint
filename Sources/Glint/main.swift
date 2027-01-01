import AppKit
import Foundation
import GlintCore

private func runDiagnosticDump() -> Never {
    let monitor = SystemMonitor()
    var latest = MetricSnapshot()
    var processes: [ProcessSample] = []
    var diskFiles: [DiskFileEntry] = []
    var samples = 0

    monitor.onSnapshot = { snapshot in
        latest = snapshot
        samples += 1
    }
    monitor.onProcesses = { samplesFromMonitor in
        processes = samplesFromMonitor.resources
    }
    monitor.onDiskFiles = { files, _ in
        diskFiles = files
    }

    monitor.start()
    monitor.setDemand(MonitorDemand(panel: true))

    let deadline = Date().addingTimeInterval(3.5)
    while Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
    }
    monitor.stop()

    print("samples=\(samples)")
    let load = latest.loadAverage
    print(String(
        format: "cpu=%.1f%% user=%.1f%% sys=%.1f%% cores=%d",
        latest.cpu.active, latest.cpu.user, latest.cpu.system, latest.perCore.count
    ))
    print(String(format: "load=%.2f/%.2f/%.2f model=%@", load.0, load.1, load.2, latest.cpuName))
    print("available=\(latest.memory.available) total=\(latest.memory.total) used=\(latest.memory.used) pressure=\(latest.memory.pressureTitle) swap=\(latest.memory.swapUsed)/\(latest.memory.swapTotal)")
    print("disk=\(latest.disk.name) available=\(latest.disk.available) total=\(latest.disk.total)")
    for file in diskFiles.prefix(DiskFileScanner.defaultLimit) {
        print("  file=\(file.bytes) \(file.path)")
    }
    print("network interface=\(latest.network.interface) ip=\(latest.network.ipv4) down=\(latest.network.downPerSecond) up=\(latest.network.upPerSecond) totalDown=\(latest.network.totalDown) totalUp=\(latest.network.totalUp)")
    print("processes=\(processes.count)")
    for sample in ProcessSample.topByCPU(processes, limit: 3) {
        print("  pid=\(sample.pid) \(sample.name) cpu=\(String(format: "%.1f", sample.cpuPercent))% footprint=\(sample.footprint)")
    }
    exit(0)
}

if CommandLine.arguments.contains("--dump") {
    runDiagnosticDump()
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
