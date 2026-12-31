import AppKit
import CVLC

/// 播放内核。libVLC 的调用全在这个文件里，别处只读 `state`、只调这里的方法，以后换内核只改这里。
///
/// 线程的规矩：
/// - `libvlc_media_player_*` 几乎都要拿同一把锁，`stop` 全程占着它；而 VLC 打开画面时要同步等主线程。
///   主线程这时去拿锁就会互相等死，所以除 `set_nsobject` 外，全部放在 `queue` 上调。
/// - VLC 的回调里不调 libVLC，只转到主线程。
/// - `state` 和回调都在主线程。
final class Player {
    enum Refusal { case disc, menu, paused, noPopup, resumeFromMenu }

    enum FailureReason: Equatable {
        case blackScreen
        case playbackFailed
        case corruptedFiles
        /// 交给 provider 的碟没能打开。
        case protection(ProtectionFailure)
        case protectionBackendDisconnected

        var isProtection: Bool {
            switch self {
            case .protection, .protectionBackendDisconnected: true
            case .blackScreen, .playbackFailed, .corruptedFiles: false
            }
        }

        var logValue: String {
            switch self {
            case .blackScreen: "black_screen"
            case .playbackFailed: "playback_failed"
            case .corruptedFiles: "corrupted_files"
            case .protection(let failure): failure.rawValue
            case .protectionBackendDisconnected: "protection_backend_disconnected"
            }
        }
    }

    private(set) var state = PlayerState()
    var onChange: (_ old: PlayerState, _ new: PlayerState) -> Void = { _, _ in }
    /// 操作没有生效：碟不允许，或者现在不能做。
    var onRefuse: (Refusal) -> Void = { _ in }
    /// 放不下去了：打不开，或者受保护的碟中途读不出来。缺 provider 的碟打开前就被拦下，不会到这里。
    var onFailure: (FailureReason) -> Void = { _ in }
    /// VLC 新开了画面。图层是新的，颜色要重新设。
    var onVideoOutput: () -> Void = {}

    /// 再往上 VLC 是直接放大，响的地方会削顶、破音（150% 是 3.4 倍）。要更响就调系统或音箱的音量。
    static let maxVolume = 100
    /// 进退 5 秒时目标要挪多少，才会以 5 秒为中心。只能跳到目标之前的关键帧，最多早 1 秒，所以放着时往后补；
    /// 暂停着跳完要多放 1 秒多才停得住，所以往前扣。
    private static let slack = (playing: Int64(400), paused: Int64(-700))

    private let queue = DispatchQueue(label: "enban.player")
    private let vlc: OpaquePointer
    private let mp: OpaquePointer
    private var timer: DispatchSourceTimer?
    private var live = PlayerState()   // 只在 queue 上读写
    private var pendingTitle = -1
    private var deadPolls = 0
    private var pendingResume: PendingResume?
    private var pausedJump: (start: Double, time: Int64)?   // 暂停时跳转，等新画面出来再停住
    private var videoOutputSeen = false
    private var failureHint: FailureReason?
    private var currentDiscPath: URL?
    private var isMuted = false
    private var volume = 100
    private var clock = PlaybackClock()
    private var popupKeyTime = -10.0   // 上次按可能打开弹出菜单的键
    private var overlayTime = -10.0    // 上次 VLC 说开始画菜单
    private var popupTitle = -1        // 在哪个标题里打开过弹出菜单
    private var playlists: [Playlist] = []
    private var isOpening = false      // 从碟的开场放起，还没到菜单或正片
    private var isNewSegment = false   // 播放列表刚开始，还没判断要不要跳过

    /// 要一直留着：读端一关，VLC 那边再写就会收到 SIGPIPE。
    private let menuTrace = Player.traceMenus()

