<div align="center">

<img src="Assets/AppIcon/neiro-icon-1024.png" width="128" height="128" alt="Neiro App Icon" />

# Neiro

**基于 Swift 6 与 SwiftUI 构建的原生 iOS / macOS YouTube Music 客户端。**

[![Platform](https://img.shields.io/badge/Platform-iOS%2018%2B%20%7C%20macOS%2015%2B-000000?logo=apple)](https://github.com/Reukix/Neiro)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![License: AGPL v3](https://img.shields.io/badge/License-AGPL%20v3-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Reukix/Neiro?label=Release)](https://github.com/Reukix/Neiro/releases)

[English](README.md) · **简体中文**

</div>

---

## 简介

Neiro 是一款面向 Apple 生态的原生 YouTube Music 客户端，采用 Swift 6 和 SwiftUI 编写，底层共用纯 Swift 引擎 **YTMKit**，实现 InnerTube 接口浏览、音频流解析、Opus 封装播放与多源同步歌词。

- **`ios` 分支（默认分支）**：包含完整的 iOS / iPadOS 客户端（`NeiroiOS/`）以及 macOS 客户端与 `YTMKit`。
- **`main` 分支**：初始 macOS 基线版本（`Sources/Neiro/` + `Sources/YTMKit/`）。

---

## 功能特性

### iOS & iPadOS（`NeiroiOS`）

- **播放与音频引擎**
  - 双轨 `AVPlayer` 引擎，支持平滑 **交叉淡入淡出（Crossfade）**（0–12 秒）
  - 支持高音质 **Opus**（本地回环服务转封装）与 **AAC** 串流，提供 4 档音质选择
  - **5 段均衡器（EQ）**（预设 + 自定义增益）、**倍速播放**（0.5x–2.0x）、响度均衡、睡眠定时、相似歌曲自动续播及队列持久化
  - **离线下载管理**与 **AirPlay** 音频路由切换
- **界面与多形态适配**
  - 流体 **`MeshGradient`** 播放页动态背景，支持 **120Hz ProMotion** 高刷
  - **Liquid Glass** 悬浮迷你播放条与灵动岛融合顶栏
  - **iPhone 横屏 3D Cover Flow** 模式，支持封面翻转查看曲目信息
  - **iPad 与折叠屏双栏自适应布局**，支持展开侧边实时歌词与播放队列抽屉
  - 内置 7 套主题强调色（默认 Apple Music 红）及自定义取色器
  - 原生支持 **简体中文** 与 **English**
- **歌词、发现与曲库**
  - 同步歌词（YouTube Music / LRCLIB / 中文歌词与翻译），支持时间轴微调、灵动岛/播放状态实时歌词与 **歌词海报分享**
  - 首页（缓存心情标签）、探索（全球榜单 `ZZ`、心情与流派）、搜索、曲库（歌单、喜欢的歌曲、历史记录、离线下载）、歌单新建与编辑、歌曲评论及 YouTube Music 多频道账号切换

### macOS（`Sources/Neiro`）

- 原生 SwiftUI macOS 15+ 客户端，支持菜单栏常驻与独立迷你播放器
- 支持 Opus / AAC 播放、离线下载、睡眠定时、本地数据库持久化队列与历史
- 支持同步歌词、Discord Rich Presence、系统通知与 GitHub Release 自动更新检测

---

## 安装方式

### iOS（未签名 IPA）

1. 前往 [Releases](https://github.com/Reukix/Neiro/releases) 页面下载 `Neiro-*-unsigned.ipa`。
2. 该安装包为 **完全未签名** 版本（不含签名与描述文件），可使用以下工具签名安装：
   - **TrollStore**（支持的系统版本）
   - **SideStore**、**AltStore**、**Sideloadly**、**ESign**、**Feather** 或 **LiveContainer**

> 系统要求：**iOS 18.0+**（`arm64`，支持 iPhone 与 iPad）。

### macOS

1. 前往 [Releases](https://github.com/Reukix/Neiro/releases) 页面下载对应架构的压缩包：
   - **Apple Silicon（M 系列芯片）**：`Neiro.zip`
   - **Intel Mac（`x86_64`）**：`Neiro-intel.zip`
2. 解压后将 `Neiro.app` 拖入 `/Applications`（应用程序）文件夹。
3. 由于发布包采用 ad-hoc 签名（未经付费 Apple Developer ID 公证），首次打开若遇到 Gatekeeper 提示「已损坏」或无法验证开发者，执行以下命令移除隔离属性后即可正常打开：

```bash
xattr -cr /Applications/Neiro.app
```

> 系统要求：**macOS 15.0+**。

---

## 从源码构建

### 环境要求

- macOS 15+ 与 **Xcode 16.2+**（Swift 6）
- iOS 18.0+ SDK（构建 iOS 客户端）

### 构建 iOS 版本

直接用 Xcode 打开项目：

```bash
open NeiroiOS/NeiroiOS.xcodeproj
```

或通过命令行打包未签名 IPA：

```bash
xcodebuild \
  -project NeiroiOS/NeiroiOS.xcodeproj \
  -scheme NeiroiOS \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM="" \
  build

mkdir -p build/ipa/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/Neiro.app build/ipa/Payload/
(cd build/ipa && zip -qr -y ../../dist/Neiro-unsigned.ipa Payload)
```

### 构建 macOS 版本

```bash
# 编译并打包 dist/Neiro.app
./scripts/package.sh

# 或直接通过 SwiftPM 运行
swift run Neiro
```

### 运行测试

```bash
swift test
```

---

## 项目结构

```text
Neiro/
├── NeiroiOS/                 # iOS / iPadOS SwiftUI 应用（Xcode 工程）
│   └── NeiroiOS/
│       ├── Account/          # YouTube Music 登录与 Keychain 存储
│       ├── App/              # 应用入口、路由与主题
│       ├── Lyrics/           # 歌词管理、缓存与时间偏移
│       ├── Playback/         # 双轨 AVPlayer、5 段 EQ、OpusServer、离线下载
│       ├── Theme/            # 双栏与自适应布局辅助
│       └── Views/            # 首页、探索、搜索、曲库、播放页与设置
├── Sources/
│   ├── YTMKit/               # 共用 Swift 6 核心库（YouTube Music API、解码、转封装与歌词）
│   └── Neiro/                # macOS SwiftUI 应用
├── Tests/                    # YTMKitTests 与 NeiroTests
├── Assets/                   # 应用图标资源（浅色 / 深色 / Icon Composer）
├── Packaging/                # macOS Info.plist
├── scripts/                  # macOS 打包与检查脚本
└── Package.swift             # Swift Package 清单
```

---

## 第三方说明

- `Sources/YTMKit/Resources/ejs/` 内置来自 [yt-dlp/ejs](https://github.com/yt-dlp/ejs)（Unlicense）的签名挑战求解脚本，其中打包了 `meriyah`（ISC）与 `astring`（MIT），详见 [Sources/YTMKit/Resources/ejs/README.md](Sources/YTMKit/Resources/ejs/README.md)。

---

## 免责声明

Neiro 为独立开发的第三方开源客户端，与 YouTube、YouTube Music 或 Google LLC 无任何官方关联。

---

## 开源协议

本项目基于 **GNU Affero General Public License v3.0 (AGPL-3.0)** 开源，详见 [LICENSE](LICENSE)。
