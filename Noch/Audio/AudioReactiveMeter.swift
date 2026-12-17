import AppKit
import CoreAudio
import Observation

@MainActor @Observable
final class AudioReactiveMeter {
    static let shared = AudioReactiveMeter()
    private(set) var levels: [Double] = [0, 0, 0, 0]
    private(set) var status = "Enable audio reaction to allow macOS system-audio access."
    private var capture: OutputAudioTap?
    private var timer: Timer?
    private var attempted = false
    private var enabled = false
    private var startedAt: TimeInterval = 0
    private var outputID = AudioObjectID(kAudioObjectUnknown)
    private var retryWhenActive = false
    private var activationObserver: NSObjectProtocol?
    private var barMotion = AudioBarMotion()

    private init() {
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.retryWhenActive else { return }
                self.retryWhenActive = false
                self.retry(playing: self.playing)
            }
        }
    }
    private var playing = false
    /// Starting a tap requests macOS's system-audio consent on first use.
    /// This also works while playback is paused, without using a microphone.
    func requestAccess() {
        if playing { retry(playing: true); return }
        let probe = OutputAudioTap()
        do {
            try probe.start()
            status = "Audio access requested. Play a song to start the reactive bars."
        } catch { status = error.localizedDescription }
        probe.stop()
    }
    func openPermissions() {
        retryWhenActive = true
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!
        if !NSWorkspace.shared.open(url) {
            _ = NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
        }
    }

    func configure(enabled: Bool, playing: Bool) {
        self.playing = playing
        if self.enabled != enabled { attempted = false }
        self.enabled = enabled
        guard enabled && playing && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            attempted = false
            capture?.stop(); capture = nil
            levels = [0, 0, 0, 0]
            barMotion = AudioBarMotion()
            timer?.invalidate(); timer = nil
            status = !enabled ? "Audio reaction is off." : (!playing ? "Waiting for music to play." : "Audio reaction is paused for Reduce Motion.")
            return
        }
        guard capture == nil, !attempted else { return }
        attempted = true
        let capture = OutputAudioTap()
        do {
            try capture.start()
            self.capture = capture
            startedAt = ProcessInfo.processInfo.systemUptime
            outputID = OutputAudioTap.defaultOutputID()
            status = "Waiting for system-audio samples…"
            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard let capture = self.capture else { return }
                    if OutputAudioTap.defaultOutputID() != self.outputID {
                        self.retry(playing: true)
                        return
                    }
                    let reading = capture.reading()
                    let now = ProcessInfo.processInfo.systemUptime
                    let next = now - reading.updatedAt < 0.5 ? reading.levels : [0, 0, 0, 0]
                    self.levels = self.barMotion.update(bands: next)
                    if now - reading.audibleAt < 2 {
                        self.status = "Receiving system audio. Bars are reacting to the sound."
                    } else if now - self.startedAt > 3 {
                        self.status = now - reading.updatedAt >= 0.5
                            ? "No audio samples received. Allow Noch in System Audio Recording, then retry."
                            : "Receiving silence. If music is audible, allow Noch in System Audio Recording, then retry."
                    }
                }
            }
        } catch { capture.stop(); status = error.localizedDescription }
    }
    func retry(playing: Bool) {
        timer?.invalidate(); timer = nil
        capture?.stop(); capture = nil
        levels = [0, 0, 0, 0]
        barMotion = AudioBarMotion()
        attempted = false
        configure(enabled: enabled, playing: playing)
    }
}

private struct TapFailure: LocalizedError {
    let operation: String
    let code: OSStatus
    var errorDescription: String? { "\(operation) failed (\(code)). Check System Settings → Privacy & Security → Screen & System Audio Recording, then retry." }
}

/// Only system output is tapped. No microphone, output routing/muting or disk writes.
private final class OutputAudioTap: @unchecked Sendable {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var io: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "Noch.output-spectrum", qos: .userInteractive)
    private let lock = NSLock()
    private var bands = [Double](repeating: 0, count: 4)
    private var sampleRate: Double = 48000
    private var lastUpdate: TimeInterval = 0
    private var updatedAt: TimeInterval = 0
    private var audibleAt: TimeInterval = 0
    func reading() -> (levels: [Double], updatedAt: TimeInterval, audibleAt: TimeInterval) {
        lock.lock(); defer { lock.unlock() }; return (bands, updatedAt, audibleAt)
    }
    static func defaultOutputID() -> AudioObjectID {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var result = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &result)
        return result
    }
    func start() throws {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.name = "Noch Audio Reaction"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap), "System audio access")
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format), "Reading output format")
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, format.mSampleRate > 0 else { throw TapFailure(operation: "Unsupported output audio format", code: -1) }
        sampleRate = format.mSampleRate
        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Noch Private Audio Meter",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]
        ]
        try check(AudioHardwareCreateAggregateDevice(composition as CFDictionary, &device), "Creating private audio meter")
        try check(AudioDeviceCreateIOProcIDWithBlock(&io, device, queue) { [weak self] _, input, _, _, _ in self?.consume(input) }, "Connecting output meter")
        try check(AudioDeviceStart(device, io), "Starting output meter")
    }
    private func consume(_ data: UnsafePointer<AudioBufferList>) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastUpdate >= 0.045 else { return }; lastUpdate = now
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: data))
        guard let buffer = buffers.first, let raw = buffer.mData else { return }
        let channels = max(1, Int(buffer.mNumberChannels))
        let count = min(1024, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels)
        guard count >= 32 else { return }
        let samples = raw.assumingMemoryBound(to: Float.self)
        let result = [160.0, 600, 2400, 8000].map { frequency -> Double in
            let coefficient = 2 * cos(2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate)
            var first = 0.0, second = 0.0
            for frame in 0..<count {
                let sample = Double(samples[frame * channels])
                let window = 0.5 - 0.5 * cos(2 * Double.pi * Double(frame) / Double(count - 1))
                let next = (sample.isFinite ? sample : 0) * window + coefficient * first - second
                second = first; first = next
            }
            let power = max(0, first * first + second * second - coefficient * first * second)
            let amplitude = sqrt(power) / Double(count)
            return max(0, min(1, (20 * log10(max(amplitude, 0.000001)) + 65) / 55))
        }
        let audible = (0..<count).contains { abs(samples[$0 * channels]) > 0.00001 }
        lock.lock()
        bands = result; updatedAt = now
        if audible { audibleAt = now }
        lock.unlock()
    }
    func stop() {
        if device != kAudioObjectUnknown {
            if let io { AudioDeviceStop(device, io); AudioDeviceDestroyIOProcID(device, io) }
            io = nil
            AudioHardwareDestroyAggregateDevice(device); device = AudioObjectID(kAudioObjectUnknown)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = AudioObjectID(kAudioObjectUnknown) }
    }
    private func check(_ result: OSStatus, _ operation: String) throws {
        if result != noErr { throw TapFailure(operation: operation, code: result) }
    }
    deinit { stop() }
}
