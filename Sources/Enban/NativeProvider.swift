import Foundation

/// 保护的种类，各对应一个 libbluray 原生接口的外部 provider（libaacs、libbdplus 那一套 C 接口）。
enum ProtectionKind: CaseIterable {
    case aacs, bdPlus

    /// 用户自己设的动态库绝对路径，以 `.dylib` 结尾。
    var defaultsKey: String {
        switch self {
        case .aacs: "EnbanAACSProviderPath"
        case .bdPlus: "EnbanBDPlusProviderPath"
        }
    }

    /// libbluray 1.4.1 读的环境变量（`disc/aacs.c`、`disc/bdplus.c`）。
    var environmentKey: String {
        switch self {
        case .aacs: "LIBAACS_PATH"
        case .bdPlus: "LIBBDPLUS_PATH"
        }
    }

    /// 加载前查符号：缺「打开」类符号时 libbluray 照样加载，最后会误报成「仍是加密的」。
    /// 够用就返回 nil，否则返回第一个缺的符号。依据 `disc/aacs.c`、`disc/bdplus.c`。
    func missingSymbol(_ has: (String) -> Bool) -> String? {
        switch self {
        case .aacs:
            if !has("aacs_decrypt_unit") { return "aacs_decrypt_unit" }
            let opened = (has("aacs_init") && has("aacs_open_device")) || has("aacs_open2") || has("aacs_open")
            return opened ? nil : "aacs_open"
        case .bdPlus:
            if !has("bdplus_init") { return "bdplus_init" }
            if !has("bdplus_seek") { return "bdplus_seek" }
            if !has("bdplus_fixup") { return "bdplus_fixup" }
            if has("bdplus_m2ts") { return has("bdplus_m2ts_close") ? nil : "bdplus_m2ts_close" }
            return has("bdplus_set_title") || has("bdplus_set_m2ts") ? nil : "bdplus_m2ts"
        }
    }

    var missingStatus: ProtectionStatus {
        switch self {
        case .aacs: .needsAACS
        case .bdPlus: .needsBDPlus
        }
    }

    var logValue: String {
        switch self {
        case .aacs: "aacs"
        case .bdPlus: "bdplus"
        }
    }

    /// 这张碟要用到哪几种。BD+ 碟同时有 AACS，两个 provider 都要有。
    static func required(for root: URL) -> [ProtectionKind] {
        (AACSDetector.detects(in: root) ? [.aacs] : []) + (BDPlusDetector.detects(in: root) ? [.bdPlus] : [])
    }
}

/// 设置窗口里能选的后端。选中的只存成两个路径（`ProtectionKind.defaultsKey`），选了什么由路径反推，不另存一份。
enum Backend: CaseIterable {
    case makeMKV, libaacs, other, none

    /// 认得的后端各在哪里。只看固定的位置，不扫目录：MakeMKV 只在 `/Applications` 里能用（docs/事实.md），
    /// Homebrew 的 `opt` 链接升级后不变。
    var paths: [ProtectionKind: String] {
        switch self {
        case .makeMKV:
            let library = Self.makeMKVApp + "/Contents/lib/libmmbd_new.dylib"
            return [.aacs: library, .bdPlus: library]
        case .libaacs:
            return [.aacs: "/opt/homebrew/opt/libaacs/lib/libaacs.0.dylib", .bdPlus: "/opt/homebrew/opt/libbdplus/lib/libbdplus.0.dylib"]
        case .other, .none:
            return [:]
        }
    }

    static let makeMKVApp = "/Applications/MakeMKV.app"

    var isInstalled: Bool { paths[.aacs].map(FileManager.default.fileExists) ?? false }

    init(paths: [ProtectionKind: String]) {
        if paths.values.allSatisfy(\.isEmpty) { self = .none } else { self = Self.allCases.first { $0.paths == paths } ?? .other }
    }

