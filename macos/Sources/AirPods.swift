import CoreAudio
import Foundation

// Local Bluetooth snapshot. Match the Core Audio endpoint, never the first
// connected headset. Do not retain the report (addresses, serial numbers).
struct PodReport: Equatable {
    let model: Headset
    var left: Int?, right: Int?, cradle: Int?, single: Int?, firmware: String?
    var battery: Int? { [left,right].compactMap { $0 }.min() ?? single }
    static let models: [Int:Headset] = [
        0x2002:.pods1, 0x200f:.pods2, 0x2013:.pods3, 0x2019:.pods4, 0x201b:.pods4ANC,
        0x200e:.pro1, 0x2014:.pro2, 0x2024:.pro2, 0x2027:.pro3,
        0x200a:.max1, 0x201f:.max1, 0x202d:.max2, 0x2030:.pods5, 0x2036:.pods5
    ]
    static func parse(_ data: Data, output: AudioOutputDevice) -> Self? {
        guard let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let reports = json["SPBluetoothDataType"] as? [[String:Any]] else { return nil }
        func addr(_ s:String) -> String { s.lowercased().filter(\.isHexDigit) }
        let uid = addr(output.uid.components(separatedBy:":output").first ?? "")
        let devices = reports.flatMap { $0["device_connected"] as? [[String:[String:Any]]] ?? [] }.flatMap { $0 }
        let matched = devices.compactMap { pair -> [String:Any]? in
            let (name,fields) = pair
            let address = addr(fields["device_address"] as? String ?? "")
            if uid.count == 12 && address.count == 12 { return address == uid ? fields : nil }
            return name == output.name ? fields : nil
        }
        guard matched.count == 1, let info = matched.first else { return nil }
        func hex(_ key:String) -> Int? {
            guard let value = info["device_"+key] as? String else { return nil }
            return Int(value.lowercased().replacingOccurrences(of:"0x",with:""),radix:16)
        }
        guard hex("vendorID") == 0x004c, let id = hex("productID"), let model = models[id] else { return nil }
        func charge(_ suffix:String) -> Int? {
            guard let number = info["device_batteryLevel"+suffix] as? String,
                  let level = Int(number.trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"%")))),
                  (0...100).contains(level) else { return nil }
            return level
        }
        return Self(model:model, left:charge("Left"), right:charge("Right"), cradle:charge("Case"),
                    single:charge("Main") ?? charge(""), firmware:info["device_firmwareVersion"] as? String)
    }

    static func read(_ output:AudioOutputDevice) async -> Self? {
        await Task.detached(priority:.utility) {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath:"/usr/sbin/system_profiler")
            process.arguments = ["SPBluetoothDataType","-json","-timeout","8"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return Self.parse(data,output:output)
        }.value
    }
}

enum PodMode: UInt32, CaseIterable {
    case cancel = 2, ambient = 3, adaptive = 4, off = 1
    var name:String {
        switch self {
        case .cancel: bsText("Шумоподавление")
        case .ambient: bsText("Прозрачность")
        case .adaptive: bsText("Адаптивный","Adaptive")
        case .off: bsText("Выкл.")
        }
    }
    var symbol:String {
        switch self {
        case .cancel: "waveform.badge.minus"
        case .ambient: "ear.and.waveform"
        case .adaptive: "waveform.and.magnifyingglass"
        case .off: "circle.slash"
        }
    }
    init(_ mode:Listening) {
        switch mode { case .cancel:self = .cancel; case .ambient:self = .ambient; case .off:self = .off }
    }
}

// BTAudio HAL extension. These selectors are not part of Apple's documented
// contract. Require a live, writable property on the exact active endpoint.
// Mode values and mask semantics: https://github.com/raulgg/pods-control
struct PodControls: Equatable {
    let mode: PodMode
    let mask: UInt32
    let writable: Bool
    var offAvailable:Bool
    func supports(_ value:PodMode) -> Bool {
        if value == .off { return offAvailable }
        return mask & (1 << (value.rawValue - 2)) != 0
    }
    private static let current:UInt32 = 0x6c73746d // lstm
    private static let supported:UInt32 = 0x6c736d73 // lsms
    private static func address(_ key: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector:key,mScope:kAudioObjectPropertyScopeGlobal,mElement:0)
    }
    static func number(_ id: AudioDeviceID, _ key: UInt32) -> UInt32? {
        var prop = address(key), size: UInt32 = 4, value: UInt32 = 0
        guard AudioObjectHasProperty(id,&prop),
              AudioObjectGetPropertyData(id,&prop,0,nil,&size,&value) == noErr, size == 4 else { return nil }
        return value
    }
    static func read(_ out:AudioOutputDevice, allowOff:Bool = false) -> Self? {
        guard let mask = number(out.id,supported), mask & 7 != 0,
              let raw = number(out.id,current), let mode = PodMode(rawValue:raw) else { return nil }
        var prop = address(current), flag:DarwinBoolean = false
        let writable = AudioObjectIsPropertySettable(out.id,&prop,&flag) == noErr && flag.boolValue
        return Self(mode:mode,mask:mask,writable:writable,offAvailable:allowOff || mode == .off)
    }
    static func set(_ target:PodMode, outputUID:String, allowOff:Bool) async -> Self? {
        guard let out = try? AudioDevices.defaultOutput(), out.uid == outputUID,
              let initial = read(out,allowOff:allowOff), initial.writable, initial.supports(target) else { return nil }
        if initial.mode == target { return initial }
        // HAL may briefly echo the requested value and then revert. Allow a
        // single retry if still on the same endpoint and the original mode.
        for _ in 0..<2 {
            guard !Task.isCancelled, let route = try? AudioDevices.defaultOutput(),
                  route.uid == outputUID, route.id == out.id, read(route)?.mode == initial.mode else { return nil }
            var prop = address(current), value = target.rawValue
            guard AudioObjectSetPropertyData(out.id,&prop,0,nil,4,&value) == noErr else { return nil }
            var confirmations = 0
            for ms in [400,500,350] {
                do { try await Task.sleep(for:.milliseconds(ms)) } catch { return nil }
                guard let now = try? AudioDevices.defaultOutput(),now.uid == out.uid,now.id == out.id,
                      let state = read(now,allowOff:initial.offAvailable) else { return nil }
                if state.mode == target {
                    confirmations += 1
                    if confirmations >= 2 { return state }
                } else if state.mode == initial.mode { confirmations = 0 }
                else { return nil }
            }
        }
        return nil
    }
}

extension AudioOutputDevice {
    var isBluetooth:Bool {
        guard let kind = PodControls.number(id,kAudioDevicePropertyTransportType) else { return false }
        return kind == kAudioDeviceTransportTypeBluetooth || kind == kAudioDeviceTransportTypeBluetoothLE
    }
}
