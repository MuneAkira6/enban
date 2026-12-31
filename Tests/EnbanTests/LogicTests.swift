import Foundation
import Testing
@testable import Enban

@Suite struct ChapterTests {
    // 进入本章不到 3 秒去上一章，超过就回本章开头
    let starts: [Int64] = [0, 60_000, 125_000, 300_000]

    @Test(arguments: [(2, 127_900, 1), (2, 128_000, 2), (2, 200_000, 2), (0, 1_000, 0), (0, 30_000, 0), (3, 300_000, 2)] as [(Int, Int64, Int)])
    func previous(chapter: Int, time: Int64, expected: Int) {
        #expect(Chapters.previous(from: chapter, at: time, starts: starts) == expected)
    }

    @Test func previousWithoutStarts() {
        #expect(Chapters.previous(from: 5, at: 1_000, starts: []) == 4)
    }
}

@Suite struct SegmentTests {
    /// 4 个标题的碟，0 号是顶层菜单，3 号是 First Play，只有 title 放过。
    private func segment(_ title: Int, _ length: Int64, isMenu: Bool = false, playlists: [Playlist] = []) -> Segment {
        let titles = (0...3).map { DiscTitle(name: nil, length: $0 == title ? length : 0, isMenu: $0 == 0 || $0 == title && isMenu) }
        return Segment(title: title, titles: titles, playlists: playlists)
    }

    /// 在 First Play 里、First Play 标成菜单类、在普通标题里，真碟上三种都有。
    @Test func notice() {
        #expect(segment(3, 38_038) == .notice)
        #expect(segment(3, 31_031, isMenu: true) == .notice)
        #expect(segment(1, 11_611) == .notice)
    }

    @Test func content() {
        #expect(segment(0, 30_000) == .content)
        #expect(segment(2, 0, isMenu: true) == .content)
        #expect(segment(1, 7_464_424) == .content)
        #expect(segment(3, 7_464_424) == .content)
    }

    @Test func languageMenuInTheOpening() {
        var languages = Playlist(data: Data())
        (languages.duration, languages.hasMenu) = (20_020, true)
        #expect(segment(3, 20_021, playlists: [languages]) == .menu)
        #expect(segment(3, 38_038, playlists: [languages]) == .notice)
    }

    @Test func unknown() {
        #expect(segment(3, 0) == .unknown)
        #expect(Segment(title: -1, titles: [], playlists: []) == .unknown)
    }
}

@Suite struct TimeTextTests {
    @Test(arguments: [(0, "0:00:00"), (59_999, "0:00:59"), (5_025_000, "1:23:45"), (-1, "0:00:00")] as [(Int64, String)])
    func format(ms: Int64, expected: String) { #expect(TimeText.string(ms) == expected) }
}

@Suite struct PlaybackClockTests {
    /// 真碟开场里每 0.1 秒读到的原始数：往前蹿、退回去、停住。
    private static let jittery: [Int64] = [52, 52, 52, 52, 52, 1505, 517, 517, 517, 517, 517, 517, 517, 517, 517, 1414, 1413, 1414, 1412, 1325, 1325, 2454,
                                           2273, 2273, 2457, 3457, 2645, 2645, 2645, 2645, 2645, 2645, 2645, 2645, 2645, 3458, 3365, 3365, 3363, 3363]

    @Test func jitterBecomesSteady() {
        var clock = PlaybackClock()
        clock.changeTitle(at: 0)
        let shown = Self.jittery.enumerated().map { clock.read($1, at: Double($0) / 10, isPlaying: true) }
        let steps = zip(shown.dropFirst(), shown).map { $0 - $1 }
        #expect(steps.allSatisfy { (0...200).contains($0) })
        #expect(abs(shown.last! - 3363) < 700)
    }

    /// 换标题后还残留 33033，不能让圆钮先甩到末尾。
    @Test func staleTimeIsIgnored() {
        var clock = PlaybackClock()
        _ = clock.read(33_033, at: 0, isPlaying: true)
        clock.changeTitle(at: 0.1)
        #expect(clock.read(33_033, at: 0.1, isPlaying: true) == 0)
        #expect(clock.read(54, at: 0.2, isPlaying: true) < 200)
    }

    @Test func jumpShowsTargetAtOnce() {
        var clock = PlaybackClock()
        _ = clock.read(10_000, at: 0, isPlaying: true)
        clock.jump(to: 60_000, at: 0.05)
        #expect(clock.read(10_100, at: 0.1, isPlaying: true) == 60_000)
        #expect((59_900...60_200).contains(clock.read(59_400, at: 0.2, isPlaying: true)))
        clock.jump(to: 90_000, at: 0.3)
        #expect(clock.read(60_300, at: 3.4, isPlaying: true) == 60_300)      // 没跳成，回到真的位置
    }

