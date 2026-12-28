import AppKit

// 要在第一次调 libVLC 之前设好。不设的话 VLC 会去 libvlccore 旁边找插件
if let resources = Bundle.main.resourceURL {
    setenv("VLC_PLUGIN_PATH", resources.appendingPathComponent("vlc/plugins").path, 1)
}
let app = NSApplication.shared
let delegate = AppDelegate(protectionProvider: NativeProtectionProvider())
app.delegate = delegate
app.run()
