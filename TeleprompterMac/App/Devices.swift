import AVFoundation
import CoreAudio
import SwiftUI

/// The cameras and microphones connected to this Mac.
@MainActor
final class Devices: ObservableObject {
    @Published private(set) var cameras: [AVCaptureDevice] = []
    @Published private(set) var microphones: [AVCaptureDevice] = []
    private var observers: [NSObjectProtocol] = []
    private var defaultMicrophoneListener: AudioObjectPropertyListenerBlock?
    private nonisolated static var defaultMicrophone: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
    }

    init() {
        refresh()
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        // The Mac can switch microphones by itself, for example when AirPods are put in.
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        var address = Self.defaultMicrophone
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        defaultMicrophoneListener = listener
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        if let defaultMicrophoneListener {
            var address = Self.defaultMicrophone
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, defaultMicrophoneListener)
        }
    }

    private func refresh() {
        cameras = Self.allCameras()
        microphones = Self.allMicrophones()
    }

    /// The chosen camera, or the Mac's own if that one isn't connected.
    nonisolated static func camera(withID id: String?) -> AVCaptureDevice? {
        let all = allCameras()
        return all.first { $0.uniqueID == id } ?? all.first { $0.deviceType == .builtInWideAngleCamera } ?? all.first
    }

    nonisolated static func microphone(withID id: String?) -> AVCaptureDevice? {
        allMicrophones().first { $0.uniqueID == id } ?? AVCaptureDevice.default(for: .audio)
    }

    private nonisolated static func allCameras() -> [AVCaptureDevice] {
        find([.builtInWideAngleCamera, .external, .continuityCamera], .video)
    }

    private nonisolated static func allMicrophones() -> [AVCaptureDevice] {
        find([.microphone, .external], .audio)
    }

    private nonisolated static func find(_ types: [AVCaptureDevice.DeviceType], _ media: AVMediaType) -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: media, position: .unspecified).devices
    }
}
