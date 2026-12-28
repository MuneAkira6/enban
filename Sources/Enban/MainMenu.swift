import AppKit

/// 菜单栏。改了快捷键要连四份 README 的表一起改。
enum MainMenu {
    static func build(target: AppDelegate, functions: FunctionMenu) -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            menu.items = items
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            bar.addItem(holder)
            return menu
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = target) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }
        func key(_ code: Int) -> String { String(UnicodeScalar(UInt32(code))!) }
        let up = key(NSUpArrowFunctionKey), down = key(NSDownArrowFunctionKey), left = key(NSLeftArrowFunctionKey), right = key(NSRightArrowFunctionKey)
        let hideOthers = item(tr("Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option], target: NSApp)

        _ = menu("Enban", [
            item(tr("About Enban"), #selector(AppDelegate.showAbout(_:))), .separator(),
            item(tr("Settings…"), #selector(AppDelegate.showSettings(_:)), ","), .separator(),
            item(tr("Hide Enban"), #selector(NSApplication.hide(_:)), "h", target: NSApp), hideOthers,
            item(tr("Show All"), #selector(NSApplication.unhideAllApplications(_:)), target: NSApp), .separator(),
            item(tr("Quit Enban"), #selector(NSApplication.terminate(_:)), "q", target: NSApp),
        ])
        _ = menu(tr("File"), [
            item(tr("Open Folder…"), #selector(AppDelegate.openFolder(_:)), "o"),
            item(tr("Open Disc…"), #selector(AppDelegate.openDisc(_:)), "d"),
            item(tr("Close Window"), #selector(NSWindow.performClose(_:)), "w", target: nil),
        ])
        _ = menu(tr("Controls"), [
            item(tr("Play/Pause"), #selector(AppDelegate.playPause(_:)), " ", []),
            item(tr("Stop"), #selector(AppDelegate.stop(_:)), "."), .separator(),
            item(tr("Volume Up"), #selector(AppDelegate.volumeUp(_:)), up),
            item(tr("Volume Down"), #selector(AppDelegate.volumeDown(_:)), down),
            item(tr("Mute"), #selector(AppDelegate.toggleMute(_:)), down, [.command, .option]), .separator(),
            item(tr("Close This Disc"), #selector(AppDelegate.closeDisc(_:)), "e"),
        ])
        _ = menu(tr("Functions"), [functions.item(.audio), functions.item(.subtitles)])
        _ = menu(tr("Go"), [
            item(tr("Top Menu"), #selector(AppDelegate.topMenu(_:)), key(NSF5FunctionKey), []),
            item(tr("Pop-up Menu"), #selector(AppDelegate.popupMenu(_:)), key(NSF6FunctionKey), []),
            item(tr("Play from Beginning"), #selector(AppDelegate.playFromBeginning(_:))), .separator(),
            functions.item(.titles), functions.item(.chapters), .separator(),
            item(tr("Previous Chapter"), #selector(AppDelegate.previousChapter(_:)), left),
            item(tr("Next Chapter"), #selector(AppDelegate.nextChapter(_:)), right),
            item(tr("Back 5 Seconds"), #selector(AppDelegate.skipBack(_:)), left, [.command, .option]),
            item(tr("Forward 5 Seconds"), #selector(AppDelegate.skipForward(_:)), right, [.command, .option]),
        ])
        _ = menu(tr("View"), [
            item(tr("Float on Top"), #selector(AppDelegate.toggleFloat(_:)), "t", [.command, .option]),
            item(tr("Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], target: nil),
        ])
        NSApp.windowsMenu = menu(tr("Window"), [
            item(tr("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m", target: nil),
            item(tr("Zoom"), #selector(NSWindow.performZoom(_:)), target: nil),
        ])
        return bar
    }
}
