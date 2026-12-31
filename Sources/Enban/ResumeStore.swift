import CryptoKit
import Foundation

/// 每张碟上次看到哪。用碟的内容认碟，不记文件夹路径：挪了地方、改了名字也认得。
struct ResumeStore {
    struct Position: Codable, Equatable {
        var title: Int
        /// 毫秒。
        var time: Int64
        var saved: Date
    }

    static let limit = 200
    /// 存在哪。测试时换成内存里的。
    var load: () -> Data? = { UserDefaults.standard.data(forKey: "positions") }
    var save: (Data?) -> Void = { UserDefaults.standard.set($0, forKey: "positions") }

    private var all: [String: Position] {
        get { load().flatMap { try? JSONDecoder().decode([String: Position].self, from: $0) } ?? [:] }
        nonmutating set { save(try? JSONEncoder().encode(newValue)) }
    }

    func position(for disc: String) -> Position? { all[disc] }

    /// 开头和结尾各一分钟不算：没开始看，或者已经看完了。不到两分钟的片段不记，也不能把正片的位置抹掉。
    func record(_ disc: String, title: Int, time: Int64, length: Int64, at date: Date = .now) {
        guard time > 60_000, length > 120_000 else { return }
        var list = all
        list[disc] = length - time > 60_000 ? Position(title: title, time: time, saved: date) : nil
        if list.count > Self.limit, let oldest = list.min(by: { $0.value.saved < $1.value.saved }) { list[oldest.key] = nil }
        all = list
    }
}

extension Disc {
    /// 播放列表和流程文件的摘要。同一套里的几张碟流程常常一样，播放列表不会。
    var identifier: String {
        let folder = root.appendingPathComponent("BDMV/PLAYLIST")
        let lists = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let files = lists.filter { $0.pathExtension.lowercased() == "mpls" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var hash = SHA256()
        for file in [root.appendingPathComponent("BDMV/MovieObject.bdmv")] + files {
            hash.update(data: (try? Data(contentsOf: file)) ?? Data())
        }
        return hash.finalize().prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
