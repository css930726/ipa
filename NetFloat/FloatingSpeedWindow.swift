//
//  FloatingSpeedWindow.swift
//  用画中画（PiP）+ AVSampleBufferDisplayLayer 把自绘的网速表盘浮到桌面/其他 App 之上。
//

import AVFoundation
import AVKit
import UIKit
import Combine

final class FloatingSpeedWindow: NSObject, ObservableObject {

    static let shared = FloatingSpeedWindow()

    @Published private(set) var isFloating = false
    @Published private(set) var statusMessage = ""

    private let monitor = NetworkSpeedMonitor.shared
    private let renderer = SpeedGaugeRenderer(pixelSize: 360)

    private var displayLayer: AVSampleBufferDisplayLayer?
    private var pipController: AVPictureInPictureController?
    private var renderTimer: Timer?
    private var hasBound = false

    private override init() { super.init() }

    var isSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    /// SwiftUI 里的预览视图创建后，把它的 sample buffer layer 交给这里
    func bind(layer: AVSampleBufferDisplayLayer) {
        guard !hasBound else { return }
        hasBound = true

        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.clear.cgColor
        displayLayer = layer

        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer,
                                                               playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        pipController = controller

        enqueueFrame()
    }

    // MARK: - 开关

    func toggle() {
        if isFloating {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard pipController != nil else {
            statusMessage = "悬浮窗组件尚未就绪，请重进一次 App"
            return
        }
        guard isSupported else {
            statusMessage = "这台设备不支持画中画，无法显示悬浮窗"
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            statusMessage = "音频会话启用失败：\(error.localizedDescription)"
        }

        monitor.start()
        enqueueFrame()
        startFrameTimer()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, let pip = self.pipController else { return }
            if pip.isPictureInPictureActive { return }
            if pip.isPictureInPicturePossible {
                pip.startPictureInPicture()
            } else {
                self.statusMessage = "暂时无法启动，请保持在 App 内再点一次"
            }
        }
    }

    func stop() {
        pipController?.stopPictureInPicture()
        stopFrameTimer()
        monitor.stop()
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            // 忽略
        }
        isFloating = false
    }

    // MARK: - 逐帧刷新

    private func startFrameTimer() {
        stopFrameTimer()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.enqueueFrame()
        }
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
    }

    private func stopFrameTimer() {
        renderTimer?.invalidate()
        renderTimer = nil
    }

    private func enqueueFrame() {
        guard let layer = displayLayer else { return }

        if layer.status == .failed {
            layer.flush()
            layer.requiresFlushToResumeDecoding = true
            return
        }
        guard layer.isReadyForMoreMediaData else { return }

        let speed = monitor.speed
        guard let buffer = renderer.makeSampleBuffer(download: speed.download,
                                                     upload: speed.upload) else { return }
        layer.enqueue(buffer)
    }
}

// MARK: - 画中画控制器

extension FloatingSpeedWindow: AVPictureInPictureControllerDelegate {

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.isFloating = true
            self.statusMessage = ""
            self.startFrameTimer()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.isFloating = false
            self.stopFrameTimer()
            self.monitor.stop()
        }
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        DispatchQueue.main.async {
            self.statusMessage = "启动失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 画中画内容回调（必须实现）

extension FloatingSpeedWindow: AVPictureInPictureSampleBufferPlaybackDelegate {

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    setPlaying playing: Bool) {
        if playing {
            startFrameTimer()
        }
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool {
        false
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        // 悬浮窗尺寸变化时补一帧，避免画面拉伸瞬间发虚
        enqueueFrame()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
