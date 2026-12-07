// How the fixed callers start the shared capture paths: the Settings selection is forwarded.
@testable import OpenClaw

enum MicProofCallSites {
    static let variant = "fixed"

    static func startMeter(
        _ monitor: MicLevelMonitor,
        selectedUID: String?,
        onLevel: @MainActor @Sendable @escaping (Double) -> Void) async throws
    {
        try await monitor.start(inputUID: selectedUID, onLevel: onLevel)
    }

    static func startCapture(
        _ capture: SpeechCaptureResources,
        selectedUID: String?,
        onAudioLevel: @escaping @Sendable (Double) -> Void,
        onUpdate: @escaping @Sendable (SpeechCaptureResources.Update) -> Void) throws
    {
        try capture.start(localeID: "en-US", inputUID: selectedUID, onAudioLevel: onAudioLevel, onUpdate: onUpdate)
    }
}
