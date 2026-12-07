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
    func add(_ rms: Double) { self.lock.withLock { self.buffers += 1; self.peak = max(self.peak, rms) } }
    var snapshot: (Int, Double) { self.lock.withLock { (self.buffers, self.peak) } }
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
        { buffer, _ in counter.add(TalkAudioLevel.rms(buffer: buffer)) }
    }

    @Test func `raw engine`() async throws {
        guard Self.env["MIC_PROOF"] == "1", Self.env["MIC_PROOF_DIAG"] == "1" else { return }
        let variant = Self.env["MIC_PROOF_DIAG_VARIANT"] ?? "default"
        let selected = Self.env["MIC_PROOF_SELECTED_UID"] ?? ""
        let defaultUID = AudioInputDeviceObserver.defaultInputDeviceUID() ?? "nil"
        var fields: [String: Any] = ["check": "raw", "variant": variant, "label": Self.env["MIC_PROOF_DIAG_LABEL"] ?? "", "defaultInput": defaultUID]
        let engine = AVAudioEngine()
        let input = engine.inputNode
        fields["deviceBefore"] = Self.currentDevice(input)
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
        fields["deviceAfter"] = Self.currentDevice(input)
        fields["inFormatAfter"] = Self.describe(input.inputFormat(forBus: 0))
        let format = input.outputFormat(forBus: 0)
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
            try await Task.sleep(for: .milliseconds(500))
        } catch {
            fields["startError"] = "\(error)"
        }
        input.removeTap(onBus: 0)
        engine.stop()
        let (buffers, peak) = counter.snapshot
        fields["buffers"] = buffers
        fields["peakRMS"] = peak
        let data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        print("[mic-diag] \(String(decoding: data, as: UTF8.self))")
    }
}