    /// 现在用的路径。从没设过就用装着的那个；都没装也算 MakeMKV，好让提示说得出缺什么。
    static func paths(in defaults: UserDefaults = .standard, isInstalled: (Backend) -> Bool = \.isInstalled) -> [ProtectionKind: String] {
        let saved = ProtectionKind.allCases.compactMap { kind in defaults.string(forKey: kind.defaultsKey).map { (kind, $0) } }
        guard saved.isEmpty else { return Dictionary(uniqueKeysWithValues: saved) }
        return (allCases.first(where: isInstalled) ?? .makeMKV).paths
    }

    /// 没有的写空字符串，和「从没设过」分开。
    static func save(_ paths: [ProtectionKind: String], in defaults: UserDefaults = .standard) {
        for kind in ProtectionKind.allCases { defaults.set(paths[kind] ?? "", forKey: kind.defaultsKey) }
    }
}

/// 用户配置的 provider。这里只查文件、设路径，解密由 libbluray 直接调 provider 做，数据不经过 enban。
///
/// 要先确认能加载再交给 libbluray：它加载不了指定的库时不报错，而是去默认目录另找（`disc/aacs.c` `_open_libaacs`）。
struct NativeProviders {
    private let files: [ProtectionKind: Result<URL, ProviderFailure>]

    init(paths: [ProtectionKind: String] = Backend.paths()) {
        files = paths.filter { !$0.value.isEmpty }.mapValues(Self.inspect)
    }

    /// 告诉 libbluray 去哪里加载。它每次开碟都重新读这两个变量（`disc/aacs.c`、`disc/bdplus.c`），所以换后端不用重开 app。
    /// 要在没有碟开着的时候调，免得它正在读。
    func export() {
        for kind in ProtectionKind.allCases {
            if case .success(let url)? = files[kind] {
                setenv(kind.environmentKey, Self.environmentValue(url), 1)
            } else {
                unsetenv(kind.environmentKey)
            }
        }
    }

    /// libbluray 会自己补 `.dylib`（`file/dl_posix.c`），所以要去掉。
    static func environmentValue(_ url: URL) -> String { url.deletingPathExtension().path }

    /// 文件本身有没有问题。不加载，设置窗口用。
    func fileFailure(of kind: ProtectionKind) -> ProviderFailure? {
        if case .failure(let failure)? = files[kind] { failure } else { nil }
    }

    /// 能不能用；能用就是 nil。会执行库里的初始化代码，所以只在真要放这种碟时才调。
    func failure(of kind: ProtectionKind) -> ProviderFailure? {
        switch files[kind] {
        case nil: return .notConfigured
        case .failure(let failure): return failure
        case .success(let url):
            guard let handle = dlopen(url.path, RTLD_LAZY | RTLD_LOCAL) else { return .loadFailed }   // 不关：libbluray 马上要用
            if let missing = kind.missingSymbol({ dlsym(handle, $0) != nil }) { return .missingSymbol(missing) }
            return nil
        }
    }

    private static func inspect(_ path: String) -> Result<URL, ProviderFailure> {
        let url = URL(fileURLWithPath: path)
        guard path.hasPrefix("/"), url.pathExtension == "dylib" else { return .failure(.invalidConfiguration) }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return .failure(.pathNotFound) }
        guard !isDirectory.boolValue else { return .failure(.notRegularFile) }
        guard let types = cpuTypes(of: url) else { return .failure(.invalidMachO) }
        guard types.contains(UInt32(bitPattern: CPU_TYPE_ARM64)) else { return .failure(.wrongArchitecture) }
        return .success(url)
    }

    /// 从 Mach-O 头读里面有哪几种架构；不是 Mach-O 就是 nil。
    private static func cpuTypes(of url: URL) -> [UInt32]? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let head = try? file.read(upToCount: 4096), head.count >= 8 else { return nil }
        func word(_ offset: Int) -> UInt32 { head[offset..<offset + 4].reduce(0) { $0 << 8 | UInt32($1) } }
        switch word(0) {
        case 0xcffaedfe: return [word(4).byteSwapped]                  // 单一架构，64 位，小端
        case 0xcafebabe:                                               // 通用二进制，头是大端
            let offsets = (0..<Int(min(word(4), 64))).map { 8 + $0 * 20 }
            return offsets.filter { $0 + 4 <= head.count }.map(word)
        default: return nil
        }
    }
}

