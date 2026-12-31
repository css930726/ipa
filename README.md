# 网速球（NetFloat）

iOS 实时网速悬浮窗，仿 360 悬浮球的圆形表盘，**用公开 API 实现**，不需要越狱。

原理：iOS 普通 App 无法直接往桌面上叠加窗口，唯一被系统允许「浮在其他 App 之上」的公开能力是**画中画（PiP）**。
本工程把自绘的表盘渲染成视频帧（`CVPixelBuffer` → `CMSampleBuffer`）喂给 `AVSampleBufferDisplayLayer`，
再由 `AVPictureInPictureController` 显示成系统级悬浮窗。因为是「正在播放视频」，App 在后台不会被挂起，
所以网速可以持续刷新——这一点正好解决「切到桌面就卡住不动」的问题。

---

## 目录结构

```
NetFloat/
├── project.yml                     # XcodeGen 工程描述（CI 里用它生成 .xcodeproj）
├── NetFloat/
│   ├── NetFloatApp.swift
│   ├── ContentView.swift           # 主界面：速率 / 预览 / 开关
│   ├── NetworkSpeedMonitor.swift   # getifaddrs 采样收发字节 → 速率
│   ├── SpeedGaugeRenderer.swift    # 画圆形表盘 + 生成 CMSampleBuffer
│   ├── FloatingSpeedWindow.swift   # 画中画控制器、逐帧刷新
│   ├── Info.plist                  # 含 UIBackgroundModes=audio
│   └── Assets.xcassets             # AppIcon（1024）
└── .github/workflows/build.yml     # 云端 macOS 自动打出未签名 ipa
```

## 一、没有 Mac 也能出 ipa（GitHub Actions）

1. 在 GitHub 新建一个仓库（私有公开都行），把本目录下所有文件推到仓库根目录。
2. 打开仓库 → **Actions** → 左侧 `Build unsigned IPA` → 右上 **Run workflow**。
3. 约 3~5 分钟后，在运行详情页底部 **Artifacts** 下载 `NetFloat-unsigned-ipa`（是一个 zip）。
4. 解压得到 `NetFloat.ipa`（未签名，不能直接装，交给签名工具处理）。

> 这个 ipa 里没有签名，安装前必须用自己的证书/Apple ID 重签。

## 二、签名安装（Windows 上也能做）

| 工具 | 适用 | 说明 |
| --- | --- | --- |
| **Sideloadly** | 免费 Apple ID / 开发者证书 | 拖入 ipa，填 Apple ID，自动申请描述文件并签名安装，最省事 |
| **AltStore / SideStore** | 免费 Apple ID | 需要电脑端 AltServer，可自动 7 天续签 |
| **ESign / 轻松签** | 已有 p12 证书 + mobileprovision | 手机上直接重签，适合有企业/个人证书的人 |

免费 Apple ID 签名的有效期是 **7 天**，过期后重签一次即可；付费开发者账号是 1 年。

安装后如果是 iOS 16+，到「设置 → 通用 → VPN与设备管理」信任证书；
iOS 17+ 还要在「设置 → 隐私与安全性 → 开发者模式」打开并重启。

## 三、使用

1. 打开 App，点「开启悬浮球」。
2. 悬浮窗出现后可以直接拖到屏幕任意角落，点它会出现系统的「还原 / 关闭」按钮。
3. 回到桌面或切到别的 App，悬浮球会继续刷新（每 0.5 秒）。

## 四、按自己喜好改

| 想改什么 | 改哪里 |
| --- | --- |
| 表盘配色、圆环粗细 | `SpeedGaugeRenderer.swift` 里的 `inset` / `lineWidth` / 颜色 |
| 刷新频率 | `FloatingSpeedWindow.startFrameTimer()` 的 `0.5` |
| 圆环刻度算法 | `SpeedGaugeRenderer.progressFraction`（默认对数刻度 1B/s ~ 10MB/s） |
| 悬浮窗清晰度 | `SpeedGaugeRenderer(pixelSize: 360)`，调到 540 会更清晰一点 |
| Bundle ID | `project.yml` 里的 `PRODUCT_BUNDLE_IDENTIFIER`（重签时一般会被签名工具覆盖） |

## 五、已知限制（先说清楚，避免踩坑）

- **窗口形状**：画中画窗口由系统渲染，是**圆角矩形**，不能做成真正的透明圆形。本工程的表盘铺满窗口，
  四角与表盘底色同色，看起来就是一个圆形球。想要真正的透明圆球只能走越狱插件（Theos + 私有 API 注入桌面进程）。
- 系统会在悬浮窗上叠加「还原 / 关闭 / 暂停」控件，这是画中画自带的，无法去掉。
- 极少数情况下系统会主动结束画中画（例如内存紧张），重新打开 App 再点一次即可。
- 只统计 en/pdp_ip/utun 网卡的字节数，AirDrop、本机回环不计入。

## 六、有 Mac 的话

```bash
brew install xcodegen
xcodegen generate
open NetFloat.xcodeproj   # 选自己的 Team，直接 Run 到真机
```
