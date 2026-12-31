import AppKit
import Foundation
import Testing
@testable import Enban

/// 这组测试只创建最小 BDMV 目录和标记文件，不包含密钥、证书或真实受保护内容。
@Suite struct ProtectionEndToEndTests {
    private enum Marker {
        case none
        case aacs
        case bdPlus
    }

    private final class DiscFixture {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("enban-e2e-\(UUID().uuidString)")

        deinit { try? FileManager.default.removeItem(at: base) }

        func make(_ name: String, marker: Marker) throws -> Disc {
            let root = base.appendingPathComponent(name)
            for folder in ["BDMV/PLAYLIST", "BDMV/STREAM"] {
                try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
            }
            try Data("INDX0200-test-sample".utf8).write(to: root.appendingPathComponent("BDMV/index.bdmv"))
            try Data("test-playlist".utf8).write(to: root.appendingPathComponent("BDMV/PLAYLIST/00000.mpls"))
            try Data("test-stream-placeholder".utf8).write(to: root.appendingPathComponent("BDMV/STREAM/00000.m2ts"))
            switch marker {
            case .none:
                break
            case .aacs:
                try FileManager.default.createDirectory(at: root.appendingPathComponent("AACS"), withIntermediateDirectories: true)
                try Data("fake AACS marker; no key material".utf8).write(to: root.appendingPathComponent("AACS/Unit_Key_RO.inf"))
            case .bdPlus:
                try FileManager.default.createDirectory(at: root.appendingPathComponent("BDSVM"), withIntermediateDirectories: true)
                try Data().write(to: root.appendingPathComponent("BDSVM/00000.svm"))
            }
            guard let disc = Disc(folder: root) else { throw FixtureError.invalidDisc }
            return disc
        }
    }

    private enum FixtureError: Error { case invalidDisc }

    /// 假后端只返回场景结果，绝不读取或生成任何真实密钥。
    private final class FakeProtectionProvider: ProtectionProvider {
        let result: ProtectionStatus
        private(set) var statusCalls = 0

        init(result: ProtectionStatus) { self.result = result }

        func status(for disc: Disc) -> ProtectionStatus {
            statusCalls += 1
            return result
        }
    }

    /// 和真实 Player 共用菜单控制协议的假播放器。它只模拟状态转换，不启动 libVLC。
    private final class FakePlayer: PlaybackControlling {
        private(set) var state = PlayerState()
        private(set) var opened = 0
        private(set) var phaseHistory: [PlayerState.Phase] = []
        var onChange: (_ old: PlayerState, _ new: PlayerState) -> Void = { _, _ in }

        func open(_ disc: Disc, identifier: String, playlists: [Playlist]) {
            opened += 1
            update {
                state = PlayerState()
                state.disc = identifier
                state.phase = .opening
            }

            update {
                state.phase = .playing
                state.title = 1
                state.titles = [
                    DiscTitle(name: "Top Menu", length: 0, isMenu: true),
                    DiscTitle(name: "Test Feature", length: 180_000, isMenu: false),
                    DiscTitle(name: "First Play", length: 5_000, isMenu: true),
                ]
                state.chapters = [0, 60_000]
                state.chapter = 0
                state.length = 180_000
                state.audio = [Track(id: 1, name: "English")]
                state.audioID = 1
                state.subtitles = [Track(id: 2, name: "English")]
                state.subtitleID = 2
            }
        }

        func resume(title: Int, time: Int64) {
            update {
                state.phase = .playing
                state.title = title
                state.time = time
                state.chapter = time >= 60_000 ? 1 : 0
            }
        }

        func setTitle(_ title: Int) { update { state.title = title } }
        func setChapter(_ chapter: Int) { update { state.chapter = chapter } }
        func setAudio(_ id: Int) { update { state.audioID = id } }
        func setSubtitle(_ id: Int) { update { state.subtitleID = id } }

        private func update(_ body: () -> Void) {
            let old = state
            body()
            if old.phase != state.phase { phaseHistory.append(state.phase) }
            onChange(old, state)
        }
    }

    /// 把 Disc、保护提供者、Player、续播和提示接在一起，模拟 AppDelegate 的打开路径。
    private final class Harness {
        let provider: FakeProtectionProvider
        let player = FakePlayer()
        let positions: ResumeStore
        let functions: FunctionMenu
        private(set) var disc: Disc?
        private(set) var resumeOffer: ResumeStore.Position?
        private(set) var prompt: PlaybackPrompt?