/// provider 不能用的原因。
enum ProviderFailure: Error, Equatable {
    case notConfigured, invalidConfiguration, pathNotFound, notRegularFile, invalidMachO, wrongArchitecture, loadFailed
    case missingSymbol(String)

    var logValue: String {
        switch self {
        case .notConfigured: "not_configured"
        case .invalidConfiguration: "invalid_configuration"
        case .pathNotFound: "path_not_found"
        case .notRegularFile: "not_regular_file"
        case .invalidMachO: "invalid_macho"
        case .wrongArchitecture: "wrong_architecture"
        case .loadFailed: "load_failed"
        case .missingSymbol(let name): "missing_symbol_\(name)"
        }
    }
}

/// 产品用的保护提供者。缺 provider 就拦下；有就交给 libbluray 试开，成不成由播放结果定（`ProtectionFailure`）。
struct NativeProtectionProvider: ProtectionProvider {
    /// 每次开碟都重读设置。
    var providers = { NativeProviders() }

    func status(for disc: Disc) -> ProtectionStatus {
        let providers = providers()
        let required = ProtectionKind.required(for: disc.root)
        for kind in required {
            guard let failure = providers.failure(of: kind) else { continue }
            Trace.diagnostic(component: "\(kind.logValue)_provider", path: disc.root, returnStatus: failure.logValue, failureStage: "load")
            return switch failure {
            case .notConfigured: kind.missingStatus
            case .invalidConfiguration, .pathNotFound, .notRegularFile: .backendUnavailable
            default: .backendFailed
            }
        }
        return required.isEmpty ? .unencrypted : .delegated
    }
}

/// 交给 libbluray 之后没放成的原因，从 VLC 的报错对话框认出来。
/// 原文在 VLC 3.0.24 `modules/access/bluray.c` 的 `blurayOpen` 和 `BD_EVENT_ENCRYPTED`，升级 VLC 后要重验。
enum ProtectionFailure: String, CaseIterable {
    case aacsLibraryUnusable = "aacs_library_unusable"
    /// 错误码 −1。VLC 说成「碟坏了」，其实 provider 没有更具体的原因时都报它，比如 MakeMKV 没有注册。
    case aacsOpenFailed = "aacs_open_failed"
    case aacsConfigurationMissing = "aacs_configuration_missing"
    case aacsKeyUnavailable = "aacs_key_unavailable"
    case aacsCertificateUnavailable = "aacs_certificate_unavailable"
    case aacsCertificateRevoked = "aacs_certificate_revoked"
    case aacsDriveFailed = "aacs_drive_failed"
    case bdPlusLibraryUnusable = "bdplus_library_unusable"
    case bdPlusInitializationFailed = "bdplus_initialization_failed"
    /// 数据读出来还是加密的。provider 报了 VLC 不认识的错误码时，也是走到这里才停。
    case stillEncrypted = "still_encrypted"

    private var message: String {
        switch self {
        case .aacsLibraryUnusable: "needs a library for AACS decoding"
        case .aacsOpenFailed: "Blu-ray Disc is corrupted"
        case .aacsConfigurationMissing: "Missing AACS configuration file"
        case .aacsKeyUnavailable: "No valid processing key found"
        case .aacsCertificateUnavailable: "No valid host certificate found"
        case .aacsCertificateRevoked: "AACS Host certificate revoked"
        case .aacsDriveFailed: "AACS MMC failed"
        case .bdPlusLibraryUnusable: "needs a library for BD+ decoding"
        case .bdPlusInitializationFailed: "BD+ decoding library does not work"
        case .stillEncrypted: "This disc seems to be encrypted"
        }
    }

    init?(message: String) {
        guard let match = Self.allCases.first(where: { message.contains($0.message) }) else { return nil }
        self = match
    }
}
