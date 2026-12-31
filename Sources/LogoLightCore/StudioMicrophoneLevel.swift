import AVFoundation
import Foundation

public enum StudioMicrophoneError: LocalizedError {
    case permission, unavailable
    public var errorDescription: String? {
        switch self {
        case .permission: "Microphone permission is required. Allow GlowLogoStudio under System Settings › Privacy & Security › Microphone."
        case .unavailable: "The selected microphone could not be opened."
        }
    }
}

/// An input tap only: microphone samples are reduced to levels and dropped. Never connected to
/// the speaker. The engine is only started by the selected Sound effect, with explicit OS permission.
@MainActor
final class StudioMicrophoneLevel: SoundLevelSource {
    private var engine: AVAudioEngine?
    private let meter: SharedMeter

    init(configuration: StudioSoundConfiguration) {
        meter = SharedMeter(configuration: configuration)
    }

    var loudness: Double { meter.loudness }

    func start() throws {
        guard engine == nil else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw StudioMicrophoneError.permission }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.channelCount <= 64, format.sampleRate > 0,
              format.commonFormat == .pcmFormatFloat32 else { throw StudioMicrophoneError.unavailable }
        let meter = self.meter
        let rate = format.sampleRate
        meter.reset()
        input.installTap(onBus: 0, bufferSize: 512, format: format) { @Sendable buffer, _ in
            meter.add(buffer.audioBufferList, sampleRate: rate)
        }
        do {
            engine.prepare()
            try engine.start()
            self.engine = engine
        } catch {
            input.removeTap(onBus: 0)
            engine.stop()
            throw StudioMicrophoneError.unavailable
        }
    }

    func stop() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        meter.reset()
    }
}

/// Existing callers needn't know about sources. Switching input stops the old tap first, even when
/// the animator keeps its source between successive resumes. Settings are reloaded only on start.
@available(macOS 14.2, *)
@MainActor
final class StudioSoundRouter: SoundLevelSource {
    private var active: SoundLevelSource?
    private var configuration: StudioSoundConfiguration?
    var loudness: Double { active?.loudness ?? 0 }

    func start() throws {
        let requested = StudioSoundConfiguration.load()
        if active != nil && configuration == requested { return }
        stop()
        let next: SoundLevelSource
        switch requested.input {
        case .system: next = SystemAudioLevel(configuration: requested)
        case .microphone: next = StudioMicrophoneLevel(configuration: requested)
        }
        do {
            try next.start()
            active = next
            configuration = requested
        } catch {
            next.stop()
            throw error
        }
    }

    func stop() {
        active?.stop()
        active = nil
        configuration = nil
    }
}
