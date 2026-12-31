//
//  NetworkSpeedMonitor.swift
//  通过 getifaddrs 读取各网卡的收发字节数，按采样间隔换算成实时速率。
//

import Foundation
import Darwin

struct NetworkSpeed: Equatable {
    var download: Double = 0   // 字节/秒
    var upload: Double = 0     // 字节/秒
}

final class NetworkSpeedMonitor: ObservableObject {

    static let shared = NetworkSpeedMonitor()

    @Published private(set) var speed = NetworkSpeed()

    private var timer: Timer?
    private var lastRx: Double = -1
    private var lastTx: Double = -1
    private var lastSampleTime: TimeInterval = 0
    private(set) var isRunning = false

    private init() {}

    // MARK: - 生命周期

    func start() {
        guard !isRunning else { return }
        isRunning = true
        lastRx = -1
        lastTx = -1
        lastSampleTime = 0
        sample()

        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.sample()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isRunning = false
    }

    // MARK: - 采样

    private func sample() {
        let now = Date().timeIntervalSinceReferenceDate
        let bytes = Self.readInterfaceBytes()

        defer {
            lastRx = bytes.rx
            lastTx = bytes.tx
            lastSampleTime = now
        }

        // 第一次只作为基准，不输出速度
        guard lastRx >= 0, lastSampleTime > 0 else { return }

        // 间隔做上下限保护：太短的抖动、太长（后台被挂起）都按边界处理
        let delta = min(max(now - lastSampleTime, 0.15), 2.0)
        let download = (bytes.rx - lastRx) / delta
        let upload = (bytes.tx - lastTx) / delta

        speed = NetworkSpeed(download: max(download, 0), upload: max(upload, 0))
    }

    // MARK: - 网卡字节数

    static func readInterfaceBytes() -> (rx: Double, tx: Double) {
        var rx: Double = 0
        var tx: Double = 0

        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return (0, 0) }
        defer { freeifaddrs(list) }

        var cursor: UnsafeMutablePointer<ifaddrs> = first
        while true {
            let interface = cursor.pointee

            if let addr = interface.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let data = interface.ifa_data,
               let namePointer = interface.ifa_name {

                let name = String(cString: namePointer)
                if isCountedInterface(name) {
                    let info = data.assumingMemoryBound(to: if_data.self).pointee
                    rx += Double(info.ifi_ibytes)
                    tx += Double(info.ifi_obytes)
                }
            }

            guard let next = interface.ifa_next else { break }
            cursor = next
        }

        return (rx, tx)
    }

    /// 只统计真实上网通道：Wi-Fi(en0)、蜂窝(pdp_ipX)、隧道类(utun/ipsec)
    private static func isCountedInterface(_ name: String) -> Bool {
        if name.hasPrefix("lo") { return false }        // 本机回环
        if name.hasPrefix("awdl") { return false }      // AirDrop / 隔空投送
        if name.hasPrefix("llw") { return false }       // 低功耗直连
        if name.hasPrefix("gif") || name.hasPrefix("stf") { return false }
        return name.hasPrefix("en")
            || name.hasPrefix("pdp_ip")
            || name.hasPrefix("utun")
            || name.hasPrefix("ipsec")
    }
}
