import Foundation

/// Turns the macOS "Grayscale" color filter on and off (the same switch as
/// System Settings › Accessibility › Display › Color filters). Uses the private
/// UniversalAccess framework; if Apple removes it, these calls quietly do nothing.
enum Grayscale {
    private typealias SetFn = @convention(c) (Bool) -> Void
    private typealias GetFn = @convention(c) () -> Bool

    private static let handle = dlopen("/System/Library/PrivateFrameworks/UniversalAccess.framework/UniversalAccess", RTLD_NOW)
    private static let setFn: SetFn? = handle.flatMap { dlsym($0, "UAGrayscaleSetEnabled") }.map { unsafeBitCast($0, to: SetFn.self) }
    private static let getFn: GetFn? = handle.flatMap { dlsym($0, "UAGrayscaleIsEnabled") }.map { unsafeBitCast($0, to: GetFn.self) }

    static var available: Bool { setFn != nil && getFn != nil }
    static var isOn: Bool { getFn?() ?? false }
    static func set(_ on: Bool) { setFn?(on) }
}
