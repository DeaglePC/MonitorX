import Foundation
import Darwin
import IOKit

// MARK: - CPU

final class CPUSampler {
    private var prev: [UInt32] = []
    private var cur: [UInt32] = []

    func sample() -> CPUStats {
        var numCPU: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPU, &info, &infoCount) == KERN_SUCCESS,
              let info else { return CPUStats() }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        let coreCount = Int(numCPU)
        let states = Int(CPU_STATE_MAX)
        let totalCount = coreCount * states
        if cur.count != totalCount {
            cur = [UInt32](repeating: 0, count: totalCount)
        }
        for i in 0..<totalCount {
            cur[i] = UInt32(bitPattern: info[i])
        }
        defer { swap(&prev, &cur) }

        var stats = CPUStats()
        guard prev.count == totalCount else { return stats }

        stats.perCore.reserveCapacity(coreCount)
        var tUser = 0.0, tSys = 0.0, tIdle = 0.0
        let userIdx = Int(CPU_STATE_USER)
        let sysIdx = Int(CPU_STATE_SYSTEM)
        let niceIdx = Int(CPU_STATE_NICE)
        let idleIdx = Int(CPU_STATE_IDLE)

        for i in 0..<coreCount {
            let base = i * states
            let u = Double(cur[base + userIdx] &- prev[base + userIdx])
            let s = Double(cur[base + sysIdx] &- prev[base + sysIdx])
            let n = Double(cur[base + niceIdx] &- prev[base + niceIdx])
            let d = Double(cur[base + idleIdx] &- prev[base + idleIdx])
            let all = u + s + n + d
            stats.perCore.append(all > 0 ? (u + s + n) / all : 0)
            tUser += u + n; tSys += s; tIdle += d
        }
        let all = tUser + tSys + tIdle
        if all > 0 {
            stats.user = tUser / all
            stats.system = tSys / all
            stats.total = (tUser + tSys) / all
        }
        var load: (Double, Double, Double) = (0, 0, 0)
        withUnsafeMutablePointer(to: &load) { ptr in
            ptr.withMemoryRebound(to: Double.self, capacity: 3) { _ = getloadavg($0, 3) }
        }
        stats.load = load
        return stats
    }
}

// MARK: - Memory

final class MemorySampler {
    let total: UInt64 = {
        var v: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &v, &size, nil, 0)
        return v
    }()

    func sample(includeDetails: Bool = true) -> MemStats {
        var s = MemStats()
        s.total = total

        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let page = UInt64(vm_kernel_page_size)
            let internalPages = UInt64(vm.internal_page_count)
            let purgeable = UInt64(vm.purgeable_count)
            s.app = (internalPages > purgeable ? internalPages - purgeable : 0) * page
            s.wired = UInt64(vm.wire_count) * page
            s.compressed = UInt64(vm.compressor_page_count) * page
            s.cached = (UInt64(vm.external_page_count) + purgeable) * page
        }

        if includeDetails {
            var swap = xsw_usage()
            var swapSize = MemoryLayout<xsw_usage>.size
            if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
                s.swapUsed = swap.xsu_used
                s.swapTotal = swap.xsu_total
            }

            var level: Int32 = 1
            var lsize = MemoryLayout<Int32>.size
            if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &lsize, nil, 0) == 0 {
                s.pressure = Int(level)
            }
        }
        return s
    }
}

// MARK: - Network

final class NetworkSampler {
    private var prevRaw: [String: (UInt32, UInt32)] = [:]
    private var prevTime: UInt64 = 0
    private var totalDown: UInt64 = 0
    private var totalUp: UInt64 = 0
    private var lastInterface: String = "—"
    private var lastIP: String = "—"

    func sample(includeIP: Bool = true) -> NetStats {
        var stats = NetStats()
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return stats }
        defer { freeifaddrs(ifap) }

        let now = DispatchTime.now().uptimeNanoseconds
        var dIn: UInt64 = 0, dOut: UInt64 = 0
        var raws: [String: (UInt32, UInt32)] = [:]
        var ipByIface: [String: String] = [:]

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            defer { ptr = p.pointee.ifa_next }
            // Fast ASCII prefix check ("en") without allocating a Swift String for every interface.
            guard let namePtr = p.pointee.ifa_name,
                  namePtr[0] == 0x65 /* 'e' */, namePtr[1] == 0x6E /* 'n' */,
                  let addr = p.pointee.ifa_addr else { continue }
            let flags = Int32(p.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }

