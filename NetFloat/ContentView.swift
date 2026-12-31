//
//  ContentView.swift
//  主界面：实时速率 + 预览 + 开关
//

import SwiftUI
import AVKit

struct ContentView: View {

    @StateObject private var window = FloatingSpeedWindow.shared
    @StateObject private var monitor = NetworkSpeedMonitor.shared

    var body: some View {
        ZStack {
            Color(red: 0.043, green: 0.055, blue: 0.075)
                .ignoresSafeArea()

            VStack(spacing: 22) {

                VStack(spacing: 6) {
                    Text("实时网速悬浮球")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(.white)
                    Text("开启后以画中画形式浮在桌面和其他 App 之上")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                }

                PiPPreviewView()
                    .frame(width: 176, height: 176)

                HStack(spacing: 12) {
                    statBlock(title: "下载", value: SpeedGaugeRenderer.split(monitor.speed.download))
                    statBlock(title: "上传", value: SpeedGaugeRenderer.split(monitor.speed.upload))
                }

                Button {
                    window.toggle()
                } label: {
                    Text(window.isFloating ? "关闭悬浮球" : "开启悬浮球")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(window.isFloating ? .white : .black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            Capsule().fill(window.isFloating
                                           ? Color.white.opacity(0.12)
                                           : Color(red: 0.16, green: 0.84, blue: 0.72))
                        )
                }
                .buttonStyle(.plain)

                if !window.statusMessage.isEmpty {
                    Text(window.statusMessage)
                        .font(.system(size: 12))
                        .foregroundColor(Color(red: 1.0, green: 0.62, blue: 0.35))
                        .multilineTextAlignment(.center)
                }

                Text("开启后会自动缩小成悬浮窗，可拖动到任意位置；\n点悬浮窗上的「还原」按钮可回到 App 关闭它。")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.35))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 32)
        }
        .onAppear {
            if !window.isFloating {
                monitor.start()
            }
        }
    }

    private func statBlock(title: String, value: (value: String, unit: String)) -> some View {
        VStack(spacing: 5) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.45))
            Text("\(value.value) \(value.unit)")
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white.opacity(0.9))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 画中画预览（直接复用同一个 AVSampleBufferDisplayLayer）

struct PiPPreviewView: UIViewRepresentable {

    func makeUIView(context: Context) -> PiPPreviewLayerView {
        let view = PiPPreviewLayerView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        FloatingSpeedWindow.shared.bind(layer: view.sampleBufferLayer)
        return view
    }

    func updateUIView(_ uiView: PiPPreviewLayerView, context: Context) {}
}

final class PiPPreviewLayerView: UIView {

    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    var sampleBufferLayer: AVSampleBufferDisplayLayer {
        layer as! AVSampleBufferDisplayLayer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        sampleBufferLayer.frame = bounds
    }
}
