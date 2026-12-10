# DeepSeek 本地版 · iOS

桌面版 DeepSeek 本地版的手机移植——**模型和推理全在 App 里**，不连任何服务器。

iOS 不允许 App 起本地服务，所以这里把 llama.cpp 直接编进 App，GGUF 权重下载到沙盒，推理全在手机上完成。

## 两个内置模型

| 模型 | 体积 | 能力 |
|---|---|---|
| DeepSeek R1 1.5B (Q4_K_M) | ~1.1 GB | 纯文本，会吐思考过程 |
| Qwen3-VL 2B (Q4_K_M + mmproj) | ~1.3 GB | 带识图，能看图回答问题 |

设置里点一下切换，切换时自动卸载旧模型、加载新的。

也可以填自己的 GGUF 直链（设置最下面那行小字），带 mmproj 的就能识图。

## 界面

照 chat demo 的版式做的，容器换成液态玻璃：

- 白底 + 极淡的蓝光缓慢流动
- 顶栏：汉堡菜单 / 鲸鱼 + DeepSeek / 设置
- 欢迎页：鲸鱼 +「我是 DeepSeek，很高兴见到你！」+ 2×2 建议卡片
- 用户消息浅蓝气泡，助手消息无气泡、正文铺满
- 输入框：圆角玻璃卡片，左下「深度思考」，右下图片 + 发送

## 构建

推送到 main 自动触发，也可以手动 `workflow_dispatch`。

产物是**未签名 ipa**，用 Sideloadly / AltStore / TrollStore 自己签一下就能装。

> 为什么不签名：签名要你的证书，放 CI 里不安全。未签名 ipa 交给本地工具签，效果一样。

## 本地跑

```bash
brew install xcodegen
# 先按 .github/workflows/ios.yml 的方式编出 Frameworks/llama.xcframework
xcodegen generate
open deepseek.xcodeproj
```

## 说明

- 第一次用要联网下载模型，之后完全离线
- 推理速度看机型，A15 以上跑 1.5B 大概 8–15 token/s
- 上下文默认 4096，再大容易吃内存
