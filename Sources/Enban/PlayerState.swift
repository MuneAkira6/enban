import Foundation

/// 碟上的一个标题。0 号是顶层菜单，最后一个是开场（First Play）。
struct DiscTitle: Equatable {
    var name: String?
    /// 毫秒。没放过的标题 libVLC 给 0。
    var length: Int64
    /// 菜单类的标题：没有时间，不能拖进度。不只是 0 号，有的碟把菜单做在别的标题里。
    var isMenu: Bool
}

/// 音轨或字幕。id 是流的 PID。
struct Track: Equatable {
    var id: Int
    var name: String
}

struct PlayerState: Equatable {
    enum Phase: Equatable { case idle, opening, playing, paused, stopped, failed }

    var phase = Phase.idle
    /// 哪张碟（`Disc.identifier`）。和下面的位置一起变，记「看到哪」时不会串到别的碟上。
    var disc = ""
    var title = -1
    var titles: [DiscTitle] = []
    var chapter = -1
    /// 当前标题各章的开始时间，毫秒。
    var chapters: [Int64] = []
    var time: Int64 = 0
    var length: Int64 = 0
    var audio: [Track] = []
    var audioID = -1
    var subtitles: [Track] = []
    var subtitleID = -1
    /// 碟的弹出菜单开着。
    var isPopupOpen = false
    /// 碟自带的名字；没有就是 nil。
    var discName: String?

    var isActive: Bool { phase == .opening || phase == .playing || phase == .paused }
    var inMenu: Bool { titles.indices.contains(title) && titles[title].isMenu }
    /// 能不能拖进度、换章。
    var isSeekable: Bool { isActive && !inMenu && length > 0 }
}

enum Chapters {
    /// 上一章落在哪：进入本章不到 3 秒去上一章，否则回本章开头。
    static func previous(from chapter: Int, at time: Int64, starts: [Int64]) -> Int {
        guard starts.indices.contains(chapter) else { return max(0, chapter - 1) }
        return time - starts[chapter] < 3000 ? max(0, chapter - 1) : chapter
    }
}

enum TimeText {
    /// 毫秒 → `1:23:45`。
    static func string(_ ms: Int64) -> String {
        let s = max(0, ms) / 1000
        return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}
