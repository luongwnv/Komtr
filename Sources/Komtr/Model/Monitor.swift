import Foundation
import Observation
import SwiftUI

@Observable
final class Monitor {
    static let shared = Monitor()

    var cpu = CPUSnapshot()
    var memory = MemorySnapshot()
    var disk = DiskSnapshot()
    var net = NetSnapshot()
    var gpu = GPUSnapshot()
    var power = PowerSnapshot()
    var sensors: [SensorReading] = []
    var processes: [ProcInfo] = []
    var loadAverage: [Double] = [0, 0, 0]
    var uptime: TimeInterval = 0
    var tick: Int = 0
    var cpuTemp: Double?
    var bluetooth: [BTDevice] = []

    var cpuHistory = History(capacity: 90)
    var userHistory = History(capacity: 90)
    var systemHistory = History(capacity: 90)
    var memHistory = History(capacity: 90)
    var readHistory = History(capacity: 90)
    var writeHistory = History(capacity: 90)
    var inHistory = History(capacity: 90)
    var outHistory = History(capacity: 90)
    var gpuHistory = History(capacity: 90)
    var powerHistory = History(capacity: 90)
    var tempHistory = History(capacity: 90)
    var coreHistory: [History] = []

    var paused = false

    @ObservationIgnored private let queue = DispatchQueue(label: "monitor.sample", qos: .utility)
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private let cpuSampler = CPUSampler()
    @ObservationIgnored private let diskSampler = DiskSampler()
    @ObservationIgnored private let netSampler = NetSampler()
    @ObservationIgnored private let procSampler = ProcessSampler()
    @ObservationIgnored private let sensorSampler = SensorSampler()
    @ObservationIgnored private let energySampler = EnergySampler()
    @ObservationIgnored private let btReader = BluetoothReader()
    @ObservationIgnored private var currentInterval: Double = 0
    @ObservationIgnored private var slowCounter = 0

    var coreKinds: [CoreKind] { cpuSampler.kinds }

    func start(interval: Double) {
        guard interval != currentInterval || timer == nil else { return }
        currentInterval = interval
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(100))
        t.setEventHandler { [weak self] in self?.sampleNow() }
        timer = t
        t.resume()
    }

    private func sampleNow() {
        if paused { return }
        let cpu = cpuSampler.sample()
        let mem = MemorySampler.sample()
        let disk = diskSampler.sample()
        let net = netSampler.sample()
        let gpu = GPUSampler.sample()
        let procs = procSampler.sample()
        let energy = energySampler.sample()
        let groups = ProcessSampler.groupByApp(procs)
        slowCounter += 1
        let readSlow = slowCounter % 3 == 1
        let sensors = readSlow ? sensorSampler.sample() : nil
        let battery = readSlow ? BatterySampler.sample() : nil
        let bt = readSlow ? btReader.read() : nil
        let load = Sys.loadAverage
        let uptime = Date().timeIntervalSince(Sys.bootTime)
        let thermal = ProcessInfo.processInfo.thermalState

        DispatchQueue.main.async { [self] in
            self.cpu = cpu
            self.memory = mem
            self.disk = disk
            self.net = net
            self.gpu = gpu
            self.processes = procs
            self.appGroups = groups
            self.loadAverage = load
            self.uptime = uptime
            var p = self.power
            if let battery { p.battery = battery }
            if let energy {
                p.cpuWatts = energy.cpu; p.gpuWatts = energy.gpu; p.aneWatts = energy.ane; p.dramWatts = energy.dram
            }
            p.thermal = thermal
            self.power = p
            if let bt, bt != self.bluetooth { self.bluetooth = bt }
            if let sensors {
                self.sensors = sensors
                self.cpuTemp = SensorSampler.processorTemp(sensors)
            }
            cpuHistory.push(cpu.total)
            userHistory.push(cpu.user)
            systemHistory.push(cpu.system)
            memHistory.push(mem.usedFraction)
            readHistory.push(disk.readRate)
            writeHistory.push(disk.writeRate)
            inHistory.push(net.inRate)
            outHistory.push(net.outRate)
            gpuHistory.push(gpu.device)
            powerHistory.push(p.socWatts ?? p.battery.systemPowerIn ?? 0)
            tempHistory.push(cpuTemp ?? 0)
            if coreHistory.count != cpu.perCore.count {
                coreHistory = cpu.perCore.map { _ in History(capacity: 40) }
            }
            for (i, v) in cpu.perCore.enumerated() { coreHistory[i].push(v) }
            tick += 1
        }
    }

    var appGroups: [AppGroup] = []
    var threadCount: Int { processes.reduce(0) { $0 + $1.threads } }
}