        init(provider: FakeProtectionProvider, positions: ResumeStore = ResumeStore()) {
            self.provider = provider
            self.positions = positions
            functions = FunctionMenu(player: player)
            player.onChange = { [weak self] old, new in
                guard let self else { return }
                if old.isSeekable, !new.isSeekable {
                    self.positions.record(old.disc, title: old.title, time: old.time, length: old.length)
                }
            }
        }

        func open(_ disc: Disc) {
            let problem = disc.check(using: provider)
            let openState = DiscOpenState(problem: problem)
            guard openState.canStartPlayback else {
                prompt = problem.flatMap(PlaybackPromptCatalog.forProblem)
                return
            }

            self.disc = disc
            player.open(disc, identifier: disc.identifier, playlists: disc.playlists)
            resumeOffer = positions.position(for: disc.identifier)
            if case .readyWithMissingStreams(let files) = openState {
                prompt = PlaybackPromptCatalog.forProblem(.missingStreams(files))
            }
        }

        func resumeFromOffer() {
            guard let resumeOffer else { return }
            player.resume(title: resumeOffer.title, time: resumeOffer.time)
            self.resumeOffer = nil
        }

        func tags(for kind: FunctionMenu.Kind) -> [Int] {
            let item = functions.item(kind)
            let menu = item.submenu!
            functions.menuNeedsUpdate(menu)
            return menu.items.filter { $0.isEnabled }.map(\.tag)
        }

        func selectedTags(for kind: FunctionMenu.Kind) -> [Int] {
            let item = functions.item(kind)
            let menu = item.submenu!
            functions.menuNeedsUpdate(menu)
            return menu.items.filter { $0.state == .on }.map(\.tag)
        }
    }

    private func memoryStore() -> ResumeStore {
        final class Box { var data: Data? }
        let box = Box()
        return ResumeStore(load: { box.data }, save: { box.data = $0 })
    }

    @Test func aacsSuccessUsesFakePreparedDataAndOffersResume() throws {
        let fixture = DiscFixture()
        let disc = try fixture.make("AACS success", marker: .aacs)
        let store = memoryStore()
        store.record(disc.identifier, title: 1, time: 90_000, length: 180_000)
        let provider = FakeProtectionProvider(result: .unencrypted)
        let harness = Harness(provider: provider, positions: store)

        harness.open(disc)

        #expect(provider.statusCalls == 1)
        #expect(harness.player.opened == 1)
        #expect(harness.player.phaseHistory == [.opening, .playing])
        #expect(harness.player.state.phase == .playing)
        #expect(harness.prompt == nil)
        #expect(harness.resumeOffer?.time == 90_000)
        harness.resumeFromOffer()
        #expect(harness.player.state.time == 90_000)
        #expect(harness.selectedTags(for: .titles) == [1])
        #expect(harness.tags(for: .chapters) == [0, 1])
        #expect(harness.selectedTags(for: .audio) == [1])
        #expect(harness.selectedTags(for: .subtitles) == [2])
    }

    @Test func aacsUnavailableBlocksPlayerAndShowsAacsPrompt() throws {
        let fixture = DiscFixture()
        let disc = try fixture.make("AACS unavailable", marker: .aacs)
        let provider = FakeProtectionProvider(result: .needsAACS)
        let harness = Harness(provider: provider)

        harness.open(disc)

        #expect(provider.statusCalls == 1)
        #expect(harness.player.opened == 0)
        #expect(harness.player.state.phase == .idle)
        #expect(harness.prompt?.kind == "needsAACS")
        #expect(harness.tags(for: .titles).isEmpty)
    }

    @Test func bdPlusInitializationFailureBlocksPlayerWithDistinctPrompt() throws {
        let fixture = DiscFixture()
        let disc = try fixture.make("BD Plus failure", marker: .bdPlus)
        let provider = FakeProtectionProvider(result: .backendFailed)
        let harness = Harness(provider: provider)

        harness.open(disc)

        #expect(harness.player.opened == 0)
        #expect(harness.player.state.phase == .idle)
        #expect(harness.prompt?.kind == "backendFailed")
        #expect(harness.prompt?.kind != "needsBDPlus")
    }

    @Test func unencryptedDiscKeepsTheNormalPlaybackAndMenuPath() throws {
        let fixture = DiscFixture()
        let disc = try fixture.make("unencrypted", marker: .none)
        let provider = FakeProtectionProvider(result: .unencrypted)
        let harness = Harness(provider: provider)

        harness.open(disc)

        #expect(disc.check(using: provider) == nil)
        #expect(harness.player.state.phase == .playing)
        #expect(harness.prompt == nil)
        #expect(harness.tags(for: .titles) == [1])
        #expect(harness.tags(for: .chapters) == [0, 1])
    }
}
