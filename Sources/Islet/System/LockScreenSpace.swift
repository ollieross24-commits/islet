import AppKit

/// Shows a window above the lock screen through the private SkyLight framework.
/// Apple offers no public way to do this, so every symbol is optional and failure is quiet.
@MainActor
final class LockScreenSpace {
    static let shared = LockScreenSpace()

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    /// The level Notification Center uses while the screen is locked.
    private static let level: Int32 = 400

    private var connection: Int32 = 0
    private var space: Int32 = 0
    private var addWindows: AddWindows?

    var isAvailable: Bool { addWindows != nil }

    private init() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let mainConnection = dlsym(handle, "SLSMainConnectionID"),
              let spaceCreate = dlsym(handle, "SLSSpaceCreate"),
              let setLevel = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
              let showSpaces = dlsym(handle, "SLSShowSpaces"),
              let add = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return }
        connection = unsafeBitCast(mainConnection, to: MainConnection.self)()
        space = unsafeBitCast(spaceCreate, to: SpaceCreate.self)(connection, 1, 0)
        guard space != 0 else { return }
        _ = unsafeBitCast(setLevel, to: SetLevel.self)(connection, space, Self.level)
        _ = unsafeBitCast(showSpaces, to: ShowSpaces.self)(connection, [NSNumber(value: space)] as CFArray)
        addWindows = unsafeBitCast(add, to: AddWindows.self)
    }

    func add(_ window: NSWindow) {
        _ = addWindows?(connection, space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
    }
}
