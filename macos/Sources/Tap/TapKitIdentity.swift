import Foundation

/// Logger subsystem for the whole package.
let tapKitLogSubsystem = "local.blankworld.BlankSound"

/// Names CoreAudioTapKit uses when creating its process tap and aggregate device.
/// Consumers who ship two tap-based apps side by side can fork these.
enum TapKitIdentity {
    static let tapName = "BlankSound"
    static let aggregateDeviceName = "BlankSound Studio"
    static let aggregateDeviceUIDPrefix = "local.blankworld.BlankSound.CATap"
}
