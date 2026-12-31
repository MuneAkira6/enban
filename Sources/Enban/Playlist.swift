import Foundation

/// 播放列表（`BDMV/PLAYLIST/*.mpls`）里我们用得到的部分。格式照 libbluray 的 `mpls_parse.c`。
struct Playlist: Equatable {
    /// 各段用到的片段号，对应 `STREAM/<片段号>.m2ts`。
    var clips: [String] = []
    /// 毫秒。
    var duration: Int64 = 0
    /// 第一段里的音轨。PID 就是 libVLC 给的音轨编号。
    var audio: [Int: AudioFormat] = [:]
    /// 第一段里各条字幕的语言，键也是 PID。
    var subtitles: [Int: String] = [:]
    /// 第一段里有菜单（按钮）。
    var hasMenu = false

    /// libVLC 不说在放哪个播放列表，只能用标题的长度认。
    func lasts(_ length: Int64) -> Bool { abs(duration - length) < 50 }

    /// 坏了的文件读到哪算哪。
    init(data: Data) {
        let bytes = [UInt8](data)
        func number(_ at: Int, _ length: Int) -> Int? {
            guard at >= 0, at + length <= bytes.count else { return nil }
            return bytes[at..<(at + length)].reduce(0) { $0 << 8 | Int($1) }
        }
        func text(_ at: Int, _ length: Int) -> String? {
            at >= 0 && at + length <= bytes.count ? String(decoding: bytes[at..<(at + length)], as: UTF8.self) : nil
        }
        guard text(0, 4) == "MPLS", let start = number(8, 4), let count = number(start + 6, 2) else { return }
        var item = start + 10, ticks = 0                       // 时间单位是 1/45000 秒
        for index in 0..<count {
            guard let length = number(item, 2), let clip = text(item + 2, 5) else { break }
            clips.append(clip)
            if let begin = number(item + 14, 4), let end = number(item + 18, 4) { ticks += max(0, end - begin) }
            if index == 0, let flags = number(item + 11, 2) {
                let angles = flags & 0x10 != 0 ? number(item + 34, 1) ?? 1 : 0
                let table = item + 34 + (angles > 0 ? 2 + (angles - 1) * 10 : 0)
                var stream = table + 16
                let videoCount = number(table + 4, 1) ?? 0, audioCount = number(table + 5, 1) ?? 0
                hasMenu = (number(table + 7, 1) ?? 0) > 0
                for i in 0..<(videoCount + audioCount + (number(table + 6, 1) ?? 0)) {
                    // 两小块：流在哪（PID），流是什么（编码等），各自开头是长度
                    guard let entry = number(stream, 1), let kind = number(stream + 1, 1),
                          let pid = number(stream + (kind == 1 ? 2 : kind == 2 ? 4 : 3), 2),
                          let attributes = number(stream + 1 + entry, 1), let coding = number(stream + 2 + entry, 1),
                          let format = number(stream + 3 + entry, 1), let language = text(stream + 4 + entry, 3) else { break }
                    if coding == 0x90 { subtitles[pid] = text(stream + 3 + entry, 3) }      // 图形字幕没有「格式」那一字节
                    else if i >= videoCount, i < videoCount + audioCount { audio[pid] = AudioFormat(coding: coding, channels: format >> 4, rate: format & 15, language: language) }
                    stream += 2 + entry + attributes
                }
            }
            item += 2 + length
        }
        duration = Int64(ticks / 45)
    }
}

struct AudioFormat: Equatable {
    var coding: Int
    var channels: Int
    var rate: Int
    var language: String

    /// 例：`LPCM 2.0 96 kHz`、`DTS-HD MA 多声道`。碟上只写「多声道」，不分 5.1 和 7.1。
    var label: String {
        let codec = [0x80: "LPCM", 0x81: "Dolby Digital", 0x82: "DTS", 0x83: "Dolby TrueHD", 0x84: "Dolby Digital Plus",
                     0x85: "DTS-HD HR", 0x86: "DTS-HD MA"][coding]
        let layout = [1: "1.0", 3: "2.0", 6: tr("Multichannel"), 12: tr("Multichannel")][channels]
        let sampleRate = [4: "96 kHz", 5: "192 kHz", 12: "192 kHz", 14: "96 kHz"][rate]
        return [codec, layout, sampleRate].compactMap { $0 }.joined(separator: " ")
    }
}
