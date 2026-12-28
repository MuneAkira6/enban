import Foundation

/// 给进度条用的钟，单位毫秒。VLC 报的时间每秒会往前蹿最多 1 秒多再退回来，换标题后还会残留上一个标题的时间；
/// 开场那种 30 秒的片段里，圆钮就会来回抽。所以自己走表，只拿 VLC 的数慢慢校准。
struct PlaybackClock {
    private var shown = 0.0
    private var readAt = 0.0
    private var raw: Int64 = -1
    private var rawChangedAt = 0.0
    /// 换了标题，VLC 还报着这个旧时间，最多等到 until。
    private var stale: (raw: Int64, until: Double)?
    /// 刚跳过，VLC 还没到附近，最多等到这时。
    private var jumpingUntil: Double?
    /// 刚跳到。VLC 先一口气读进几秒再歇着，歇着时它的数冻在这里，画面却在走；等它变了才拿来校准，最多等到 until。
    private var landed: (raw: Int64, until: Double)?
    private var followsRaw = false

    private static let gain = 0.03, tooFar = 3000.0

    mutating func changeTitle(at now: Double) {
        shown = 0
        stale = (raw, now + 1.5)
        jumpingUntil = nil
        landed = nil
    }

    /// 要跳到这里：先显示目标，等 VLC 到了附近再接着走。
    mutating func jump(to time: Int64, at now: Double) {
        shown = Double(max(0, time))
        stale = nil
        jumpingUntil = now + 3
        landed = nil
    }

    /// 下一次直接用 VLC 的数：暂停着跳完，停在哪就显示哪。
    mutating func settle() { followsRaw = true }

    mutating func read(_ value: Int64, at now: Double, isPlaying: Bool) -> Int64 {
        if value != raw { rawChangedAt = now }
        raw = value
        let elapsed = (now - readAt) * 1000
        readAt = now
        if let stale {
            if value == stale.raw, now < stale.until { return Int64(shown) }
            self.stale = nil
            shown = Double(value) > Self.tooFar ? Double(value) : 0
        } else if let until = jumpingUntil {
            let arrived = abs(Double(value) - shown) <= 1500
            if !arrived, now < until { return Int64(shown) }
            jumpingUntil = nil
            if arrived { landed = (value, now + 5) }
        } else if followsRaw {
            shown = Double(value)
        }
        followsRaw = false
        if let mark = landed, value != mark.raw || now >= mark.until { landed = nil }
        // 盘在转起来或者缓冲时，VLC 的数会停住，表也停
        let step = isPlaying && (landed != nil || now - rawChangedAt < 2) ? elapsed : 0
        let error = landed != nil ? 0 : Double(value) - (shown + step)
        if abs(error) > Self.tooFar { shown = Double(value) }               // 碟自己跳了
        else if step > 0 { shown = max(shown, shown + step + error * Self.gain) }
        return Int64(shown)
    }
}
