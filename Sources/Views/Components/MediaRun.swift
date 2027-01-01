import AVFoundation
import SwiftUI

@MainActor
final class MediaRun: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var busy = false
    @Published private(set) var playing = false
    @Published private(set) var audioReady = false
    @Published private(set) var preview: UIImage?
    private(set) var imagePrompt = ""
    @Published private(set) var image: Data?
    @Published var error: String?
    private var player: AVAudioPlayer?
    private var task: Task<Void, Never>?

    func start(_ service: MediaEndpoint, text: String) {
        clear()
        busy = true
        task = Task { [weak self] in
            do {
                let data = try await MediaClient.generate(service, input: text)
                try Task.checkCancellation()
                guard let self else { return }
                if service.kind == .image {
                    let preview = await Task.detached { GalleryImageLoader.thumbnail(data, pixels: 1120) }.value
                    try Task.checkCancellation()
                    self.busy = false
                    self.imagePrompt = text
                    self.preview = preview
                    self.image = data
                } else {
                    self.busy = false
                    do {
                        let audio = try AVAudioPlayer(data: data)
                        audio.delegate = self
                        self.player = audio
                        self.audioReady = true
                        self.play()
                    } catch {
                        self.error = "无法播放返回的音频，请检查音频字段，建议使用 MP3 或 WAV。"
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.busy = false
                self?.error = (error as? MediaFailure)?.errorDescription ?? "请求失败，请检查网络、接口地址和本地网络权限。"
            }
        }
    }

    func clear() {
        task?.cancel()
        task = nil
        busy = false
        stop()
        player = nil
        audioReady = false
        preview = nil
        image = nil
        error = nil
    }

    func play() {
        guard let player else { return }
        error = nil
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
            player.currentTime = 0
            playing = player.play()
            if !playing { throw MediaFailure("播放失败") }
        } catch {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            self.error = "播放失败，请检查音频格式和设备输出。"
        }
    }

    func stop() {
        guard playing else { return }
        player?.stop()
        playing = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == id else { return }
            self.stop()
            if !flag { self.error = "音频播放中断。" }
        }
    }
}

struct MediaRunSection: View {
    @ObservedObject var job: MediaRun
    let service: MediaEndpoint
    let text: String
    var testing = false

    var body: some View {
        Section {
            if job.busy {
                HStack(spacing: 10) {
                    ProgressView().tint(TavoPalette.champagne)
                    LiquidShimmerText(
                        text: "正在\(service.kind.action)…",
                        baseColor: TavoPalette.textPrimary,
                        highlightColor: TavoPalette.champagneSoft,
                        font: .subheadline.weight(.medium)
                    )
                    Spacer()
                    Button("取消") { job.clear() }
                        .foregroundColor(TavoPalette.textSecondary)
                }
            } else {
                ChampagnePillButton(
                    title: testing ? (service.kind == .speech ? "试听接口" : "测试生图") : service.kind.action,
                    icon: service.kind.icon,
                    fullWidth: true,
                    isDisabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    job.start(service, text: text)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            if job.audioReady {
                Button {
                    if job.playing { job.stop() } else { job.play() }
                } label: {
                    Label(job.playing ? "停止播放" : "重新播放", systemImage: job.playing ? "stop.fill" : "play.fill")
                }
            }
            if let preview = job.preview {
                Image(uiImage: preview).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
            }
            if let error = job.error {
                Text(error).font(.footnote).foregroundColor(.red)
            }
        } footer: {
            Text("点击后将把上方内容发送至所选接口，服务商可能收费。取消会停止本机等待，服务端可能继续执行。")
        }
    }
}
