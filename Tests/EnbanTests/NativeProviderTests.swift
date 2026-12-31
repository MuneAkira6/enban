import Foundation
import Testing
@testable import Enban

/// 不用真的 provider。加载成功之后的整条链路在 Tests/accept.py 的 v11。
@Suite(.serialized) struct NativeProviderTests {
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent("enban-native-\(UUID().uuidString)")

    private func disc(_ markers: String...) throws -> Disc {
        let root = base.appendingPathComponent("disc")
        for file in ["BDMV/index.bdmv", "BDMV/PLAYLIST/.keep", "BDMV/STREAM/.keep"] + markers {
            let url = root.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
        return try #require(Disc(folder: root))
    }

    /// 只有 Mach-O 头，过得了静态检查，加载不了。
    private func library(_ name: String, cpu: [UInt8] = [0x0c, 0, 0, 1]) throws -> String {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let url = base.appendingPathComponent(name)
        try Data([0xcf, 0xfa, 0xed, 0xfe] + cpu + [UInt8](repeating: 0, count: 24)).write(to: url)
        return url.path
    }

    private func status(_ disc: Disc, _ paths: [ProtectionKind: String]) -> ProtectionStatus {
        NativeProtectionProvider(providers: { NativeProviders(paths: paths) }).status(for: disc)
    }

    @Test func unprotectedDiscIgnoresProviders() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        #expect(status(try disc(), [.aacs: "/none.dylib"]) == .unencrypted)
    }

