// Temporary proof for openclaw#206060. Runs on a disposable GitHub-hosted Mac with two
// BlackHole virtual inputs: the system default stays silent and `say` speaks only into the
// selected input. MicProofCallSites is swapped per run to match how main and the fix call
// the shared capture paths. Not part of the PR.
import AVFoundation
import Foundation
import Testing
@testable import OpenClaw

private final class PeakBox: @unchecked Sendable {
    private let lock = NSLock()
    private var peak = 0.0
    private var count = 0
    private var transcript = ""
    func add(_ value: Double) { self.lock.withLock { self.peak = max(self.peak, value); self.count += 1 } }
    func text(_ value: String?) { if let value, !value.isEmpty { self.lock.withLock { self.transcript = value } } }
    var snapshot: (Double, Int, String) { self.lock.withLock { (self.peak, self.count, self.transcript) } }
}

@Suite(.serialized)
@MainActor
struct SelectedMicrophoneProofTests {
    static let env = ProcessInfo.processInfo.environment
    static var enabled: Bool { env["MIC_PROOF"] == "1" }
    static var selectedUID: String { env["MIC_PROOF_SELECTED_UID"] ?? "" }
    static var sayDevice: String { env["MIC_PROOF_SAY_DEVICE"] ?? "" }
    static let phrase = "Hey OpenClaw, this is the selected microphone speaking."

    static func speakRepeatedly(seconds: Double) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            let say = Process()
            say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            say.arguments = ["-a", sayDevice, phrase]
            try? say.run()
            while say.isRunning, Date() < deadline { try? await Task.sleep(for: .milliseconds(50)) }
            if say.isRunning { say.terminate() }
        }
    }

    static func record(_ fields: [String: Any]) {
        var fields = fields
        fields["variant"] = MicProofCallSites.variant
        fields["scenario"] = env["MIC_PROOF_SCENARIO"] ?? ""
        let data = try! JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        let line = String(decoding: data, as: UTF8.self)
        print("[mic-proof] \(line)")
        if let path = env["MIC_PROOF_OUT"], let handle = FileHandle(forWritingAtPath: path) ?? {
            FileManager.default.createFile(atPath: path, contents: nil)
            return FileHandle(forWritingAtPath: path)
        }() {
            handle.seekToEndOfFile()
            handle.write(Data((line + "\n").utf8))
            try? handle.close()
        }
    }

    @Test func `environment`() {
        guard Self.enabled else { return }
        Self.record([
            "check": "environment",
            "micAuth": AVCaptureDevice.authorizationStatus(for: .audio).rawValue,
            "defaultInput": AudioInputDeviceObserver.defaultInputDeviceUID() ?? "nil",
            "selected": Self.selectedUID,
            "selectedAlive": AudioInputDeviceObserver.resolveSelection(Self.selectedUID).shouldBindSelectedDevice,
        ])
    }

    @Test(arguments: ["selected", "none"])
    func `mic meter`(selection: String) async throws {
        guard Self.enabled else { return }
        let uid = selection == "selected" ? Self.selectedUID : nil
        let box = PeakBox()
        let monitor = MicLevelMonitor()
        do {
            try await MicProofCallSites.startMeter(monitor, selectedUID: uid) { box.add($0) }
        } catch {
            Self.record(["check": "meter", "selection": selection, "error": error.localizedDescription])
            return
        }
        try await Task.sleep(for: .milliseconds(500))
        await Self.speakRepeatedly(seconds: 5)
        try await Task.sleep(for: .milliseconds(300))
        await monitor.stop()
        let (peak, count, _) = box.snapshot
        Self.record(["check": "meter", "selection": selection, "peak": peak, "updates": count])
    }

    @Test(arguments: ["selected", "none"])
    func `speech capture`(selection: String) async throws {
        guard Self.enabled, Self.env["MIC_PROOF_SPEECH"] == "1" else { return }
        let uid = selection == "selected" ? Self.selectedUID : nil
        let box = PeakBox()
        let capture = SpeechCaptureResources(mode: .pushToTalk)
        do {
            try MicProofCallSites.startCapture(
                capture, selectedUID: uid,
                onAudioLevel: { box.add($0) },
                onUpdate: { box.text($0.transcript) })
        } catch {
            Self.record(["check": "speech", "selection": selection, "error": error.localizedDescription])
            return
        }
        try await Task.sleep(for: .milliseconds(500))
        await Self.speakRepeatedly(seconds: 6)
        capture.finishAudio()
        try await Task.sleep(for: .seconds(2))
        capture.stop()
        let (peak, count, transcript) = box.snapshot
        Self.record(["check": "speech", "selection": selection, "peakRMS": peak, "buffers": count, "transcript": transcript])
    }
}
