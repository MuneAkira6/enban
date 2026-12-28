import Foundation

/// 光盘保护层的判断结果。只有 `.unencrypted` 和 `.delegated` 能交给 libbluray。
enum ProtectionStatus: Equatable {
    case unencrypted
    /// 有保护，用户配置的 provider 也能加载，交给 libbluray 试开。能不能放还不知道，要看播放结果。
    case delegated
    case needsAACS
    case needsBDPlus
    case backendUnavailable
    case backendFailed

    var blocksPlayback: Bool { self != .unencrypted && self != .delegated }

    var logValue: String {
        switch self {
        case .unencrypted: "unencrypted"
        case .delegated: "delegated_to_libbluray"
        case .needsAACS: "needs_aacs_backend"
        case .needsBDPlus: "needs_bdplus_backend"
        case .backendUnavailable: "backend_not_found"
        case .backendFailed: "backend_initialization_failed"
        }
    }
}

/// 判断一张碟能不能交给播放器。产品用 `NativeProtectionProvider`，测试可以换成假的。
protocol ProtectionProvider {
    func status(for disc: Disc) -> ProtectionStatus
}

/// 当前阶段的占位实现：沿用已有的 AACS 加密信号检测，检测到时明确阻止播放。
/// 这里不把检测结果改成“未加密”，也不尝试连接任何解密库。
struct PlaceholderProtectionProvider: ProtectionProvider {
    func status(for disc: Disc) -> ProtectionStatus {
        if AACSDetector.detects(in: disc.root) { return .needsAACS }
        if BDPlusDetector.detects(in: disc.root) { return .needsBDPlus }
        return .unencrypted
    }
}

/// 播放前把检查结果转换成领域状态。
/// 缺少 STREAM 是可带警告继续打开的情况；保护和结构损坏必须阻止打开。
enum DiscOpenState: Equatable {
    case ready
    case readyWithMissingStreams([String])
    case blocked(Disc.Problem)

    init(problem: Disc.Problem?) {
        guard let problem else {
            self = .ready
            return
        }
        switch problem {
        case .missingStreams(let files): self = .readyWithMissingStreams(files)
        case .protection(let status) where !status.blocksPlayback: self = .ready
        case .protection, .structureCorrupted: self = .blocked(problem)
        }
    }

    var canStartPlayback: Bool {
        switch self {
        case .ready, .readyWithMissingStreams: true
        case .blocked: false
        }
    }
}

/// 和原有加密检测相同的算法，只是从 Disc 中移到保护层。
enum AACSDetector {
    static func detects(in root: URL) -> Bool {
        if FileManager.default.fileExists(atPath: root.appendingPathComponent("AACS/Unit_Key_RO.inf").path) {
            return true
        }
        let streams = root.appendingPathComponent("BDMV/STREAM")
        let files = (try? FileManager.default.contentsOfDirectory(at: streams, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let sized = files.filter { $0.pathExtension.lowercased() == "m2ts" && !$0.lastPathComponent.hasPrefix(".") }
            .map { ($0, (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        guard let (file, size) = sized.max(by: { $0.1 < $1.1 }), let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        let unit = 6144, index = min(2000, max(0, size / unit - 1))
        try? handle.seek(toOffset: UInt64(index * unit))
        guard let data = try? handle.read(upToCount: unit), data.count == unit else { return false }
        return data[4] == 0x47 && data[0] & 0xC0 != 0 && (1...3).contains { data[4 + 192 * $0] != 0x47 }
    }
}

/// 和 libbluray 认的是同一个文件（`disc/bdplus.c` `libbdplus_required`）。只看有没有，不读内容。
enum BDPlusDetector {
    static func detects(in root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent("BDSVM/00000.svm").path)
    }
}