    /// 跳完画面马上走，VLC 的数却先冻住 1〜4 秒，再一下变成准的（真碟上录的）。冻着时表照走，变了也不该抖。
    @Test func runsWhileFrozenAfterJump() {
        var clock = PlaybackClock()
        _ = clock.read(34_150, at: 0, isPlaying: true)
        clock.jump(to: 30_000, at: 0.05)
        let shown = (1...37).map { clock.read($0 < 33 ? 30_230 : 33_200, at: Double($0) / 10, isPlaying: true) }
        #expect(zip(shown.dropFirst(), shown).allSatisfy { (80...120).contains($0 - $1) })
        #expect((33_400...33_800).contains(shown.last!))
    }

    /// 跳完一直没有新的数，是真的卡住了，表也要停。
    @Test func stopsWhenStuckAfterJump() {
        var clock = PlaybackClock()
        clock.jump(to: 30_000, at: 0)
        let shown = (1...100).map { clock.read(30_230, at: Double($0) / 10, isPlaying: true) }
        #expect(shown[99] == shown[70] && shown[99] < 36_000)
    }

    @Test func pausedStaysPut() {
        var clock = PlaybackClock()
        _ = clock.read(10_000, at: 0, isPlaying: true)
        let shown = clock.read(10_900, at: 0.1, isPlaying: false)
        #expect(clock.read(10_900, at: 5, isPlaying: false) == shown)
        clock.settle()
        #expect(clock.read(12_000, at: 5.1, isPlaying: false) == 12_000)
    }
}

@Suite struct GestureTests {
    /// 每次 m ← m＋δ(1＋m)：0.1、0.1 之后是 0.21，再 0.1 是 0.331，过了 0.25。
    @Test func pinchOpensOnceThenStartsOver() {
        var pinch = Pinch()
        #expect([0.1, 0.1, 0.1, 0.1].map { pinch.add($0, inFullScreen: false) } == [false, false, true, false])
    }

    @Test func pinchOnlyClosesInFullScreen() {
        func fires(_ delta: Double, inFullScreen: Bool) -> Bool {
            var pinch = Pinch()
            return pinch.add(delta, inFullScreen: inFullScreen)
        }
        #expect(!fires(-0.3, inFullScreen: false))
        #expect(!fires(0.3, inFullScreen: true))
        #expect(fires(-0.3, inFullScreen: true))
    }

    /// 每行：起点、移动、结果。
    @Test(arguments: [[0, 0, 40, 15, 40, 0], [0, 0, 15, -40, 0, -40], [0, 0, 9, 0, 0, 0], [60, 0, 0, 30, 60, 30], [60, 0, -55, 3, 0, 0]] as [[Double]])
    func pictureOffset(row: [Double]) {
        let moved = PictureOffset.moved(from: NSSize(width: row[0], height: row[1]), by: NSSize(width: row[2], height: row[3]))
        #expect(moved == NSSize(width: row[4], height: row[5]))
    }
}

@Suite struct DiscTests {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("enban-test-\(UUID().uuidString)")

    private func makeDisc(_ name: String) throws -> URL {
        let root = base.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("BDMV/BACKUP"), withIntermediateDirectories: true)
        try Data("INDX0200".utf8).write(to: root.appendingPathComponent("BDMV/index.bdmv"))
        return root
    }

    @Test func outerFolderAndBDMV() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let root = try makeDisc("碟 #1 100%")
        #expect(Disc(folder: root)?.root.path == root.path)
        #expect(Disc(folder: root.appendingPathComponent("BDMV"))?.root.path == root.path)
        #expect(Disc(folder: root.appendingPathComponent("BDMV/index.bdmv"))?.root.path == root.path)
        #expect(Disc(folder: root)?.folderName == "碟 #1 100%")
    }

    @Test func mountedVolumeKeepsItsEjectTarget() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let root = try makeDisc("BD_ROM")
        let disc = try #require(Disc(volume: root))
        #expect(disc.isPhysical)
        #expect(disc.volumeURL == root.standardizedFileURL)
        #expect(disc == Disc(folder: root))
    }

    @Test func notADisc() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        _ = try makeDisc("disc")
        #expect(Disc(folder: base) == nil)
        #expect(Disc(folder: base.appendingPathComponent("disc/BDMV/BACKUP")) == nil)
    }
}

