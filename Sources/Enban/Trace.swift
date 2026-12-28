import Foundation

/// 排查问题用的记录。设了环境变量 `ENBAN_LOG=<文件>` 才写。
enum Trace {
    private static let file: UnsafeMutablePointer<FILE>? =
        ProcessInfo.processInfo.environment["ENBAN_LOG"].flatMap { fopen($0, "a") }
    private static let start = ProcessInfo.processInfo.systemUptime
    static var isOn: Bool { file != nil }

    static func write(_ line: @autoclosure () -> String) {
        guard let file else { return }
        fputs(String(format: "%.3f %@\n", ProcessInfo.processInfo.systemUptime - start, line()), file)
        fflush(file)
    }

    /// 记录可用于排查的诊断字段。路径只保留光盘的技术目录，卷名和用户目录都不写入。
    static func diagnostic(component: String, path: URL?, returnStatus: String, failureStage: String) {
        write("diagnostic component=\(safeField(component)) path=\(redactedPath(path)) "
            + "return_status=\(safeField(returnStatus)) failure_stage=\(safeField(failureStage))")
    }

    /// 记录 VLC 的状态文本时去掉可能包含用户路径或保护材料的内容。
    static func vlc(level: Int, component: String, message: String) {
        let lower = message.lowercased()
        let sensitive = ["private key", "key material", "certificate", "unit_key", "secret", "license"]
        let safeMessage: String
        if sensitive.contains(where: lower.contains) {
            safeMessage = "<sensitive message redacted>"
        } else {
            let safeFragments = [
                "too late to be displayed", "playback too late", "playback too early", "timing screwed",
                "underflow", "audiounitstart failed", "cannot play bd title", "corrupt", "malformed",
                "invalid playlist", "invalid index", "truncated"
            ].filter(lower.contains)
            safeMessage = safeFragments.isEmpty ? "<message omitted>" : safeFragments.joined(separator: ";")
        }
        diagnostic(component: "libVLC/\(component)", path: nil, returnStatus: "level_\(level)", failureStage: "message")
        write("vlc[\(level)] \(safeField(component)): \(safeMessage)")
    }

    private static func safeField(_ value: String) -> String {
        value.replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "\n", with: "_")
            .replacingOccurrences(of: "\r", with: "_")
    }

    static func redactedPath(_ url: URL?) -> String {
        guard let url else { return "<none>" }
        let components = url.standardizedFileURL.path.split(separator: "/").map(String.init)
        if let index = components.lastIndex(of: "BDMV") {
            return "<source>/" + components[index...].joined(separator: "/")
        }
        if components.first == "Volumes" { return "/Volumes/<volume>" }
        return "<selected-folder>"
    }

    /// 时间一直在变，单独每秒写一行；暂停时变了就写，读数要准。
    static func state(_ old: PlayerState, _ new: PlayerState) {
        guard file != nil else { return }
        if old.time / 1000 != new.time / 1000 || (new.phase == .paused && old.time != new.time) { write("time \(new.time)") }
        var a = old, b = new
        a.time = 0
        b.time = 0
        guard a != b else { return }
        write("state \(new.phase) title \(new.title)/\(new.titles.count) menu \(new.inMenu) chapter \(new.chapter)/\(new.chapters.count) "
            + "time \(new.time)/\(new.length) audio \(new.audioID)/\(new.audio.count) sub \(new.subtitleID)/\(new.subtitles.count) popup \(new.isPopupOpen)")
    }
}
