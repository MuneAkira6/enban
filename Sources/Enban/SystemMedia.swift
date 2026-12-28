import AppKit
import MediaPlayer

/// 和系统打交道的两件事：媒体键（连同控制中心里的「播放中」），放的时候不让屏幕休眠。
final class SystemMedia {
    private var awake: NSObjectProtocol?

    init(pause: @escaping (Bool?) -> Void, next: @escaping () -> Void, previous: @escaping () -> Void, seek: @escaping (Int64) -> Void) {
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.addTarget { _ in pause(nil); return .success }
        center.playCommand.addTarget { _ in pause(false); return .success }
        center.pauseCommand.addTarget { _ in pause(true); return .success }   // 摘下耳机时也会来，已经停着就不能再放起来
        center.nextTrackCommand.addTarget { _ in next(); return .success }
        center.previousTrackCommand.addTarget { _ in previous(); return .success }
        center.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            seek(Int64(event.positionTime * 1000))
            return .success
        }
    }

    func update(from old: PlayerState, to new: PlayerState, title: String) {
        let isPlaying = new.phase == .playing
        if isPlaying, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "playing")
        } else if !isPlaying, let token = awake {      // 暂停和停止后就放开
            ProcessInfo.processInfo.endActivity(token)
            awake = nil
        }
        let info = MPNowPlayingInfoCenter.default()
        guard new.isActive else {
            info.nowPlayingInfo = nil
            info.playbackState = .stopped
            return
        }
        // 系统自己按速度推算时间，只在有跳动时告诉它
        let jumped = abs(new.time - old.time) > 1500
        guard jumped || old.phase != new.phase || old.title != new.title || old.length != new.length || old.discName != new.discName else { return }
        info.nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPMediaItemPropertyPlaybackDuration: Double(new.length) / 1000,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(new.time) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        info.playbackState = isPlaying ? .playing : .paused
    }
}
