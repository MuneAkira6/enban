import Foundation

/// 播放流程对用户可见的提示。文字键和动态参数分开，测试可以在不弹 NSAlert 的情况下验证提示分支。
struct PlaybackPrompt: Equatable {
    let kind: String
    let titleKey: String
    let detailKey: String
    let arguments: [String]

    init(kind: String, titleKey: String, detailKey: String, arguments: [String] = []) {
        self.kind = kind
        self.titleKey = titleKey
        self.detailKey = detailKey
        self.arguments = arguments
    }
}

enum PlaybackPromptCatalog {
    static func forProblem(_ problem: Disc.Problem) -> PlaybackPrompt? {
        switch problem {
        case .missingStreams(let files):
            return PlaybackPrompt(
                kind: "missing",
                titleKey: "Some files are missing from this disc.",
                detailKey: "The parts that use them cannot be played: %@",
                arguments: files.map { "BDMV/STREAM/\($0)" })
        case .structureCorrupted:
            return PlaybackPrompt(
                kind: "structureCorrupted",
                titleKey: "Disc structure is damaged.",
                detailKey: "The BDMV structure or required files may be damaged.")
        case .protection(.unencrypted), .protection(.delegated):
            return nil
        case .protection(.needsAACS):
            return PlaybackPrompt(
                kind: "needsAACS",
                titleKey: "AACS backend required.",
                detailKey: "The authorized AACS protection backend is missing. Playback did not start.")
        case .protection(.needsBDPlus):
            return PlaybackPrompt(
                kind: "needsBDPlus",
                titleKey: "BD+ backend required.",
                detailKey: "The authorized BD+ protection backend is missing. Playback did not start.")
        case .protection(.backendUnavailable):
            return PlaybackPrompt(
                kind: "backendUnavailable",
                titleKey: "Protection backend not found.",
                detailKey: "No authorized protection backend was found for this disc. Playback did not start.")
        case .protection(.backendFailed):
            return PlaybackPrompt(
                kind: "backendFailed",
                titleKey: "Protection backend initialization failed.",
                detailKey: "The authorized protection backend could not initialize this disc. Playback did not start.")
        }
    }

    static func forFailure(_ reason: Player.FailureReason) -> PlaybackPrompt {
        switch reason {
        case .blackScreen:
            return PlaybackPrompt(
                kind: "blackScreen",
                titleKey: "Black screen.",
                detailKey: "No video output was produced. Check the disc structure or the playback engine.")
        case .playbackFailed:
            return PlaybackPrompt(
                kind: "playbackFailed",
                titleKey: "Playback failed.",
                detailKey: "The playback engine stopped before playback could continue.")
        case .corruptedFiles:
            return PlaybackPrompt(
                kind: "corruptedFiles",
                titleKey: "Disc files may be damaged.",
                detailKey: "The playback engine reported damaged or invalid BDMV files.")
        case .protection(.aacsConfigurationMissing), .protection(.aacsKeyUnavailable),
             .protection(.aacsCertificateUnavailable):
            return PlaybackPrompt(
                kind: "authorizationUnavailable",
                titleKey: "The protection backend cannot authorize this disc.",
                detailKey: "The backend was loaded, but its authorization data is missing or not valid for this disc.")
        case .protection(.aacsCertificateRevoked):
            return PlaybackPrompt(
                kind: "certificateRevoked",
                titleKey: "The drive rejected the protection backend's certificate.",
                detailKey: "This drive has revoked the certificate the backend uses. The disc is not the problem. Try a different backend.")
        case .protection(.aacsOpenFailed), .protection(.aacsDriveFailed):
            return PlaybackPrompt(
                kind: "backendRefused",
                titleKey: "The protection backend could not open this disc.",
                detailKey: "Check that the backend is activated in its own app, and that the disc is readable.")
        case .protection(.stillEncrypted):
            return PlaybackPrompt(
                kind: "stillEncrypted",
                titleKey: "This disc is still encrypted.",
                detailKey: "The protection backend was loaded, but it did not make this disc readable.")
        case .protection:
            return PlaybackPrompt(
                kind: "backendFailed",
                titleKey: "Protection backend initialization failed.",
                detailKey: "The authorized protection backend could not initialize this disc. Playback did not start.")
        case .protectionBackendDisconnected:
            return PlaybackPrompt(
                kind: "protectionBackendDisconnected",
                titleKey: "Protection backend disconnected.",
                detailKey: "The protection backend stopped during playback. Playback was stopped.")
        }
    }
}
