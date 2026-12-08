// Temporary diagnostics for openclaw#206060: isolate whether AVAudioEngine delivers input
// after kAudioOutputUnitProperty_CurrentDevice is switched away from the system default.
import AudioToolbox
import AVFoundation
import Foundation
import OpenClawKit
import Testing
@testable import OpenClaw

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var buffers = 0
    private var peak = 0.0
    private var channelPeaks: [Float] = []
    func add(_ rms: Double) { self.lock.withLock { self.buffers += 1; self.peak = max(self.peak, rms) } }
    func addChannels(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData else { return }
        let channels = Int(buffer.format.channelCount)
        let frames = Int(buffer.frameLength)
        let stride = buffer.stride
        var peaks = [Float](repeating: 0, count: channels)
        for channel in 0..<channels {
            let samples = data[buffer.format.isInterleaved ? 0 : channel]
            for frame in 0..<frames {
                let index = buffer.format.isInterleaved ? frame * stride + channel : frame
                peaks[channel] = max(peaks[channel], abs(samples[index]))
            }
        }
        self.lock.withLock {
            if self.channelPeaks.count < channels { self.channelPeaks += [Float](repeating: 0, count: channels - self.channelPeaks.count) }
            for channel in 0..<channels { self.channelPeaks[channel] = max(self.channelPeaks[channel], peaks[channel]) }
        }
    }
    var snapshot: (Int, Double) { self.lock.withLock { (self.buffers, self.peak) } }
    var peaks: [Double] { self.lock.withLock { self.channelPeaks.map { (Double($0) * 1000).rounded() / 1000 } } }
}

@Suite(.serialized)
@MainActor
struct RawEngineBindingDiagnostics {
    static let env = ProcessInfo.processInfo.environment

    static func describe(_ format: AVAudioFormat) -> String {
        "\(format.channelCount)ch@\(Int(format.sampleRate))"
    }

    static func currentDevice(_ input: AVAudioInputNode) -> String {
        guard let unit = input.audioUnit else { return "no-unit" }
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, &size)
        return status == noErr ? "\(id)" : "err\(status)"
    }

    fileprivate nonisolated static func tapBlock(_ counter: Counter) -> AVAudioNodeTapBlock {
        { buffer, _ in
            counter.add(TalkAudioLevel.rms(buffer: buffer))
            counter.addChannels(buffer)
        }
    }

    static func deviceInfo(_ id: AudioObjectID) -> String {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let nameStatus = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name)
        var rate = Float64(0)
        size = UInt32(MemoryLayout<Float64>.size)
        address.mSelector = kAudioDevicePropertyNominalSampleRate
        let rateStatus = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &rate)
        let label = nameStatus == noErr ? (name?.takeRetainedValue() as String? ?? "?") : "err\(nameStatus)"
        return "\(id):\(label)@\(rateStatus == noErr ? Int(rate) : -1)"
    }

    static func currentDeviceID(_ input: AVAudioInputNode) -> AudioObjectID {
        guard let unit = input.audioUnit else { return 0 }
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        _ = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, &size)
        return id
    }

    @Test func `raw engine`() async throws {
        guard Self.env["MIC_PROOF"] == "1", Self.env["MIC_PROOF_DIAG"] == "1" else { return }
        let variant = Self.env["MIC_PROOF_DIAG_VARIANT"] ?? "default"
        let selected = Self.env["MIC_PROOF_SELECTED_UID"] ?? ""
        let defaultUID = AudioInputDeviceObserver.defaultInputDeviceUID() ?? "nil"
        var fields: [String: Any] = ["check": "raw", "variant": variant, "label": Self.env["MIC_PROOF_DIAG_LABEL"] ?? "", "defaultInput": defaultUID]
        let engine = AVAudioEngine()
        let input = engine.inputNode
        fields["deviceBefore"] = Self.deviceInfo(Self.currentDeviceID(input))
        fields["inFormatBefore"] = Self.describe(input.inputFormat(forBus: 0))
        fields["outFormatBefore"] = Self.describe(input.outputFormat(forBus: 0))
        if variant.hasPrefix("bind") {
            let uid = variant == "bind-default" ? defaultUID : selected
            fields["targetDevice"] = AudioInputDeviceObserver.inputDeviceID(forUID: uid).map { "\($0)" } ?? "nil"
            let resolved = AudioInputDeviceObserver.bindSelectedInputIfNeeded(
                AudioInputDeviceObserver.resolveSelection(uid), to: input,
                logger: .init(subsystem: "ai.openclaw", category: "proof"), context: "proof")
            fields["resolved"] = resolved.resolvedUID ?? "nil"
        }
        fields["deviceAfter"] = Self.deviceInfo(Self.currentDeviceID(input))
        let hardware = input.inputFormat(forBus: 0)
        fields["inFormatAfter"] = Self.describe(hardware)
        fields["outFormatBind"] = Self.describe(input.outputFormat(forBus: 0))
        if variant.hasSuffix("+reset") {
            engine.reset()
        }
        if variant.hasSuffix("+uninit"), let unit = input.audioUnit {
            fields["uninit"] = "\(AudioUnitUninitialize(unit))/\(AudioUnitInitialize(unit))"
        }
        if variant.contains("+asbd"), let unit = input.audioUnit,
           let client = AVAudioFormat(
               standardFormatWithSampleRate: hardware.sampleRate,
               channels: variant.hasSuffix("+asbd-hwch") ? hardware.channelCount : input.outputFormat(forBus: 0).channelCount)
        {
            var asbd = client.streamDescription.pointee
            fields["asbd"] = "\(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &asbd, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)))"
        }
        var format = input.outputFormat(forBus: 0)
        if variant.hasSuffix("+hwtap"),
           let client = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channels: format.channelCount)
        {
            format = client
        }
        fields["outFormatAfter"] = Self.describe(format)
        let counter = Counter()
        // The tap runs on the render thread; build it outside MainActor isolation.
        input.installTap(onBus: 0, bufferSize: 2048, format: format, block: Self.tapBlock(counter))
        if variant.hasSuffix("+connect") {
            engine.mainMixerNode.outputVolume = 0
            engine.connect(input, to: engine.mainMixerNode, format: format)
        }
        engine.prepare()
        do {
            try engine.start()
            fields["running"] = engine.isRunning
            try await Task.sleep(for: .milliseconds(300))
            let say = Process()
            say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            say.arguments = ["-a", Self.env["MIC_PROOF_SAY_DEVICE"] ?? "", "Hey OpenClaw, diagnostics."]
            try say.run()
            say.waitUntilExit()
            fields["sayStatus"] = say.terminationStatus
            try await Task.sleep(for: .milliseconds(500))
        } catch {
            fields["startError"] = "\(error)"
        }
        input.removeTap(onBus: 0)
        engine.stop()
        let (buffers, peak) = counter.snapshot
        fields["buffers"] = buffers
        fields["peakRMS"] = peak
        fields["channelPeaks"] = counter.peaks
        let data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        print("[mic-diag] \(String(decoding: data, as: UTF8.self))")
    }
}