    init?(view: NSView) {
        // 碟按播放器的语言挑菜单、音轨和字幕。不设的话 VLC 一律报英语
        let language = Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier } ?? "en"
        let options = ["--menu-language=\(language)", "--audio-language=\(language)", "--sub-language=\(language)",
                       "--ignore-config", "--no-plugins-scan", "--no-osd", "--no-video-title-show", "--no-snapshot-preview",
                       // 一直装着去隔行滤镜，要不要做由 plugin/deint_gate.c 看画面定
                       "--deinterlace=1", "--deinterlace-mode=yadif2x",
                       // 跳转后不花屏（docs/事实.md「跳转后花屏」）：VLC 不清苹果硬解器里的旧参考帧，所以只用软解；
                       // 缺参考帧的画面不显示。还有一半靠 plugin/psi_first.c
                       "--no-videotoolbox", "--no-avcodec-corrupted",
                       "--audio-resampler=speex", "--speex-resampler-quality=8",   // 和 AirPlay 之类的时钟对不上时，VLC 靠微调采样率跟上
                       "--verbose=\(Trace.isOn ? 1 : 0)"]
        let instance = options.map { strdup($0) }.withUnsafeBufferPointer { strings in
            strings.map { UnsafePointer($0) }.withUnsafeBufferPointer { libvlc_new(Int32(options.count), $0.baseAddress) }
        }
        guard let instance, let player = libvlc_media_player_new(instance) else { return nil }
        vlc = instance
        mp = player
        libvlc_media_player_set_nsobject(mp, Unmanaged.passUnretained(view).toOpaque())   // 必须在主线程，不然有声音没画面

