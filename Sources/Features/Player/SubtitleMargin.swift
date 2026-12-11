import Foundation

/// Moves libVLC's subtitles up from the bottom of the picture while it plays, without touching the picture itself.
///
/// libVLC draws subtitles inside the picture. Its `sub-margin` variable (the « subpos » hotkey of the desktop player)
/// raises them, in display pixels, but VLCKit has no API for it: the variable is set on the media player object, which
/// video outputs created later inherit, and on the outputs already open, the media player's children.
/// shortcut: relies on libVLC 3.0's exported core symbols (`scripts/fetch-vlckit.sh` pins 3.0.x); if a VLCKit update
/// drops them, `set` does nothing and subtitles stay at the bottom, behind the controls.
enum SubtitleMargin {
    private typealias ListChildren = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
    private typealias ListRelease = @convention(c) (UnsafeMutableRawPointer) -> Void
    private typealias VarCreate = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, Int32) -> Int32
    private typealias VarType = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>) -> Int32
    private typealias VarSet = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, Int32, Int64) -> Int32

    /// libVLC 3.0 `vlc_list_t`: its values are `vlc_value_t`, 8 bytes, here object addresses.
    private struct ChildList {
        var type: Int32
        var count: Int32
        var values: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    }

    private static let integerType: Int32 = 0x0030
    private static let doInherit: Int32 = 0x8000
    private static let typeMask: Int32 = 0x00ff
    private static let name = "sub-margin"

    private static func symbol<T>(_ name: String, as _: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: T.self) } // RTLD_DEFAULT
    }

    private static let listChildren = symbol("vlc_list_children", as: ListChildren.self)
    private static let listRelease = symbol("vlc_list_release", as: ListRelease.self)
    private static let varCreate = symbol("var_Create", as: VarCreate.self)
    private static let varType = symbol("var_Type", as: VarType.self)
    private static let varSet = symbol("var_SetChecked", as: VarSet.self)

    /// False when this libVLC no longer exports what `set` needs.
    static var isAvailable: Bool {
        listChildren != nil && listRelease != nil && varCreate != nil && varType != nil && varSet != nil
    }

    /// `player` is the `libvlc_media_player_t`, itself a libVLC object.
    static func set(_ pixels: Int, on player: UnsafeMutableRawPointer) {
        guard let listChildren, let listRelease, let varCreate, let varType, let varSet else { return }
        if varType(player, name) & typeMask != integerType {
            _ = varCreate(player, name, integerType | doInherit)
        }
        _ = varSet(player, name, integerType, Int64(pixels))
        guard let raw = listChildren(player) else { return }
        defer { listRelease(raw) }
        let list = raw.assumingMemoryBound(to: ChildList.self).pointee
        for index in 0..<Int(list.count) {
            guard let child = list.values?[index], varType(child, name) & typeMask == integerType else { continue }
            _ = varSet(child, name, integerType, Int64(pixels)) // its callback moves the lines on the next frame
        }
    }
}
