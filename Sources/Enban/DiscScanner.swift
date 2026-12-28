import AppKit

/// 物理光盘入口。macOS 插入 BD-ROM 后会自动挂载 UDF 卷；这里不碰原始设备，
/// 只把根目录下的 BDMV 卷交给现有的 `Disc` 检查和播放流程。
enum DiscScanner {
    static func mountedDiscs() -> [Disc] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey,
            .volumeIsReadOnlyKey, .volumeURLKey,
        ]
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys),
            options: [.skipHiddenVolumes]
        ) ?? []
        return volumes.compactMap(Disc.init(volume:)).sorted {
            $0.folderName.localizedStandardCompare($1.folderName) == .orderedAscending
        }
    }
}