            let family = addr.pointee.sa_family
            if family == UInt8(AF_LINK), let data = p.pointee.ifa_data {
                let name = String(cString: namePtr)
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                raws[name] = (d.ifi_ibytes, d.ifi_obytes)
            } else if includeIP && family == UInt8(AF_INET) {
                var sinAddr = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &sinAddr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: buf)
                    if !ip.hasPrefix("169.254") {
                        ipByIface[String(cString: namePtr)] = ip
                    }
                }
            }
        }

        for (name, cur) in raws {
            if let old = prevRaw[name] {
                dIn += UInt64(cur.0 &- old.0)   // wrap-safe for 32-bit counters
                dOut += UInt64(cur.1 &- old.1)
            }
        }
        if prevTime > 0 {
            let dt = Double(now - prevTime) / 1e9
            if dt > 0 {
                stats.downRate = Double(dIn) / dt
                stats.upRate = Double(dOut) / dt
            }
        }
        totalDown += dIn; totalUp += dOut
        prevRaw = raws; prevTime = now
        stats.totalDown = totalDown
        stats.totalUp = totalUp

        if includeIP {
            // Primary interface: the one that has an IPv4 address (prefer en0).
            let candidates = ipByIface.keys.sorted()
            if let iface = candidates.contains("en0") ? "en0" : candidates.first {
                lastInterface = iface
                lastIP = ipByIface[iface] ?? "—"
            } else {
                lastInterface = "—"
                lastIP = "—"
            }
        }
        stats.interface = lastInterface
        stats.ip = lastIP
        return stats
    }
}

// MARK: - Disk

final class DiskSampler {
    private var prev: (read: UInt64, write: UInt64)?
    private var prevTime: UInt64 = 0
    private var cachedVolumes: [VolumeInfo] = []
    private var lastVolumeRefresh: UInt64 = 0
    private static let volumeRefreshIntervalNs: UInt64 = 30_000_000_000   // 30s

    func invalidateVolumes() {
        lastVolumeRefresh = 0
    }

    func sample(refreshVolumes: Bool, sampleIO: Bool) -> DiskStats {
        var stats = DiskStats()
        let now = DispatchTime.now().uptimeNanoseconds

        // `mountedVolumeURLs` with `.volumeAvailableCapacityForImportantUsageKey` triggers CacheDelete XPC + IOKit.
        // Only query volumes when the UI needs them and throttle to every 30s (or on mount/unmount).
        if refreshVolumes && (cachedVolumes.isEmpty || lastVolumeRefresh == 0 || now &- lastVolumeRefresh >= Self.volumeRefreshIntervalNs) {
            cachedVolumes = Self.volumes()
            lastVolumeRefresh = now
        }
        stats.volumes = cachedVolumes

        if sampleIO {
            let io = Self.ioBytes()
            if let p = prev, prevTime > 0 {
                let dt = Double(now - prevTime) / 1e9
                if dt > 0 {
                    stats.readRate = Double(io.read &- p.read) / dt
                    stats.writeRate = Double(io.write &- p.write) / dt
                }
            }
            prev = io; prevTime = now
        } else {
            // Reset baseline when paused so resuming doesn't report an artificial spike.
            prev = nil; prevTime = 0
        }
        return stats
    }

    static func volumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey,
                                      .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeIsInternalKey, .volumeIsLocalKey]
        guard let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                               options: [.skipHiddenVolumes]) else { return [] }
        var result: [VolumeInfo] = []
        for url in urls {
            guard let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.volumeIsLocal == true,
                  let total = v.volumeTotalCapacity, total > 0 else { continue }
            let free = v.volumeAvailableCapacityForImportantUsage ?? 0
            result.append(VolumeInfo(path: url.path,
                                     name: v.volumeName ?? url.lastPathComponent,
                                     total: UInt64(total), free: UInt64(max(0, free)),
                                     isInternal: v.volumeIsInternal ?? false))
        }
        // Boot volume first.
        return result.sorted { ($0.path == "/" ? 0 : 1, $0.path) < ($1.path == "/" ? 0 : 1, $1.path) }
    }

    static func ioBytes() -> (read: UInt64, write: UInt64) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else {
            return (0, 0)
        }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0, write: UInt64 = 0
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any],
               let s = dict["Statistics"] as? [String: Any] {
                read += (s["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                write += (s["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return (read, write)
    }
}