@Suite struct DiscCheckTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("enban-test-\(UUID().uuidString)")

    /// 一个 6144 字节的单元，32 个包。
    private func unit(flag: UInt8, scrambled: Bool) -> Data {
        var data = Data(count: 6144)
        for i in 0..<32 { data[i * 192] = flag; data[i * 192 + 4] = 0x47 }
        if scrambled { for i in 16..<6144 { data[i] ^= 0xA5 } }
        return data
    }

    private func playlist(_ clips: [String]) -> Data {
        var data = Data("MPLS0200".utf8) + [0, 0, 0, 20] + Data(count: 8) + [0, 0, 0, 0, 0, 0, 0, UInt8(clips.count), 0, 0]
        for clip in clips { data += [0, 20] + Data(clip.utf8) + Data("M2TS".utf8) + Data(count: 11) }
        return data
    }

    private func disc(_ stream: Data, clips: [String] = ["00000"]) throws -> Disc {
        for folder in ["STREAM", "PLAYLIST"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent("BDMV/\(folder)"), withIntermediateDirectories: true)
        }
        try Data().write(to: root.appendingPathComponent("BDMV/index.bdmv"))
        try stream.write(to: root.appendingPathComponent("BDMV/STREAM/00000.m2ts"))
        try playlist(clips).write(to: root.appendingPathComponent("BDMV/PLAYLIST/00000.mpls"))
        return try #require(Disc(folder: root))
    }

    @Test(arguments: [(0, false, nil), (0xC0, true, .protection(.needsAACS)), (0xC0, false, nil)] as [(UInt8, Bool, Disc.Problem?)])
    func encryption(flag: UInt8, scrambled: Bool, expected: Disc.Problem?) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let block = unit(flag: flag, scrambled: scrambled)
        #expect(try disc(block + block + block).check() == expected)
    }

    private struct MockProtectionProvider: ProtectionProvider {
        let result: ProtectionStatus
        func status(for disc: Disc) -> ProtectionStatus { result }
    }

    @Test func providerStatusIsMappedWithoutPretendingToPlay() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let block = unit(flag: 0, scrambled: false)
        let disc = try disc(block)
        for status in [ProtectionStatus.needsAACS, .needsBDPlus, .backendUnavailable, .backendFailed] {
            #expect(disc.check(using: MockProtectionProvider(result: status)) == .protection(status))
        }
        #expect(disc.check(using: MockProtectionProvider(result: .unencrypted)) == nil)
    }

    @Test func missingStreams() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let block = unit(flag: 0, scrambled: false)
        #expect(try disc(block, clips: ["00000", "00009", "00000"]).check() == .missingStreams(["00009.m2ts"]))
    }

    @Test func brokenPlaylist() {
        #expect(Playlist(data: Data("MPLS0200".utf8)).clips.isEmpty)
        #expect(Playlist(data: Data(playlist(["00001", "00002"]).dropLast(30))).clips == ["00001"])
    }
}

@Suite struct DiscOpenStateTests {
    @Test func unencryptedStateIsReady() {
        #expect(DiscOpenState(problem: nil) == .ready)
        #expect(DiscOpenState(problem: .protection(.unencrypted)) == .ready)
        #expect(DiscOpenState(problem: nil).canStartPlayback)
    }

    @Test func missingStreamsRemainAPlayableWarning() {
        let state = DiscOpenState(problem: .missingStreams(["00009.m2ts"]))
        #expect(state == .readyWithMissingStreams(["00009.m2ts"]))
        #expect(state.canStartPlayback)
    }

    @Test func protectionStatusesAreBlocked() {
        let statuses: [ProtectionStatus] = [.needsAACS, .needsBDPlus, .backendUnavailable, .backendFailed]
        for status in statuses {
            let state = DiscOpenState(problem: .protection(status))
            #expect(state == .blocked(.protection(status)))
            #expect(!state.canStartPlayback)
        }
    }

    @Test func damagedStructureIsDifferentFromProtection() {
        let state = DiscOpenState(problem: .structureCorrupted)
        #expect(state == .blocked(.structureCorrupted))
        #expect(!state.canStartPlayback)
        #expect(state != .blocked(.protection(.needsAACS)))
    }
}