    @Test func discWithoutProviderStaysBlocked() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let disc = try disc("AACS/Unit_Key_RO.inf", "BDSVM/00000.svm")
        #expect(ProtectionKind.required(for: disc.root) == [.aacs, .bdPlus])
        #expect(status(disc, [:]) == .needsAACS)
        #expect(status(disc, [.aacs: ""]) == .needsAACS)
    }

    @Test func fileIsCheckedBeforeLoading() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let text = base.appendingPathComponent("text.dylib")
        try FileManager.default.createDirectory(at: base.appendingPathComponent("folder.dylib"), withIntermediateDirectories: true)
        try Data("text".utf8).write(to: text)
        let expected: [(String, ProviderFailure)] = [
            ("libaacs.dylib", .invalidConfiguration),
            (try library("libaacs.so"), .invalidConfiguration),
            (base.path + "/none.dylib", .pathNotFound),
            (base.path + "/folder.dylib", .notRegularFile),
            (text.path, .invalidMachO),
            (try library("x86.dylib", cpu: [7, 0, 0, 1]), .wrongArchitecture),
            (try library("header.dylib"), .loadFailed),
        ]
        for (path, failure) in expected {
            #expect(NativeProviders(paths: [.aacs: path]).failure(of: .aacs) == failure)
        }
    }

    /// libbluray 1.4.1 加载和打开时要的符号；nil 表示够用。
    @Test func symbolRequirementsMatchLibbluray() {
        let cases: [(ProtectionKind, Set<String>, String?)] = [
            (.aacs, ["aacs_decrypt_unit", "aacs_init", "aacs_open_device"], nil),
            (.aacs, ["aacs_decrypt_unit", "aacs_open2"], nil),
            (.aacs, ["aacs_decrypt_unit", "aacs_open"], nil),
            (.aacs, ["aacs_decrypt_unit"], "aacs_open"),
            (.aacs, ["aacs_decrypt_unit", "aacs_init"], "aacs_open"),
            (.aacs, ["aacs_decrypt_unit", "aacs_open_device"], "aacs_open"),
            (.aacs, ["aacs_init", "aacs_open_device"], "aacs_decrypt_unit"),
            (.aacs, [], "aacs_decrypt_unit"),
            (.bdPlus, ["bdplus_init", "bdplus_seek", "bdplus_fixup", "bdplus_m2ts", "bdplus_m2ts_close"], nil),
            (.bdPlus, ["bdplus_init", "bdplus_seek", "bdplus_fixup", "bdplus_m2ts"], "bdplus_m2ts_close"),
            (.bdPlus, ["bdplus_init", "bdplus_seek", "bdplus_fixup", "bdplus_m2ts", "bdplus_set_title"], "bdplus_m2ts_close"),
            (.bdPlus, ["bdplus_init", "bdplus_seek", "bdplus_fixup", "bdplus_set_title"], nil),
            (.bdPlus, ["bdplus_init", "bdplus_seek", "bdplus_fixup", "bdplus_set_m2ts"], nil),
            (.bdPlus, ["bdplus_init", "bdplus_seek", "bdplus_fixup"], "bdplus_m2ts"),
            (.bdPlus, ["bdplus_init", "bdplus_seek"], "bdplus_fixup"),
            (.bdPlus, ["bdplus_init"], "bdplus_seek"),
        ]
        for (kind, symbols, missing) in cases {
            #expect(kind.missingSymbol { symbols.contains($0) } == missing)
        }
    }

    /// libbluray 会自己补 `.dylib`；没通过检查的不能留给它，不然它会去默认目录找。
    @Test func onlyCheckedPathsAreExported() throws {
        defer {
            try? FileManager.default.removeItem(at: base)
            NativeProviders(paths: [:]).export()
        }
        setenv("LIBBDPLUS_PATH", "/inherited", 1)
        let path = try library("libaacs.0.dylib")
        NativeProviders(paths: [.aacs: path, .bdPlus: "/none.dylib"]).export()
        #expect(getenv("LIBAACS_PATH").map { String(cString: $0) } == String(path.dropLast(6)))
        #expect(getenv("LIBBDPLUS_PATH") == nil)
    }

    /// 选了哪个后端是从路径反推的，存进去再读出来要还是它。
    @Test func backendChoiceSurvivesSaving() throws {
        let name = "enban-backend-test"   // 系统会留下一个空文件，名字固定才不会越积越多
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        // 从没设过：用装着的；都没装也指向 MakeMKV，提示才说得出缺什么
        #expect(Backend(paths: Backend.paths(in: defaults) { $0 == .libaacs }) == .libaacs)
        #expect(Backend(paths: Backend.paths(in: defaults) { _ in true }) == .makeMKV)
        #expect(Backend(paths: Backend.paths(in: defaults) { _ in false }) == .makeMKV)

        for (backend, paths) in [(Backend.makeMKV, Backend.makeMKV.paths), (.libaacs, Backend.libaacs.paths),
                                 (.other, [.aacs: "/some/libaacs.dylib"]), (.none, [:])] {
            Backend.save(paths, in: defaults)
            // 选过之后，装没装都不改用户的选择
            #expect(Backend(paths: Backend.paths(in: defaults) { _ in true }) == backend)
        }
        // 只设了一个的，另一个不拿默认的去补
        defaults.removeObject(forKey: ProtectionKind.aacs.defaultsKey)
        defaults.set("/some/libbdplus.dylib", forKey: ProtectionKind.bdPlus.defaultsKey)
        #expect(Backend.paths(in: defaults) { _ in true } == [.bdPlus: "/some/libbdplus.dylib"])
    }

    @Test func delegatedDiscMayStartButIsNotCalledUnencrypted() {
        #expect(!ProtectionStatus.delegated.blocksPlayback)
        #expect(ProtectionStatus.delegated != .unencrypted)
        #expect(DiscOpenState(problem: .protection(.delegated)) == .ready)
    }

    /// 原文抄自 VLC 3.0.24 的 bluray.c。
    @Test func vlcMessagesAreClassified() {
        let messages: [(String, ProtectionFailure?)] = [
            ("This Blu-ray Disc needs a library for AACS decoding, and your system does not have it.", .aacsLibraryUnusable),
            ("Missing AACS configuration file!", .aacsConfigurationMissing),
            ("No valid processing key found in AACS config file.", .aacsKeyUnavailable),
            ("No valid host certificate found in AACS config file.", .aacsCertificateUnavailable),
            ("AACS Host certificate revoked.", .aacsCertificateRevoked),
            ("AACS MMC failed.", .aacsDriveFailed),
            ("This Blu-ray Disc needs a library for BD+ decoding, and your system does not have it.", .bdPlusLibraryUnusable),
            ("Your system BD+ decoding library does not work. Missing configuration?", .bdPlusInitializationFailed),
            ("This disc seems to be encrypted", .stillEncrypted),
            ("Blu-ray Disc is corrupted.", .aacsOpenFailed),
            ("Playback with BluRay menus failed", nil),
        ]
        for (message, failure) in messages { #expect(ProtectionFailure(message: message) == failure) }
        #expect(Set(messages.compactMap(\.1)) == Set(ProtectionFailure.allCases))
    }
}
