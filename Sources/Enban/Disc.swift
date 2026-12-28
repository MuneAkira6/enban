import Foundation

/// 一张具有 `BDMV/index.bdmv` 根结构的碟。保护状态由 ProtectionProvider 判断。
struct Disc: Equatable {
    let root: URL
    /// 由系统挂载的物理卷。文件夹副本没有这个值；有它时，拔盘可以自动收尾。
    let volumeURL: URL?
    var folderName: String { root.lastPathComponent }
    var isPhysical: Bool { volumeURL != nil }

    enum OpenResult: Equatable {
        case disc(Disc)
        case notDisc
        case structureCorrupted
    }

    /// 选外层文件夹、里面的 `BDMV`，或者 `BDMV` 里直接放着的文件（如 `index.bdmv`）都行。
    init?(folder: URL) {
        guard case .disc(let disc) = Self.inspect(folder: folder) else { return nil }
        self = disc
    }

    /// 从 macOS 已挂载的卷打开物理光盘。系统负责把 UDF 光盘挂到 `/Volumes`，
    /// libbluray 仍然从这个卷上的 BDMV 目录读数据，因此菜单和文件夹播放走同一条链路。
    init?(volume: URL) {
        let root = volume.standardizedFileURL
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("BDMV/index.bdmv").path) else { return nil }
        self.root = root
        self.volumeURL = root
    }

    /// 识别打开结果，把随机文件夹和有损坏迹象的 BDMV 结构分开。
    static func inspect(folder: URL) -> OpenResult {
        let url = folder.standardizedFileURL
        let parent = url.deletingLastPathComponent()
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder)
        let candidates = url.lastPathComponent == "BDMV" ? [parent, url]
            : parent.lastPathComponent == "BDMV" && !isFolder.boolValue ? [parent.deletingLastPathComponent()] : [url]
        if let root = candidates.first(where: {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("BDMV/index.bdmv").path)
        }) {
            return .disc(Disc(root: root, volumeURL: nil))
        }

        let bdmv = url.lastPathComponent == "BDMV" ? url
            : parent.lastPathComponent == "BDMV" ? parent : url.appendingPathComponent("BDMV")
        var isBDMVFolder: ObjCBool = false
        let hasBDMVFolder = FileManager.default.fileExists(atPath: bdmv.path, isDirectory: &isBDMVFolder) && isBDMVFolder.boolValue
        return hasBDMVFolder ? .structureCorrupted : .notDisc
    }

    private init(root: URL, volumeURL: URL?) {
        self.root = root
        self.volumeURL = volumeURL
    }

    static func == (lhs: Disc, rhs: Disc) -> Bool {
        lhs.root.standardizedFileURL == rhs.root.standardizedFileURL
    }
}

// MARK: 放之前的检查

extension Disc {
    enum Problem: Equatable {
        /// 保护层不能让这张碟进入当前播放链路。
        case protection(ProtectionStatus)
        /// 播放列表里写了、`STREAM` 里没有的文件。其余部分还能放。
        case missingStreams([String])
        /// 未加密播放链路无法打开这张碟的结构。
        case structureCorrupted
    }

    /// 检查播放前提。默认使用当前的占位保护提供者，未加密路径保持原样。
    func check(using protectionProvider: any ProtectionProvider = PlaceholderProtectionProvider()) -> Problem? {
        let protection = protectionProvider.status(for: self)
        Trace.diagnostic(component: "protection", path: root, returnStatus: protection.logValue, failureStage: "classify")
        if protection.blocksPlayback { return .protection(protection) }
        guard hasPlaybackStructure else {
            Trace.diagnostic(component: "disc", path: root.appendingPathComponent("BDMV"), returnStatus: "structure_corrupted", failureStage: "structure_check")
            return .structureCorrupted
        }
        let missing = missingStreams
        if !missing.isEmpty {
            Trace.diagnostic(component: "disc", path: root.appendingPathComponent("BDMV/STREAM"), returnStatus: "missing_streams", failureStage: "structure_check")
        }
        return missing.isEmpty ? nil : .missingStreams(missing)
    }

    private var streams: URL { root.appendingPathComponent("BDMV/STREAM") }

    private var hasPlaybackStructure: Bool {
        ["BDMV/PLAYLIST", "BDMV/STREAM"].allSatisfy { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path, isDirectory: &isDirectory)
                && isDirectory.boolValue
        }
    }

    private var missingStreams: [String] {
        Set(playlists.flatMap(\.clips)).sorted().map { $0 + ".m2ts" }
            .filter { !FileManager.default.fileExists(atPath: streams.appendingPathComponent($0).path) }
    }

    var playlists: [Playlist] {
        let folder = root.appendingPathComponent("BDMV/PLAYLIST")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "mpls" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { try? Playlist(data: Data(contentsOf: $0)) }
    }
}
