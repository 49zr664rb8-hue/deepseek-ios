# SeekSeek · iOS

把 chat demo 装进一个壳里，模型和推理**全在手机上**，不连任何服务器。

> 非官方项目，与 DeepSeek 官方无关。界面用的是公开的 chat demo 静态资源。

## 下载

**[点这里下载 SeekSeek-unsigned.ipa](https://github.com/49zr664rb8-hue/seekseek-ios/releases/latest)**

不用编译，不用装 Xcode。下载后：

1. 电脑装 [Sideloadly](https://sideloadly.io)，数据线连手机
2. 把 ipa 拖进去，填自己的 Apple ID，点 Start
3. 手机上「设置 → 通用 → VPN与设备管理」信任一下

免费 Apple ID 签的证书 7 天有效，到期重新签一次就行。

## 结构

```
SeekSeek.app
├── 原生壳（SwiftUI）
│   ├── 首屏：模型下载（网页里没有这块，只能原生做）
│   └── WKWebView：全屏加载内置的 chat demo，没有地址栏
├── Web/：chat demo 静态资源（151 个文件）
└── 本地服务 127.0.0.1:8788
    ├── 静态文件 → Web/ 目录
    ├── /anthropic/v1/models   → 模型列表
    ├── /anthropic/v1/files    → 附件上传（内存里）
    ├── /anthropic/v1/messages → llama.cpp 流式返回 SSE
    ├── /anthropic/v1/tts      → 系统语音合成，返回 24kHz PCM
    └── /anthropic/v1/asr      → 系统语音识别，wav 转文字
```

界面就是 chat demo 本身，不是重写的。原生负责：下载模型、起本地服务、跑推理、接系统语音。

## 三个内置模型

| 模型 | 体积 | 适合 | 能力 |
|---|---|---|---|
| Qwen2.5 0.5B (Q4_K_M) | ~400 MB | iPhone 11/12/13，3–4 GB 内存 | 纯文本，快但简单 |
| DeepSeek R1 1.5B (Q4_K_M) | ~1.1 GB | iPhone 14 及以上 | 纯文本，会思考，写代码更好 |
| Qwen3-VL 2B (Q4_K_M + mmproj) | ~1.3 GB | 需要识图时 | 带识图 |

设置 → 数据管理 → 模型，点一下切换（**已下载的才切得过去**，没下载的点一下只开始下载）；也可以点下面的小字填自己的 GGUF 地址。

上下文默认 8192，设置里可调 2048 / 4096 / 8192 / 16384。老机型内存紧，建议 2048。

## 关键实现

**流式**：模型输出是纯文本，要转成 Anthropic 的 SSE 事件：

```
message_start
content_block_start(thinking) → thinking_delta × N → stop
content_block_start(text)     → text_delta × N     → stop
message_delta(end_turn) → message_stop
```

` thinking` 标签用状态机识别，不完整的标签先缓存，不会截断成乱码。

**ATS**：`NSAllowsLocalNetworking` 放行 `http://127.0.0.1`，否则 iOS 直接拦掉。

**兼容**：老内核缺 `toReversed` 等数组方法，`native.js` 里补了 polyfill。

## 构建

推送到 main 自动触发（GitHub Actions，macOS runner）：

1. 把 llama.cpp `v1.1.1` 编成 `llama.xcframework`（带 mtmd，有缓存）
2. XcodeGen 生成工程 → `xcodebuild`
3. 打包成**未签名 ipa**

产物在 Actions 的 Artifacts 里，用 Sideloadly / AltStore 自己签一下就能装。

> 为什么不签名：签名要你的证书，放 CI 里不安全。未签名 ipa 交给本地工具签，效果一样。

## 本地跑

```bash
brew install xcodegen
# 先按 .github/workflows/ios.yml 的方式编出 Frameworks/llama.xcframework
xcodegen generate
open deepseek.xcodeproj
```

只想看界面（不编译）：

```bash
python scripts/preview-server.py   # 起一个模拟后端，浏览器打开 127.0.0.1:8788
```

## 说明

- 第一次用要联网下载模型，之后完全离线
- 推理速度看机型，A15 以上跑 1.5B 大概 8–15 token/s
- 上下文默认 4096，再大容易吃内存
- 联网搜索去掉了：本地模式没有网络能力，模型也不支持工具调用