@Suite struct PlaybackPromptTests {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func localizedStrings(_ language: String) throws -> [String: String] {
        let url = repoRoot.appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    @Test func protectionFailureKinds() {
        let expected: [(ProtectionFailure, String)] = [
            (.aacsLibraryUnusable, "backendFailed"),
            (.aacsOpenFailed, "backendRefused"),
            (.aacsConfigurationMissing, "authorizationUnavailable"),
            (.aacsKeyUnavailable, "authorizationUnavailable"),
            (.aacsCertificateUnavailable, "authorizationUnavailable"),
            (.aacsCertificateRevoked, "certificateRevoked"),
            (.aacsDriveFailed, "backendRefused"),
            (.bdPlusLibraryUnusable, "backendFailed"),
            (.bdPlusInitializationFailed, "backendFailed"),
            (.stillEncrypted, "stillEncrypted")
        ]
        #expect(Set(expected.map(\.0)) == Set(ProtectionFailure.allCases), "映射表没有覆盖全部 ProtectionFailure")
        for (failure, kind) in expected {
            let prompt = PlaybackPromptCatalog.forFailure(.protection(failure))
            #expect(prompt.kind == kind, "\(failure.rawValue) 的 kind 应该是 \(kind)，实际是 \(prompt.kind)")
        }
    }

    /// 代码里写成 `tr("…")` 的，三种语言都要有。
    @Test func literalKeysExistInEveryLocalization() throws {
        let folder = repoRoot.appendingPathComponent("Sources/Enban")
        var keys: Set<String> = []
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            keys.formUnion(try String(contentsOf: file, encoding: .utf8).matches(of: #/\btr\("([^"\\]+)"/#).map { String($0.1) })
        }
        #expect(keys.count > 50)
        for language in ["en", "ja", "zh-Hans"] {
            let missing = keys.subtracting(try localizedStrings(language).keys)
            #expect(missing.isEmpty, "\(language) 缺：\(missing.sorted())")
        }
    }

    @Test func promptKeysExistInEveryLocalization() throws {
        let reasons: [Player.FailureReason] =
            [.blackScreen, .playbackFailed, .corruptedFiles, .protectionBackendDisconnected]
            + ProtectionFailure.allCases.map { .protection($0) }
        let problems: [Disc.Problem] =
            [.missingStreams(["00009.m2ts"]), .structureCorrupted]
            + [ProtectionStatus.unencrypted, .delegated, .needsAACS, .needsBDPlus, .backendUnavailable, .backendFailed]
                .map { .protection($0) }
        let prompts = reasons.map { PlaybackPromptCatalog.forFailure($0) }
            + problems.compactMap { PlaybackPromptCatalog.forProblem($0) }
        for language in ["en", "ja", "zh-Hans"] {
            let strings = try localizedStrings(language)
            for prompt in prompts {
                #expect(strings[prompt.titleKey] != nil, "\(language) 缺标题键：\(prompt.titleKey)")
                #expect(strings[prompt.detailKey] != nil, "\(language) 缺说明键：\(prompt.detailKey)")
            }
        }
    }
}

@Suite struct ProtectionDiagnosticsIntegrationTests {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("enban-integration-\(UUID().uuidString)")

    private func makeDisc(markers: [String] = []) throws -> Disc {
        let root = base.appendingPathComponent("Private Disc")
        for folder in ["BDMV/PLAYLIST", "BDMV/STREAM"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try Data("INDX0200".utf8).write(to: root.appendingPathComponent("BDMV/index.bdmv"))
        for marker in markers {
            let file = root.appendingPathComponent(marker)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
        }
        return try #require(Disc(folder: root))
    }

    @Test func protectedDiscIsBlockedBeforePlayerOpen() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let disc = try makeDisc(markers: ["BDSVM/00000.svm"])
        let problem = disc.check()
        #expect(problem == .protection(.needsBDPlus))
        #expect(!DiscOpenState(problem: problem).canStartPlayback)
    }

    @Test func AACSMarkerIsBlockedEvenWithoutReadableStreams() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("Private Disc")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("BDMV/PLAYLIST"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("AACS"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("AACS/Unit_Key_RO.inf"))
        try Data("INDX0200".utf8).write(to: root.appendingPathComponent("BDMV/index.bdmv"))
        let disc = try #require(Disc(folder: root))
        #expect(disc.check() == .protection(.needsAACS))
        #expect(DiscOpenState(problem: disc.check()) != .ready)
    }

    @Test func damagedStructureIsNotReportedAsNotADisc() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("Private Disc")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("BDMV"), withIntermediateDirectories: true)
        #expect(Disc.inspect(folder: root) == .structureCorrupted)
        #expect(Disc.inspect(folder: base) == .notDisc)
    }

    @Test func failureKindsAndLogPathAreDistinct() {
        let reasons: [Player.FailureReason] = [.blackScreen, .playbackFailed, .corruptedFiles]
        #expect(Set(reasons.map(\.logValue)).count == reasons.count)
        let path = URL(fileURLWithPath: "/Users/private-user/Private Disc/BDMV/STREAM/00000.m2ts")
        let redacted = Trace.redactedPath(path)
        #expect(redacted == "<source>/BDMV/STREAM/00000.m2ts")
        #expect(!redacted.contains("private-user"))
    }
}

