import AudioToolbox
import Foundation
import IOKit.ps
import Network
import Observation

/// 작업 표시줄 오른쪽에 보이는 맥의 소리, 배터리, 인터넷 상태
@MainActor @Observable
final class SystemStatus {
    private(set) var battery: Int?
    private(set) var charging = false
    private(set) var online = true
    /// 소리를 조절할 수 없는 장치(HDMI 등)면 nil
    private(set) var volume: Float?
    private(set) var muted = false

    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.online = ok }
        }
        monitor.start(queue: .main)
        refresh()
    }

    func refresh() {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let source = sources.first.flatMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        set(\.battery, source?[kIOPSCurrentCapacityKey] as? Int)
        set(\.charging, source?[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        set(\.volume, read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)))
        set(\.muted, read(kAudioDevicePropertyMute, UInt32(0)) == 1)
    }

    func setVolume(_ value: Float) {
        write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(value))
        if muted, value > 0 { write(kAudioDevicePropertyMute, UInt32(0)) }
        refresh()
    }

    func toggleMute() {
        write(kAudioDevicePropertyMute, UInt32(muted ? 0 : 1))
        refresh()
    }

    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<SystemStatus, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    private var device: AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    private func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private func read<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        guard let device else { return nil }
        var address = address(selector), value = initial, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func write<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ value: T) {
        guard let device else { return }
        var address = address(selector), value = value
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }
}
