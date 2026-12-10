# deepsleep iOS

把 [deepsleep](https://49zr664rb8-hue.github.io/deepsleep/) 搬到手机上——**完全在本机跑**，不连任何服务器。

iOS 不允许 App 起本地服务，所以这里把 llama.cpp 直接编进 App，模型权重在 App 内下载到沙盒，推理全在手机上完成。

## 两个模型

| 模型 | 体积 | 能力 |
|---|---|---|
| DeepSeek R1 1.5B (Q4_K_M) | ~1.1 GB | 纯文本，会吐思考过程 |
| Qwen3-VL 2B (Q4_K_M + mmproj) | ~1.3 GB | 带识图，能看图回答问题 |

设置里点一下就能切换，切换时会自动卸载旧模型、加载新的。

## 界面

- 液态玻璃：背景是缓慢流动的光斑，面板用 `ultraThinMaterial` + 渐变描边 + 高光叠加
- 会话列表、思考过程折叠、流式输出、图片选择、停止生成
- 参数可调：温度 / Top P / 上下文长度 / 系统提示词 / 是否显示思考

## 构建

推送到 main 自动触发，也可以手动 `workflow_dispatch`。

产物是一个**未签名 ipa**，用 Sideloadly / AltStore / TrollStore 自己签一下就能装。

> 为什么未签名：签名需要你的证书，放在 CI 里不安全。未签名 ipa 交给本地工具签，效果一样。

## 本地跑

```bash
brew install xcodegen
# 先按 .github/workflows/ios.yml 里的方式编出 Frameworks/llama.xcframework
xcodegen generate
open deepsleep.xcodeproj
```

## 说明

- 模型从 HuggingFace 下载，第一次用要联网，之后完全离线
- 推理速度取决于机型，A15 及以上跑 1.5B 大概 8–15 token/s
- 上下文默认 4096，手机上再大会吃内存
