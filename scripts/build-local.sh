#!/bin/bash
# 在 macOS 上本地编译 DeepSeek iOS 版，产出一个未签名 ipa
# 用法：
#   GH_TOKEN=ghp_xxx bash scripts/build-local.sh
# 说明：需要 Xcode 15+（自带 iOS 17 SDK 即可）和 brew

set -euo pipefail

REPO="49zr664rb8-hue/seekseek-ios"
ARTIFACT_ID="${ARTIFACT_ID:-16386648269}"
TOKEN="${GH_TOKEN:-}"

say() { printf "\n\033[1;36m== %s\033[0m\n" "$1"; }
die() { printf "\033[1;31m错误: %s\033[0m\n" "$1" >&2; exit 1; }

say "1/6 检查环境"
if ! command -v xcodebuild >/dev/null 2>&1; then
  die "没找到 xcodebuild，先装 Xcode（App Store 或开发者网站）"
fi
xcodebuild -version | head -2

if ! command -v xcodegen >/dev/null 2>&1; then
  say "安装 xcodegen"
  command -v brew >/dev/null 2>&1 || die "没装 Homebrew：https://brew.sh"
  brew install xcodegen
fi

say "2/6 准备代码"
if [ -f project.yml ] && [ -d Sources ]; then
  ROOT="$(pwd)"
else
  ROOT="${TMPDIR:-/tmp}/seekseek-ios-build"
  rm -rf "$ROOT"
  git clone --depth 1 "https://github.com/${REPO}.git" "$ROOT"
fi
cd "$ROOT"
echo "代码目录: $ROOT"

say "3/6 取 llama.xcframework"
if [ -d Frameworks/llama.xcframework ]; then
  echo "已存在，跳过下载"
else
  mkdir -p Frameworks
  if [ -n "$TOKEN" ]; then
    echo "从 Actions 产物下载（约 25 MB）"
    curl -fsSL -H "Authorization: Bearer $TOKEN" \
      "https://api.github.com/repos/${REPO}/actions/artifacts/${ARTIFACT_ID}/zip" \
      -o /tmp/llama-fw.zip || true
    if [ -s /tmp/llama-fw.zip ]; then
      unzip -q -o /tmp/llama-fw.zip -d Frameworks
    fi
  fi

  if [ ! -d Frameworks/llama.xcframework ]; then
    echo "产物不可用，改为本地编译 llama.cpp（约 10–20 分钟）"
    rm -rf /tmp/llama.cpp
    git clone --depth 1 --branch v1.1.1 https://github.com/ggml-org/llama.cpp /tmp/llama.cpp
    cd /tmp/llama.cpp
    chmod +x build-xcframework.sh
    ./build-xcframework.sh ios-device
    cp -R build-apple/llama.xcframework "$ROOT/Frameworks/"
    cd "$ROOT"
  fi
fi
ls -d Frameworks/llama.xcframework >/dev/null || die "framework 没准备好"

say "4/6 生成工程"
xcodegen generate

say "5/6 编译"
xcodebuild \
  -project deepseek.xcodeproj \
  -scheme deepseek \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build | tail -30

APP="build/Build/Products/Release-iphoneos/DeepSeek.app"
[ -d "$APP" ] || die "编译没产出 App，看上面的报错"

say "6/6 打包 ipa"
rm -rf Payload DeepSeek-unsigned.ipa
mkdir -p Payload
cp -R "$APP" Payload/
zip -qry DeepSeek-unsigned.ipa Payload

printf "\n\033[1;32m完成\033[0m\n"
echo "ipa: $ROOT/DeepSeek-unsigned.ipa"
echo "大小: $(du -h "$ROOT/DeepSeek-unsigned.ipa" | cut -f1)"
echo
echo "下一步：把 ipa 拖到 Sideloadly，用自己的 Apple ID 签一下就能装。"
