import AudioToolbox
import Carbon.HIToolbox
import Core
import Foundation
import IOKit.ps
import Network
import Observation

/// 작업 표시줄 오른쪽에 보이는 맥의 소리, 배터리, 인터넷 상태
@MainActor @Observable
final class SystemStatus: NSObject {
    private(set) var battery: Int?
    private(set) var charging = false
    private(set) var online = true
    /// 소리를 조절할 수 없는 장치(HDMI 등)면 nil
    private(set) var volume: Float?
    private(set) var muted = false
    /// 지금 글자를 치면 나올 말. 한글이면 '한', 영어면 'A'
    private(set) var inputLetter: String?

    @ObservationIgnored private let monitor = NWPathMonitor()

    override init() {
        super.init()
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.online = ok }
        }
        monitor.start(queue: .main)
        // 윈도우 프로그램이 앞에 있을 때도 바로 바뀌어야 하므로, 이 앱이 활성이 아니어도 알림을 받는다.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(inputChanged), name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                                                            object: nil, suspensionBehavior: .deliverImmediately)
        refresh()
    }

    @objc private func inputChanged() { set(\.inputLetter, Self.currentInput()) }

    private static func currentInput() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        func value(_ key: CFString) -> AnyObject? { TISGetInputSourceProperty(source, key).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() } }
        let language = (value(kTISPropertyInputSourceLanguages) as? [String])?.first
        return InputLetter.of(language: language)
    }

    func refresh() {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let source = sources.first.flatMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        set(\.battery, source?[kIOPSCurrentCapacityKey] as? Int)
        set(\.charging, source?[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        set(\.volume, read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)))
        inputChanged()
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
