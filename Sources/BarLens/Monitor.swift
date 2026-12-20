import Foundation
import Darwin
import BarLensCore

final class SystemMonitor {
    var onSnapshot: ((MetricSnapshot) -> Void)?
    var onProcesses: (([ProcessSample]) -> Void)?

    private let queue = DispatchQueue(label: "app.barlens.monitor", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var processTimer: DispatchSourceTimer?
    private var foreground = false
    private var interval: TimeInterval = 5
    private var cpuName = ""
    private var previousCPU: CPUTicks?
    private var previousCores: [CPUTicks] = []
    private var previousNetwork: (interface: String, down: UInt64, up: UInt64)?
    private var previousNetworkTime: TimeInterval?
    private var cachedDisk = DiskReading()
    private var lastDiskSample: TimeInterval = 0
    private var previousProcessCPU: [Int32: (start: UInt64, total: UInt64)] = [:]
    private var previousProcessTime: TimeInterval = 0
    private var sampleCount = 0

    init() {
        cpuName = Self.sysctlString("machdep.cpu.brand_string")
    }

    deinit {
        timer?.cancel()
        processTimer?.cancel()
    }

    func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.cpuName = Self.sysctlString("machdep.cpu.brand_string")
            self.sample(resetBaseline: true)
            self.scheduleTimer(firstDelay: 0.6)
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
            self?.processTimer?.cancel()
            self?.processTimer = nil
        }
    }

    func setForeground(_ visible: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.foreground == visible { return }
            self.foreground = visible
            self.interval = visible ? 1 : (ProcessInfo.processInfo.isLowPowerModeEnabled ? 10 : 5)
            self.scheduleTimer()
            if visible {
                self.sample()
                self.scheduleProcessTimer()
            } else {
                self.processTimer?.cancel()
                self.processTimer = nil
                self.previousProcessCPU.removeAll(keepingCapacity: false)
            }
        }
    }

    func refreshNow() {
        queue.async { [weak self] in
            self?.sample()
            if self?.foreground == true {
                self?.sampleProcesses()
            }
        }
    }

    func resetBaseline() {
        queue.async { [weak self] in
            guard let self else { return }
            self.previousCPU = nil
            self.previousCores = []
            self.previousNetwork = nil
            self.previousNetworkTime = nil
            self.previousProcessCPU.removeAll(keepingCapacity: false)
            self.previousProcessTime = 0
        }
    }

    private func scheduleTimer(firstDelay: TimeInterval? = nil) {
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + (firstDelay ?? interval), repeating: interval, leeway: .milliseconds(150))
        timer.setEventHandler { [weak self] in self?.sample() }
        timer.resume()
        self.timer = timer
    }

    private func scheduleProcessTimer() {
        processTimer?.cancel()
        guard foreground else { processTimer = nil; return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.6, repeating: 2, leeway: .milliseconds(150))
        timer.setEventHandler { [weak self] in self?.sampleProcesses() }
        timer.resume()
        self.processTimer = timer
    }

    private func sample(resetBaseline: Bool = false) {
        if ProcessInfo.processInfo.isLowPowerModeEnabled && !foreground && interval < 10 {
            interval = 10
            scheduleTimer()
        }

        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        let cpu = readCPU()
        let cores = readPerCoreCPU()
        let memory = readMemory()
        let network = readNetwork(now: now, reset: resetBaseline)
        if resetBaseline || now.timeIntervalSince1970 - lastDiskSample >= 60 {
            cachedDisk = readDisk()
            lastDiskSample = now.timeIntervalSince1970
        }

        var loads = [Double](repeating: 0, count: 3)
        let loadCount = getloadavg(&loads, 3)

        let snapshot = MetricSnapshot(
            cpu: cpu,
            perCore: cores,
            cpuName: cpuName,
            coreCount: ProcessInfo.processInfo.processorCount,
            loadAverage: (loadCount > 0 ? loads[0] : 0, loadCount > 1 ? loads[1] : 0, loadCount > 2 ? loads[2] : 0),
            uptime: uptime,
            memory: memory,
            disk: cachedDisk,
            network: network,
            sampledAt: now
        )
        sampleCount += 1
        DispatchQueue.main.async { [weak self] in
            self?.onSnapshot?(snapshot)
        }
    }

    private func readCPU() -> CPULoad {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return .zero }
        let ticks = CPUTicks(
            user: UInt64(info.cpu_ticks.0),
            system: UInt64(info.cpu_ticks.1),
            idle: UInt64(info.cpu_ticks.2),
            nice: UInt64(info.cpu_ticks.3)
        )
        defer { previousCPU = ticks }
        guard let previous = previousCPU, let load = ticks.delta(from: previous) else {
            return .zero
        }
        return load
    }

    private func readPerCoreCPU() -> [CPULoad] {
        var cpuInfo: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        var cpuCount: natural_t = 0
        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &cpuInfo,
            &infoCount
        )
        guard result == KERN_SUCCESS, let info = cpuInfo else { return [] }
        defer {
            let size = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let stride = Int(CPU_STATE_MAX)
        var ticks: [CPUTicks] = []
        ticks.reserveCapacity(Int(cpuCount))
        for index in 0..<Int(cpuCount) {
            let base = index * stride
            let user = UInt64(max(0, info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(max(0, info[base + Int(CPU_STATE_SYSTEM)]))
            let idle = UInt64(max(0, info[base + Int(CPU_STATE_IDLE)]))
            let nice = UInt64(max(0, info[base + Int(CPU_STATE_NICE)]))
            ticks.append(CPUTicks(user: user, system: system, idle: idle, nice: nice))
        }

        defer { previousCores = ticks }
        guard previousCores.count == ticks.count else {
            return ticks.map { _ in CPULoad.zero }
        }
        return zip(previousCores, ticks).map { $0.delta(from: $1) ?? .zero }
    }

    private func readMemory() -> MemoryReading {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return MemoryReading() }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let page = UInt64(pageSize)
        let total = ProcessInfo.processInfo.physicalMemory

        let purgeable = UInt64(stats.purgeable_count) * page
        let internalPages = UInt64(stats.internal_page_count) * page
        let compressorPages = UInt64(stats.compressor_page_count) * page
        let app = internalPages > purgeable ? internalPages - purgeable : 0
        let wired = UInt64(stats.wire_count) * page
        let cached = (UInt64(stats.external_page_count) + UInt64(stats.purgeable_count)) * page
        let rawUsed = app + wired + compressorPages
        let used = min(total, rawUsed)

        let swap = readSwap()
        let pressure = readPressureLevel()
        return MemoryReading(
            total: total,
            used: used,
            app: min(total, app),
            wired: min(total, wired),
            compressed: min(total, compressorPages),
            cached: min(total, cached),
            swapUsed: swap.used,
            swapTotal: swap.total,
            pressureLevel: pressure
        )
    }

    private func readSwap() -> (used: UInt64, total: UInt64) {
        struct SwapUsage {
            var total: UInt64 = 0
            var available: UInt64 = 0
            var used: UInt64 = 0
            var pageSize: UInt32 = 0
            var encrypted: Int32 = 0
        }
        var swap = SwapUsage()
        var size = MemoryLayout<SwapUsage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else { return (0, 0) }
        return (swap.used, swap.total)
    }

    private func readPressureLevel() -> Int {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return 1
        }
        return Int(level)
    }

    private func readDisk() -> DiskReading {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys) else { return DiskReading() }
        let total = UInt64(max(0, values.volumeTotalCapacity ?? 0))
        let important = values.volumeAvailableCapacityForImportantUsage ?? 0
        let basic = Int64(values.volumeAvailableCapacity ?? 0)
        let available = UInt64(max(0, important > 0 ? important : basic))
        return DiskReading(
            name: values.volumeName ?? "Macintosh HD",
            total: total,
            available: min(total, available)
        )
    }

    private func readInterfaceCounters64() -> [String: (down: UInt64, up: UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else { return [:] }

        var result: [String: (down: UInt64, up: UInt64)] = [:]
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let step = Int(header.ifm_msglen)
                guard step > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let sdlOffset = offset + MemoryLayout<if_msghdr2>.size
                    if sdlOffset + 8 <= length {
                        let nameLength = Int(raw[sdlOffset + 5])
                        let nameStart = sdlOffset + 8
                        if nameStart + nameLength <= length {
                            let nameBytes = UnsafeRawBufferPointer(
                                start: raw.baseAddress?.advanced(by: nameStart),
                                count: nameLength
                            )
                            if let name = String(bytes: nameBytes, encoding: .utf8), !name.isEmpty {
                                let data = message.ifm_data
                                result[name] = (UInt64(data.ifi_ibytes), UInt64(data.ifi_obytes))
                            }
                        }
                    }
                }
                offset += step
            }
        }
        return result
    }

    private func readNetwork(now: Date, reset: Bool) -> NetworkReading {
        var interfaces: [(name: String, ipv4: String, up: Bool, down: UInt64, upBytes: UInt64)] = []
        let counters64 = readInterfaceCounters64()
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return NetworkReading() }
        defer { freeifaddrs(list) }

        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: current.pointee.ifa_name)
            guard let address = current.pointee.ifa_addr else { continue }
            let family = Int32(address.pointee.sa_family)

            if family == AF_LINK, let data = current.pointee.ifa_data {
                let stats = data.assumingMemoryBound(to: if_data.self).pointee
                let down = counters64[name]?.down ?? UInt64(stats.ifi_ibytes)
                let up = counters64[name]?.up ?? UInt64(stats.ifi_obytes)
                if let index = interfaces.firstIndex(where: { $0.name == name }) {
                    interfaces[index].down = down
                    interfaces[index].upBytes = up
                } else {
                    interfaces.append((name: name, ipv4: "", up: true, down: down, upBytes: up))
                }
            } else if family == AF_INET {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let length = socklen_t(address.pointee.sa_len)
                if getnameinfo(address, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if let index = interfaces.firstIndex(where: { $0.name == name }) {
                        interfaces[index].ipv4 = ip
                    } else {
                        interfaces.append((name: name, ipv4: ip, up: true, down: 0, upBytes: 0))
                    }
                }
            }
        }

        guard !interfaces.isEmpty else { return NetworkReading() }
        let preferred = interfaces.first(where: { $0.name == "en0" })
            ?? interfaces.first(where: { !$0.ipv4.isEmpty })
            ?? interfaces[0]

        let currentTime = now.timeIntervalSinceReferenceDate
        var downRate = 0.0
        var upRate = 0.0
        if !reset, let previous = previousNetwork, previous.interface == preferred.name,
           let lastTime = previousNetworkTime, currentTime > lastTime {
            let dt = currentTime - lastTime
            let downDelta = preferred.down >= previous.down ? preferred.down - previous.down : 0
            let upDelta = preferred.upBytes >= previous.up ? preferred.upBytes - previous.up : 0
            downRate = Double(downDelta) / dt
            upRate = Double(upDelta) / dt
        }
        previousNetwork = (preferred.name, preferred.down, preferred.upBytes)
        previousNetworkTime = currentTime

        return NetworkReading(
            interface: preferred.name,
            ipv4: preferred.ipv4,
            downPerSecond: downRate,
            upPerSecond: upRate,
            totalDown: preferred.down,
            totalUp: preferred.upBytes
        )
    }

    private func sampleProcesses() {
        guard foreground else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = previousProcessTime > 0 ? max(0.05, now - previousProcessTime) : 0

        var pids = [pid_t](repeating: 0, count: 2048)
        let count = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard count > 0 else { return }
        let limit = min(Int(count), pids.count)

        var nextCPU: [Int32: (start: UInt64, total: UInt64)] = [:]
        var samples: [ProcessSample] = []
        samples.reserveCapacity(limit)

        for index in 0..<limit {
            let pid = pids[index]
            guard pid > 0 else { continue }
            var info = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                proc_pid_rusage(
                    pid,
                    RUSAGE_INFO_V4,
                    UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: rusage_info_t?.self)
                )
            }
            guard result == 0 else { continue }

            var nameBuffer = [CChar](repeating: 0, count: 256)
            let nameLength = nameBuffer.withUnsafeMutableBytes { buffer in
                proc_name(pid, buffer.baseAddress, UInt32(buffer.count))
            }
            var name = nameLength > 0 ? String(cString: nameBuffer) : ""
            if name.isEmpty {
                var pathBuffer = [CChar](repeating: 0, count: 1024)
                let pathLength = pathBuffer.withUnsafeMutableBytes { buffer in
                    proc_pidpath(pid, buffer.baseAddress, UInt32(buffer.count))
                }
                if pathLength > 0 {
                    name = URL(fileURLWithPath: String(cString: pathBuffer)).lastPathComponent
                }
            }
            guard !name.isEmpty else { continue }

            let totalCPU = info.ri_user_time &+ info.ri_system_time
            let start = info.ri_proc_start_abstime
            var cpuPercent = 0.0
            if elapsed > 0, let previous = previousProcessCPU[pid], previous.start == start,
               totalCPU >= previous.total {
                let delta = Double(totalCPU - previous.total)
                cpuPercent = delta / (elapsed * 1_000_000_000) * 100
            }
            nextCPU[pid] = (start: start, total: totalCPU)
            samples.append(ProcessSample(
                pid: pid,
                name: name,
                cpuPercent: cpuPercent,
                footprint: info.ri_phys_footprint
            ))
        }

        previousProcessCPU = nextCPU
        previousProcessTime = now

        let topCPU = samples.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(10)
        let topMemory = samples.sorted { $0.footprint > $1.footprint }.prefix(10)
        var merged: [ProcessSample] = []
        var seen = Set<Int32>()
        for sample in topCPU + topMemory where seen.insert(sample.pid).inserted {
            merged.append(sample)
        }
        DispatchQueue.main.async { [weak self] in
            self?.onProcesses?(merged)
        }
    }

    private static func sysctlString(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
        return String(cString: buffer)
    }
}