        let me = Unmanaged.passUnretained(self).toOpaque()
        enban_attach_messages(vlc, { context, level, module, message in
            guard level >= 2, let context, let module, let message else { return }
            Unmanaged<Player>.fromOpaque(context).takeUnretainedValue()
                .received(level: Int(level), module: String(cString: module), message: String(cString: message))
        }, me)
        libvlc_event_attach(libvlc_media_player_event_manager(mp), Int32(libvlc_MediaPlayerTitleChanged.rawValue), { _, context in
            guard let context else { return }
            let player = Unmanaged<Player>.fromOpaque(context).takeUnretainedValue()
            // 播放列表一重新开始就会来这个事件，同一个标题也来。碟这时会把弹出菜单关掉
            player.queue.async { (player.live.isPopupOpen, player.isNewSegment) = (false, true) }
        }, me)
        menuTrace?.readabilityHandler = { [weak self] handle in
            // 碟自己关掉弹出菜单（按了菜单里的「关闭」）时，只有这一行看得出来
            guard let self, String(decoding: handle.availableData, as: UTF8.self).contains("_render_page(): popup menu not visible") else { return }
            queue.async { self.live.isPopupOpen = false }
        }
        libvlc_event_attach(libvlc_media_player_event_manager(mp), Int32(libvlc_MediaPlayerVout.rawValue), { event, context in
            guard let event, let context, event.pointee.u.media_player_vout.new_count > 0 else { return }
            let player = Unmanaged<Player>.fromOpaque(context).takeUnretainedValue()
            player.queue.async { player.videoOutputSeen = true }
            DispatchQueue.main.async { player.onVideoOutput() }
        }, me)
    }

    /// 让 libbluray 把菜单的内部记录写进一根管道。文字随版本会变，升级 VLC 后要重验；读不到时只是控制条的位置不准。
    private static func traceMenus() -> FileHandle? {
        guard getenv("BD_DEBUG_FILE") == nil else { return nil }
        signal(SIGPIPE, SIG_IGN)
        let pipe = Pipe()
        let end = pipe.fileHandleForWriting.fileDescriptor
        _ = fcntl(end, F_SETFL, fcntl(end, F_GETFL) | O_NONBLOCK)      // 来不及读就丢掉，不能拖住播放
        let copy = dup(end)                                             // 管道对象释放后还要留着
        setenv("BD_DEBUG_FILE", "/dev/fd/\(copy)", 1)
        setenv("BD_DEBUG_MASK", "0x8800", 1)                            // 菜单（0x8000）和错误（0x800）
        return pipe.fileHandleForReading
    }

    // MARK: 开关

    /// 从碟的开场放起。正在放别的就换掉。
    func open(_ disc: Disc, identifier: String, playlists: [Playlist]) {
        let location = "bluray://" + (disc.root.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")
        queue.async { [self] in
            currentDiscPath = disc.root
            self.playlists = playlists
            guard let media = libvlc_media_new_location(vlc, location) else {
                Trace.diagnostic(component: "libVLC", path: currentDiscPath, returnStatus: "media_not_created", failureStage: "open")
                fail(.playbackFailed)
                return
            }
            libvlc_media_add_option(media, ":bluray-menu")
            libvlc_media_player_set_media(mp, media)
            libvlc_media_release(media)
            live.disc = identifier
            start()
        }
    }

    /// 停止后从头放。
    func restart() {
        queue.async { [self] in start() }
    }

    func stop() {
        queue.async { [self] in halt(.stopped) }
    }

    func close() {
        queue.async { [self] in halt(.idle) }
    }

    /// 退出前调用。`stop` 有可能卡住，所以到时间就直接结束进程。
    func shutdown(timeout: TimeInterval = 1.5, done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + timeout) {
            Trace.write("stop 超时，直接结束")
            _exit(0)
        }
        queue.async { [self] in
            timer?.cancel()
            libvlc_media_player_stop(mp)
            Trace.write("stop 完成")
            DispatchQueue.main.async(execute: done)
        }
    }

    // MARK: 播放

    /// nil 是切换。
    func setPaused(_ paused: Bool?) {
        command { [self] in
            guard paused != (live.phase == .paused) else { return }
            if live.phase == .paused { release(); return }
            // 菜单停住了就按不动，所以菜单里不让停
            if live.inMenu { refuse(.menu); return }
            libvlc_media_player_set_pause(mp, 1)
        }
    }

    func seek(to time: Int64) {
        command { [self] in
            guard live.isSeekable else { refuse(.menu); return }
            jump { setTime(min(max(0, time), live.length)) }
        }
    }

    func skip(_ delta: Int64) {
        command { [self] in
            guard live.isSeekable else { refuse(.menu); return }
            Trace.write("skip \(delta) at \(live.time)")
            let slack = live.phase == .paused ? Self.slack.paused : Self.slack.playing
            let target = min(max(0, live.time + delta), live.length)
            jump { setTime(target, slack: slack) }
        }
    }

    func setChapter(_ chapter: Int) {
        command { [self] in
            guard live.isSeekable else { refuse(.menu); return }
            jump { startChapter(chapter) }
        }
    }

    func nextChapter() {
        command { [self] in
            guard live.isSeekable else { refuse(.menu); return }
            if live.chapter + 1 < live.chapters.count {
                jump { startChapter(live.chapter + 1) }
            } else {
                libvlc_media_player_set_pause(mp, 0)
                libvlc_media_player_set_time(mp, live.length)   // 最后一章：放完，之后按碟的流程走
            }
        }
    }

    func previousChapter() {
        command { [self] in
            guard live.isSeekable else { refuse(.menu); return }
            let target = Chapters.previous(from: live.chapter, at: live.time, starts: live.chapters)
            Trace.write("previous chapter \(live.chapter) at \(live.time) -> \(target)")
            jump { startChapter(target) }
        }
    }

    private func setTime(_ time: Int64, slack: Int64 = 0) {
        libvlc_media_player_set_time(mp, max(0, min(time + slack, max(time, live.length))))
        clock.jump(to: time, at: now)
    }

    private func startChapter(_ chapter: Int) {
        libvlc_media_player_set_chapter(mp, Int32(chapter))
        if live.chapters.indices.contains(chapter) { clock.jump(to: live.chapters[chapter], at: now) }
    }

    /// 暂停时直接跳，VLC 会一直往前读，停在差好几秒的地方。所以静音放开、跳，等时间开始走（新画面出来了）再停住。
    private func jump(_ body: () -> Void) {
        guard live.phase == .paused else { body(); return }
        if pausedJump == nil {
            libvlc_audio_set_mute(mp, 1)
            libvlc_media_player_set_pause(mp, 0)
        }
        body()
        pausedJump = (now, -1)
    }

    private func release() {
        if pausedJump != nil {
            pausedJump = nil
            libvlc_audio_set_mute(mp, isMuted ? 1 : 0)
        }
        libvlc_media_player_set_pause(mp, 0)
    }

    private func finishPausedJump() {
        guard let jump = pausedJump, now - jump.start > 0.3 else { return }
        let time = libvlc_media_player_get_time(mp)
        if jump.time < 0 { pausedJump?.time = time; return }
        guard time != jump.time || now - jump.start > 3 else { return }
        pausedJump = nil
        clock.settle()
        libvlc_media_player_set_pause(mp, 1)
        libvlc_audio_set_mute(mp, isMuted ? 1 : 0)
    }

    /// 接着上次的地方放。
    ///
    /// 多数碟从头到尾不许直接换标题（实测 50 张里有 43 张），但跳时间不受限制。所以先跳过开场，
    /// 停在菜单就替用户按确认（默认项一般是「全部播放」或第一首），进了上次那个标题再跳时间。
    /// 按了还没进去，就请用户自己在菜单里开始，进去后照样会跳。
    func resume(title: Int, time: Int64) {
        command { [self] in
            if live.phase == .paused { release() }
            pendingResume = PendingResume(title: title, time: time)
        }
    }

    private struct PendingResume {
        var title: Int
        var time: Int64
        /// 在哪些标题里直接试过换标题。
        var attempted: Set<Int> = []
        var lastAction = 0.0
        var enterCount = 0
        /// 用户自己在操作，或者已经请用户操作了：只等着进标题。
        var isWaiting = false
    }

    /// 碟不允许时没有返回值，只在日志里有一句，见 `received`。
    func setTitle(_ title: Int) {
        command { [self] in
            if title == 0 { pendingResume?.isWaiting = true } else { (pendingResume, isOpening) = (nil, false) }   // 回菜单多半是去选要接着看的那个
            if live.phase == .paused { release() }
            libvlc_media_player_set_title(mp, Int32(title))
        }
    }

    func topMenu() { setTitle(0) }

    /// 从碟的开场重来。
    func playFromBeginning() {
        command { [self] in
            pendingResume = nil
            (isOpening, isNewSegment) = (true, false)   // 等碟真的换过去再判断
            if live.phase == .paused { release() }
            libvlc_media_player_set_title(mp, Int32(live.titles.count - 1))
        }
    }

    // MARK: 碟的菜单

    enum Key { case up, down, left, right, enter }

    /// 菜单没开时 libbluray 会忽略，不用先判断。
    func press(_ key: Key) {
        command { [self] in
            let mode = switch key {
            case .up: libvlc_navigate_up
            case .down: libvlc_navigate_down
            case .left: libvlc_navigate_left
            case .right: libvlc_navigate_right
            case .enter: libvlc_navigate_activate
            }
            pendingResume?.isWaiting = true
            if key == .enter { popupKeyTime = now }   // 弹出菜单没开时，VLC 会把确认键当成打开它
            libvlc_media_player_navigate(mp, mode.rawValue)
        }
    }

    func togglePopup() {
        command { [self] in
            if live.phase == .paused { refuse(.paused); return }   // 暂停时碟不处理按键
            if live.inMenu { refuse(.menu); return }
            let wasOpen = live.isPopupOpen, pressed = now
            popupKeyTime = pressed
            libvlc_media_player_navigate(mp, libvlc_navigate_popup.rawValue)
            // libVLC 不说菜单开没开。打开时一定会开始画，没画就是关了，或者这里没有弹出菜单
            queue.asyncAfter(deadline: .now() + 0.5) { [self] in
                guard live.isActive, overlayTime < pressed else { return }
                live.isPopupOpen = false
                if !wasOpen, popupTitle != live.title { refuse(.noPopup) }
            }
        }
    }

    // MARK: 声音和字幕

    func setVolume(_ percent: Int) {
        queue.async { [self] in
            volume = min(max(0, percent), Self.maxVolume)
            libvlc_audio_set_volume(mp, Int32(volume))
        }
    }

    func setMuted(_ muted: Bool) {
        queue.async { [self] in
            isMuted = muted
            if pausedJump == nil { libvlc_audio_set_mute(mp, muted ? 1 : 0) }
        }
    }

    func setAudio(_ id: Int) {
        command { [self] in libvlc_audio_set_track(mp, Int32(id)) }
    }

    func setSubtitle(_ id: Int) {
        command { [self] in libvlc_video_set_spu(mp, Int32(id)) }
    }

    // MARK: 内部，都在 queue 上

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    private func command(_ body: @escaping () -> Void) {
        queue.async { [self] in if live.isActive { body() } }
    }

    private func refuse(_ reason: Refusal) {
        DispatchQueue.main.async { [self] in onRefuse(reason) }
    }

    private func start() {
        let disc = live.disc
        live = PlayerState()
        live.disc = disc
        live.phase = .opening
        (isOpening, isNewSegment) = (true, true)
        pendingResume = nil
        pausedJump = nil
        videoOutputSeen = false
        failureHint = nil
        popupTitle = -1
        pendingTitle = -1
        clock = PlaybackClock()
        deadPolls = 0
        publish()
        NativeProviders().export()   // 上一张碟这时已经关掉了：换碟时 set_media 会等它收尾
        libvlc_media_player_play(mp)
        libvlc_audio_set_volume(mp, Int32(volume))
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.1, repeating: 0.1, leeway: .milliseconds(10))
        timer.setEventHandler { [self] in poll() }
        timer.resume()
        self.timer = timer
    }

    private func halt(_ phase: PlayerState.Phase) {
        timer?.cancel()
        timer = nil
        libvlc_media_player_stop(mp)
        let (disc, name) = (live.disc, live.discName)
        live = PlayerState()
        live.phase = phase
        if phase != .idle { (live.disc, live.discName) = (disc, name) }
        publish()
    }

    private func publish() {
        let new = live
        DispatchQueue.main.async { [self] in
            let old = state
            guard old != new else { return }
            state = new
            Trace.state(old, new)
            onChange(old, new)
        }
    }

    private func poll() {
        switch libvlc_media_player_get_state(mp) {
        case libvlc_Playing, libvlc_Buffering: live.phase = pausedJump == nil ? .playing : .paused; deadPolls = 0
        case libvlc_Paused: live.phase = .paused; deadPolls = 0
        case libvlc_Error:
            deadPolls += 1
            if deadPolls >= 5 {
                fail(failureHint ?? (videoOutputSeen ? .playbackFailed : .blackScreen))
            }
            return
        case libvlc_Ended, libvlc_Stopped:
            // 切菜单片段时会短暂报 Ended，连着几次才算数；打不开时报的也是 Ended
            deadPolls += 1
            if deadPolls >= 5 {
                // 保护类的报错 VLC 都会直接结束播放，可能已经过了打开阶段
                if live.phase == .opening || failureHint?.isProtection == true {
                    fail(failureHint ?? (videoOutputSeen ? .playbackFailed : .blackScreen))
                } else {
                    halt(.stopped)
                }
            }
            return
        default: break
        }
        if live.phase == .opening { return }
        finishPausedJump()

        // 碟拒绝换标题时，标题号会先变过去再变回来。连着两次一样才认
        let title = Int(libvlc_media_player_get_title(mp))
        if title != live.title, title != pendingTitle { pendingTitle = title; return }
        pendingTitle = title
        if title != live.title { clock.changeTitle(at: now) }
        live.title = title
        live.titles = readTitles()
        live.chapters = readChapters(of: title)
        live.chapter = Int(libvlc_media_player_get_chapter(mp))
        live.length = live.inMenu ? 0 : max(0, libvlc_media_player_get_length(mp))
        let time = clock.read(max(0, libvlc_media_player_get_time(mp)), at: now, isPlaying: live.phase == .playing)
        live.time = min(time, live.length)
        readTracks()
        skipOpening()
        continueResume()
        publish()
    }

    /// 设置里开了「跳过片头」时，把开场的每一段跳到末尾，之后去哪仍由碟决定。
    private func skipOpening() {
        guard isOpening, isNewSegment, live.phase == .playing, UserDefaults.standard.bool(forKey: "skipOpening") else { return }
        switch segment {
        case .unknown: return
        case .notice: finishSegment()
        case .menu: break
        case .content: isOpening = false
        }
        isNewSegment = false
    }

    private var segment: Segment { Segment(title: live.title, titles: live.titles, playlists: playlists) }

    /// 跳到当前标题的末尾。开场时碟不许换标题、回菜单，跳时间不受限制。正好等于长度时 libbluray 不跳，所以早一点。
    private func finishSegment() {
        Trace.write("segment skipped title \(live.title) length \(live.titles[live.title].length)")
        libvlc_media_player_set_time(mp, live.titles[live.title].length - 300)
    }

    private func continueResume() {
        guard var plan = pendingResume else { return }
        // 换标题被拒时，标题号会短暂变成想去的那个，长度却还是原来那段的，所以要看长度
        if live.title == plan.title, live.length > plan.time {
            setTime(plan.time)
            pendingResume = nil
            return
        }
        guard !plan.isWaiting, now - plan.lastAction > 2, live.titles.indices.contains(live.title) else { return }
        plan.lastAction = now
        if !live.inMenu, plan.attempted.insert(live.title).inserted {
            libvlc_media_player_set_title(mp, Int32(plan.title))
        } else if segment == .notice {
            finishSegment()
        } else if segment == .unknown {
            // 过一会儿再看
        } else if live.inMenu, plan.enterCount < 8 {
            // 菜单的开场动画放完之前不收按键，所以要多按几次
            plan.enterCount += 1
            libvlc_media_player_navigate(mp, libvlc_navigate_activate.rawValue)
        } else {
            plan.isWaiting = true
            refuse(.resumeFromMenu)
        }
        pendingResume = plan
    }

    private func readTitles() -> [DiscTitle] {
        var list: UnsafeMutablePointer<UnsafeMutablePointer<libvlc_title_description_t>?>?
        let count = Int(libvlc_media_player_get_full_title_descriptions(mp, &list))
        guard count > 0, let list else { return [] }
        defer { libvlc_title_descriptions_release(list, UInt32(count)) }
        return (0..<count).map { i in
            guard let t = list[i]?.pointee else { return DiscTitle(name: nil, length: 0, isMenu: false) }
            return DiscTitle(name: t.psz_name.map { String(cString: $0) }, length: t.i_duration, isMenu: t.i_flags != 0)
        }
    }

    private func readChapters(of title: Int) -> [Int64] {
        var list: UnsafeMutablePointer<UnsafeMutablePointer<libvlc_chapter_description_t>?>?
        let count = Int(libvlc_media_player_get_full_chapter_descriptions(mp, Int32(title), &list))
        guard count > 0, let list else { return [] }
        defer { libvlc_chapter_descriptions_release(list, UInt32(count)) }
        return (0..<count).map { list[$0]?.pointee.i_time_offset ?? 0 }
    }

    private func readTracks() {
        if let media = libvlc_media_player_get_media(mp) {
            if let name = libvlc_media_get_meta(media, libvlc_meta_Title) {
                live.discName = String(cString: name)
                libvlc_free(name)
            }
            libvlc_media_release(media)
        }
        live.audio = descriptions(libvlc_audio_get_track_description(mp))
        live.audioID = Int(libvlc_audio_get_track(mp))
        live.subtitles = descriptions(libvlc_video_get_spu_description(mp))
        live.subtitleID = Int(libvlc_video_get_spu(mp))
    }

    /// libVLC 列表里的 -1 是「关闭」，去掉。
    private func descriptions(_ first: UnsafeMutablePointer<libvlc_track_description_t>?) -> [Track] {
        guard let first else { return [] }
        defer { libvlc_track_description_list_release(first) }
        return sequence(first: first, next: { $0.pointee.p_next })
            .filter { $0.pointee.i_id >= 0 }
            .map { Track(id: Int($0.pointee.i_id), name: $0.pointee.psz_name.map { String(cString: $0) } ?? "") }
    }

    /// 在 VLC 的线程上。
    private func received(level: Int, module: String, message: String) {
        if level == 2 {
            guard module == "libbluray", message.hasPrefix("Initializing overlay") else { return }
            queue.async { [self] in
                overlayTime = now
                if overlayTime - popupKeyTime < 0.5, !live.inMenu { (live.isPopupOpen, popupTitle) = (true, live.title) }
            }
            return
        }
        Trace.vlc(level: level, component: module, message: message)
        if module == "dialog", let failure = ProtectionFailure(message: message) {
            queue.async { [self] in
                // 出过画面才读到加密的数据，就是 provider 中途失灵
                failureHint = failure == .stillEncrypted && videoOutputSeen ? .protectionBackendDisconnected : .protection(failure)
            }
            return
        }
        let lower = message.lowercased()
        if level >= 3 && ["corrupt", "malformed", "invalid playlist", "invalid index", "truncated"].contains(where: lower.contains) {
            queue.async { [self] in if failureHint == nil { failureHint = .corruptedFiles } }
        }
        if level >= 4, message.contains("cannot play bd title") {
            queue.async { [self] in if pendingResume == nil { refuse(.disc) } }   // 接着看时会反复试，不用每次都提示
        }
    }

    private func fail(_ reason: FailureReason) {
        Trace.diagnostic(component: "libVLC", path: currentDiscPath, returnStatus: reason.logValue, failureStage: "playback")
        halt(.failed)
        DispatchQueue.main.async { [self] in onFailure(reason) }
    }
}
