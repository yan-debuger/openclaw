// How main's callers start the shared capture paths: the Settings selection is never passed.
@testable import OpenClaw

enum MicProofCallSites {
    static let variant = "main"

    static func startMeter(
        _ monitor: MicLevelMonitor,
        selectedUID _: String?,
        onLevel: @MainActor @Sendable @escaping (Double) -> Void) async throws
    {
        try await monitor.start(onLevel: onLevel)
    }

    static func startCapture(
        _ capture: SpeechCaptureResources,
        selectedUID _: String?,
        onAudioLevel: @escaping @Sendable (Double) -> Void,
        onUpdate: @escaping @Sendable (SpeechCaptureResources.Update) -> Void) throws
    {
        try capture.start(localeID: "en-US", onAudioLevel: onAudioLevel, onUpdate: onUpdate)
    }
}
