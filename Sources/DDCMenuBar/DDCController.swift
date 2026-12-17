import Cocoa
import Combine
import CoreGraphics
import IOKit

@MainActor
final class DDCController: ObservableObject {
    @Published var monitorName: String = "Externý monitor"
    @Published var currentInput: String = "načítam..."
    @Published var isConnected: Bool = false
    @Published var brightness: Int {
        didSet {
            UserDefaults.standard.set(brightness, forKey: "lastBrightness")
        }
    }
    @Published var volume: Int {
        didSet {
            UserDefaults.standard.set(volume, forKey: "lastVolume")
        }
    }
    @Published var autoSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoSyncEnabled, forKey: "autoSyncEnabled")
            updateBrightnessSyncTimer()
            if autoSyncEnabled && isConnected {
                syncBrightnessFromMac(force: true)
            }
        }
    }
    @Published var macBrightness: Int? = nil
    @Published var brightnessOffset: Int {
        didSet {
            UserDefaults.standard.set(brightnessOffset, forKey: "brightnessOffset")
        }
    }

    var onConnectionStateChanged: ((Bool) -> Void)?

    private let ddcPath = "/opt/homebrew/bin/ddcctl"
    private let ddcQueue = DispatchQueue(label: "com.example.ddcmenubar.ddc", qos: .utility)

    // Leading + trailing throttle so dragging & auto-sync feel instant and smooth
    private var lastBrightnessSendTime: Date = .distantPast
    private var pendingBrightnessWorkItem: DispatchWorkItem?
    private var lastVolumeSendTime: Date = .distantPast
    private var pendingVolumeWorkItem: DispatchWorkItem?
    private var preMuteVolume: Int = 50

    private var lidCheckTimer: Timer?
    private var brightnessSyncTimer: Timer?
    private var previousClamshellState: Bool?
    private var lastSyncedMacBrightness: Int?
    private var settleWorkItem: DispatchWorkItem?

    // Private DisplayServices function to read built-in Mac display brightness (0.0...1.0)
    private typealias DisplayServicesGetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private var getDisplayBrightnessFn: DisplayServicesGetBrightnessFn?

    init() {
        let savedBrightness = UserDefaults.standard.object(forKey: "lastBrightness") as? Int ?? 70
        let savedVolume = UserDefaults.standard.object(forKey: "lastVolume") as? Int ?? 50
        let savedAutoSync = UserDefaults.standard.object(forKey: "autoSyncEnabled") as? Bool ?? true
        let savedOffset = UserDefaults.standard.object(forKey: "brightnessOffset") as? Int ?? 0

        let clampedVolume = max(0, min(100, savedVolume))
        self.brightness = max(0, min(100, savedBrightness))
        self.volume = clampedVolume
        self.preMuteVolume = max(10, clampedVolume)
        self.autoSyncEnabled = savedAutoSync
        self.brightnessOffset = max(-50, min(50, savedOffset))

        if let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
           let sym = dlsym(handle, "DisplayServicesGetBrightness") {
            self.getDisplayBrightnessFn = unsafeBitCast(sym, to: DisplayServicesGetBrightnessFn.self)
        }
    }

    // MARK: - Lifecycle & Event-Driven Display Detection

    func startMonitoring() {
        setupWorkspaceObservers()
        setupDisplayHotplugObserver()
        handleScreenParametersChanged(initial: true)
    }

    func stopAllActivity() {
        stopTimers()
        pendingBrightnessWorkItem?.cancel()
        pendingVolumeWorkItem?.cancel()
        settleWorkItem?.cancel()
    }

    static func hasExternalDisplay() -> Bool {
        var count: UInt32 = 0
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return false }
        for i in 0..<Int(count) {
            if CGDisplayIsBuiltin(displays[i]) == 0 {
                return true
            }
        }
        return false
    }

    private func setupDisplayHotplugObserver() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleScreenParametersChanged(initial: false)
            }
        }
    }

    private func handleScreenParametersChanged(initial: Bool) {
        let externalPresent = Self.hasExternalDisplay()
        guard initial || externalPresent != isConnected else { return }

        isConnected = externalPresent
        onConnectionStateChanged?(externalPresent)

        if externalPresent {
            writeToLog("External display connected — activating monitoring")
            startClamshellMonitoring()
            updateBrightnessSyncTimer()

            settleWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, self.isConnected else { return }
                    self.refreshMonitorInfo()
                    if self.autoSyncEnabled {
                        self.syncBrightnessFromMac(force: true)
                    }
                }
            }
            settleWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (initial ? 0.1 : 1.0), execute: work)
        } else {
            writeToLog("No external display — entering idle low-power mode")
            stopTimers()
            pendingBrightnessWorkItem?.cancel()
            pendingVolumeWorkItem?.cancel()
            settleWorkItem?.cancel()
            lastSyncedMacBrightness = nil
        }
    }

    private func stopTimers() {
        brightnessSyncTimer?.invalidate()
        brightnessSyncTimer = nil
        lidCheckTimer?.invalidate()
        lidCheckTimer = nil
    }

    // MARK: - Automatic Mac Brightness Sync

    private func updateBrightnessSyncTimer() {
        brightnessSyncTimer?.invalidate()
        brightnessSyncTimer = nil

        guard isConnected && autoSyncEnabled else { return }

        let timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.syncBrightnessFromMac(force: false)
            }
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        brightnessSyncTimer = timer
    }

    func readBuiltInMacBrightness() -> Int? {
        guard let getFn = getDisplayBrightnessFn else { return nil }
        var count: UInt32 = 0
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return nil }

        for i in 0..<Int(count) {
            let id = displays[i]
            if CGDisplayIsBuiltin(id) != 0 {
                var value: Float = -1
                if getFn(id, &value) == 0, value >= 0, value <= 1 {
                    return Int((value * 100.0).rounded())
                }
            }
        }
        return nil
    }

    private func syncBrightnessFromMac(force: Bool) {
        guard isConnected else { return }
        guard let currentMac = readBuiltInMacBrightness() else {
            if macBrightness != nil {
                macBrightness = nil
            }
            return
        }

        if macBrightness != currentMac {
            macBrightness = currentMac
        }

        guard autoSyncEnabled else {
            lastSyncedMacBrightness = currentMac
            return
        }

        if force || lastSyncedMacBrightness != currentMac {
            lastSyncedMacBrightness = currentMac
            let target = max(0, min(100, currentMac + brightnessOffset))
            if force || target != brightness {
                brightness = target
                sendBrightnessThrottled(target)
            }
        }
    }

    func resetBrightnessOffset() {
        brightnessOffset = 0
        if autoSyncEnabled && isConnected {
            syncBrightnessFromMac(force: true)
        }
    }

    // MARK: - Manual Controls

    func setBrightnessFromUser(_ value: Int) {
        let clamped = max(0, min(100, value))
        if brightness != clamped {
            brightness = clamped
        }
        if autoSyncEnabled, let mac = macBrightness {
            brightnessOffset = max(-50, min(50, clamped - mac))
        }
        sendBrightnessThrottled(clamped)
    }

    func setVolume(_ value: Int) {
        let clamped = max(0, min(100, value))
        if clamped > 0 {
            preMuteVolume = clamped
        }
        if volume != clamped {
            volume = clamped
        }
        sendVolumeThrottled(clamped)
    }

    func toggleMute() {
        if volume > 0 {
            preMuteVolume = volume
            setVolume(0)
        } else {
            setVolume(max(10, preMuteVolume))
        }
    }

    private func sendBrightnessThrottled(_ value: Int) {
        pendingBrightnessWorkItem?.cancel()
        let now = Date()
        let minInterval: TimeInterval = 0.08
        let elapsed = now.timeIntervalSince(lastBrightnessSendTime)

        if elapsed >= minInterval {
            lastBrightnessSendTime = now
            ddcQueue.async { [weak self] in
                self?.runDDC(arguments: ["vcp", "0x10", "\(value)"], errorLabel: "brightness")
            }
        } else {
            let delay = minInterval - elapsed
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self else { return }
                    self.lastBrightnessSendTime = Date()
                    self.ddcQueue.async {
                        self.runDDC(arguments: ["vcp", "0x10", "\(value)"], errorLabel: "brightness")
                    }
                }
            }
            pendingBrightnessWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func sendVolumeThrottled(_ value: Int) {
        pendingVolumeWorkItem?.cancel()
        let now = Date()
        let minInterval: TimeInterval = 0.08
        let elapsed = now.timeIntervalSince(lastVolumeSendTime)

        if elapsed >= minInterval {
            lastVolumeSendTime = now
            ddcQueue.async { [weak self] in
                self?.runDDC(arguments: ["vcp", "0x62", "\(value)"], errorLabel: "volume")
            }
        } else {
            let delay = minInterval - elapsed
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self else { return }
                    self.lastVolumeSendTime = Date()
                    self.ddcQueue.async {
                        self.runDDC(arguments: ["vcp", "0x62", "\(value)"], errorLabel: "volume")
                    }
                }
            }
            pendingVolumeWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    func switchInput(_ code: String) {
        currentInput = code
        ddcQueue.async { [weak self] in
            guard let self = self else { return }
            self.runDDC(arguments: ["input", code], errorLabel: "switch input")
        }
    }

    func powerOff() {
        guard isConnected else { return }
        writeToLog("powerOff called")
        ddcQueue.async { [weak self] in
            guard let self = self else { return }
            self.runDDC(arguments: ["vcp", "0xD6", "0x02"], errorLabel: "power off")
            self.writeToLog("powerOff command completed")
        }
    }

    func powerOn() {
        writeToLog("powerOn called")
        let activeInput = currentInput
        ddcQueue.async { [weak self] in
            guard let self = self else { return }
            // 1. Standard DDC/CI DPMS Power On (0xD6 = 0x01)
            self.runDDC(arguments: ["vcp", "0xD6", "0x01"], errorLabel: "power on")

            // 2. Wake macOS DisplayPort link by declaring user activity (non-blocking)
            let caffeinate = Process()
            caffeinate.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            caffeinate.arguments = ["-u", "-t", "1"]
            try? caffeinate.run()

            // 3. Re-assert power on + active input (fixes Acer/DP monitors that stay in standby on a single 0xD6)
            Thread.sleep(forTimeInterval: 0.25)
            self.runDDC(arguments: ["vcp", "0xD6", "0x01"], errorLabel: "power on retry")

            if ["dp1", "dp2", "hdmi1", "hdmi2", "usbc"].contains(activeInput) {
                Thread.sleep(forTimeInterval: 0.15)
                self.runDDC(arguments: ["input", activeInput], errorLabel: "wake input")
            }

            self.writeToLog("powerOn command completed")
        }
    }

    func refreshMonitorInfo() {
        guard isConnected else { return }
        ddcQueue.async { [weak self] in
            guard let self = self else { return }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: self.ddcPath)
            process.arguments = ["list"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()

            do {
                try process.run()
                process.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                guard let output = String(data: data, encoding: .utf8) else { return }

                var parsedName: String?
                var parsedInput: String?

                for line in output.components(separatedBy: .newlines) {
                    if line.hasPrefix("display ") {
                        if let colonRange = line.range(of: ": ") {
                            let rest = String(line[colonRange.upperBound...])
                            if let serialRange = rest.range(of: ", serial") {
                                parsedName = String(rest[..<serialRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                            } else {
                                parsedName = rest.trimmingCharacters(in: .whitespaces)
                            }
                        }
                    }
                    if line.contains(" current") {
                        let parts = line.components(separatedBy: ",")
                        for part in parts where part.contains(" current") {
                            let trimmed = part.trimmingCharacters(in: .whitespaces)
                            if let name = trimmed.components(separatedBy: "=").first {
                                let clean = name
                                    .replacingOccurrences(of: "inputs:", with: "")
                                    .trimmingCharacters(in: .whitespaces)
                                if !clean.isEmpty {
                                    parsedInput = clean
                                }
                            }
                        }
                    }
                }

                Task { @MainActor in
                    if let parsedName, !parsedName.isEmpty {
                        self.monitorName = parsedName
                    }
                    if let parsedInput {
                        self.currentInput = parsedInput
                    }
                }
            } catch {
                self.writeToLog("Failed to list displays: \(error)")
            }
        }
    }

    nonisolated private func runDDC(arguments: [String], errorLabel: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ddcPath)
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            writeToLog("Failed to \(errorLabel): \(error)")
        }
    }

    private func setupWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isConnected else { return }
                self.writeToLog("🔕 willSleepNotification received")
                self.powerOff()
            }
        }
        nc.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isConnected else { return }
                self.writeToLog("🔕 willPowerOffNotification received")
                self.powerOff()
            }
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.handleScreenParametersChanged(initial: false)
                guard self.isConnected else { return }
                self.writeToLog("🔔 didWakeNotification received")
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self.powerOn()
                self.refreshMonitorInfo()
                if self.autoSyncEnabled {
                    self.syncBrightnessFromMac(force: true)
                }
            }
        }
    }

    private func startClamshellMonitoring() {
        lidCheckTimer?.invalidate()
        previousClamshellState = getClamshellState()

        let timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkClamshellState()
            }
        }
        timer.tolerance = 1.0
        RunLoop.main.add(timer, forMode: .common)
        lidCheckTimer = timer
    }

    private func checkClamshellState() {
        guard isConnected else { return }
        let currentState = getClamshellState()
        if let prev = previousClamshellState, prev != currentState {
            let prevStr = prev ? "closed" : "open"
            let currStr = currentState ? "closed" : "open"
            writeToLog("🖥️ Clamshell state changed: \(prevStr) → \(currStr)")

            if currentState {
                writeToLog("Lid closed, turning off monitor")
                powerOff()
            } else {
                writeToLog("Lid opened, turning on monitor")
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    self.powerOn()
                    if self.autoSyncEnabled {
                        self.syncBrightnessFromMac(force: true)
                    }
                }
            }
        }
        previousClamshellState = currentState
    }

    nonisolated private func getClamshellState() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMAppleRootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }

        if let prop = IORegistryEntryCreateCFProperty(
            service,
            "AppleClamshellState" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? Bool {
            return prop
        }
        return false
    }

    nonisolated func writeToLog(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium)
        let line = "[\(timestamp)] \(message)\n"
        let logURL = URL(fileURLWithPath: "/tmp/ddcmenubar.log")
        guard let data = line.data(using: .utf8) else { return }

        if FileManager.default.fileExists(atPath: logURL.path) {
            if let handle = try? FileHandle(forWritingTo: logURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            }
        } else {
            try? data.write(to: logURL)
        }
    }
}