@Suite struct PlaylistTests {
    /// 一张真碟的播放列表原文，两段，各 1 条 H.264、1 条日语 LPCM 立体声。
    private static let real = """
        4d504c53303230300000003a000000e80000000000000000000000000000000000000000000000000000000e000100003cbffdff40000000\
        0000000000aa000000020000005030303030304d3254530001000b4339780b55185a000000000000000000000000002e0000010100000000\
        00000000000009011011000000000000051b61000000090111000000000000000580316a706e005030303030314d3254530005000b433978\
        0b48092b000000000000000000000000002e000001010000000000000000000009011011000000000000051b610000000901110000000000\
        00000580316a706e000000100001000100000b433978ffff00000000
        """

    private func data(_ hex: String) -> Data {
        let digits = Array(hex.filter(\.isHexDigit))
        return Data(stride(from: 0, to: digits.count - 1, by: 2).map { UInt8(String(digits[$0...($0 + 1)]), radix: 16)! })
    }

    @Test func realPlaylist() {
        let list = Playlist(data: data(Self.real))
        #expect(list.clips == ["00000", "00001"])
        // (0x0B55185A − 0x0B433978 ＋ 0x0B48092B − 0x0B433978) ÷ 45
        #expect(list.duration == 33_033)
        #expect(list.audio == [0x1100: AudioFormat(coding: 0x80, channels: 3, rate: 1, language: "jpn")])
        #expect(list.audio[0x1100]?.label == "LPCM 2.0")
        #expect(!list.hasMenu)
        // 流表里「菜单」的条数改成 1
        #expect(Playlist(data: data(Self.real.replacingOccurrences(of: "2e0000010100000000", with: "2e0000010100010000"))).hasMenu)
    }

    /// 同一份，第一段的流表后面加一条英语图形字幕（PID 0x1200）。
    @Test func subtitleLanguage() {
        let one = Self.real.replacingOccurrences(of: "0000000000aa", with: "0000000000ba")
            .replacingOccurrences(of: "0000005030303030304d", with: "0000006030303030304d")
        let range = one.range(of: "2e0000010100000000")!, end = one.range(of: "316a706e")!
        var hex = one
        hex.replaceSubrange(end, with: "316a706e" + "09011200000000000000" + "0590656e6700")
        hex.replaceSubrange(range, with: "3e0000010101000000")
        let list = Playlist(data: data(hex))
        #expect(list.subtitles == [0x1200: "eng"])
        #expect(list.audio.count == 1)
        #expect(list.duration == 33_033)
    }

    @Test func highRate() {
        #expect(AudioFormat(coding: 0x80, channels: 3, rate: 4, language: "jpn").label == "LPCM 2.0 96 kHz")
        #expect(AudioFormat(coding: 0x86, channels: 6, rate: 1, language: "jpn").label.hasPrefix("DTS-HD MA "))
    }
}

@Suite struct ResumeStoreTests {
    private final class Memory { var data: Data? }

    private func store() -> ResumeStore {
        let memory = Memory()
        return ResumeStore(load: { memory.data }, save: { memory.data = $0 })
    }

    @Test func middleIsKept() {
        let store = store()
        store.record("a", title: 1, time: 3_600_000, length: 7_200_000)
        #expect(store.position(for: "a")?.time == 3_600_000)
        #expect(store.position(for: "a")?.title == 1)
        #expect(store.position(for: "b") == nil)
    }

    @Test func beginningDoesNotOverwriteAndEndClears() {
        let store = store()
        store.record("a", title: 1, time: 3_600_000, length: 7_200_000)
        store.record("a", title: 1, time: 30_000, length: 7_200_000)
        #expect(store.position(for: "a")?.time == 3_600_000)
        store.record("a", title: 1, time: 7_170_000, length: 7_200_000)
        #expect(store.position(for: "a") == nil)
    }

    /// 跳过开场时会一下到末尾，不能当成看完了。
    @Test func shortClipKeepsThePosition() {
        let store = store()
        store.record("a", title: 1, time: 3_600_000, length: 7_200_000)
        store.record("a", title: 3, time: 89_000, length: 90_000)
        #expect(store.position(for: "a")?.time == 3_600_000)
    }

    @Test func oldestIsDropped() {
        let store = store()
        for i in 0...ResumeStore.limit {
            store.record("d\(i)", title: 1, time: 100_000, length: 7_200_000, at: Date(timeIntervalSince1970: Double(i)))
        }
        #expect(store.position(for: "d0") == nil)
        #expect(store.position(for: "d1") != nil)
    }
}
