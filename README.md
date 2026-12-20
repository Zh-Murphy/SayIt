# 声笺 1.4.2 · iPhone 键盘版源码归档

在 iPhone 上用雾凇拼音打字、听写，或让同一局域网内配对的 Mac 识别语音。手机也能单独转写。这个分支保存了 **声笺 1.4.2 和 SayIt Local v13 的开发源码**，包含自定义键盘。后续的纯听写工程和跨应用输入实验未收录。

[使用与构建说明](ios/README.md) · [许可证](LICENSE) · [上游及第三方声明](NOTICE.md) · [Mac 正式发行记录](https://github.com/Zh-Murphy/SayIt/releases)

## 和上游相比改了什么

- **iPhone** 新增离线听写、历史、个人热词、文本替换、快捷短语和配对。键盘使用 Rime 引擎和雾凇全拼，支持导入已有的用户词库快照。
- **Mac** 支持 Intel 和 Apple 芯片。录音结束时确定输入位置，提供选区替换、只转写、补粘贴、本机学习和按应用调整词表。配对入口在「设置 → iPhone 联动」。
- **本地处理** 移除原版的账号、官方云端转写和使用统计流程。日常离线听写无需向项目维护者提交语音或文字。

## 数据会去哪里

单独使用手机时，转写和历史保存在本机。键盘听写需要按使用说明配置完全访问和麦克风。拼音词库通过用户选定的文件夹导入，保留原文件。

**配对会同步已有记录。** 配对后，手机与 Mac 会在局域网加密传输听写文字和词库数据，包含个人热词、学习词、替换规则和快捷短语。Mac 的历史编辑和删除也会同步到手机。启用「连接时优先用 Mac 识别」还会把当次录音发给配对的 Mac。关掉此项仍会同步文字与词库。要完全独立使用，请勿配对。

首次构建会从外部站点下载依赖、通用词典和模型。可选模型下载和 Apple 开发签名也需要联网。归档未加入个人录音、历史、用户词库、配对凭据、签名或设备配置。仓库原有的测试音频用于离线检查。

## 构建

需要 macOS、Xcode 和 iOS SDK、CMake、Python 3.11 或更高版本。目标是 iOS 17 或更高版本的 iPhone。克隆时指定此分支，以免下载到仅含 Mac 发布代码的主分支。

```sh
git clone --single-branch --branch archive/ios-rime-1.4.2 https://github.com/Zh-Murphy/SayIt.git
cd SayIt/ios
bash build-app.sh
```

脚本生成包含主程序和键盘扩展的 Xcode 工程，编译未签名设备包。通用拼音数据由固定版本的上游源码构建。默认包含 SenseVoice Small，可通过 `SHENGJIAN_NANO` 指定匹配的 Fun-ASR Nano 模型。真机安装需自己的开发团队、唯一的 `SAYIT_BASE_ID` 和对应的共享容器。请先阅读[构建和续签说明](ios/README.md#构建和续签)，不要对在用的 App 直接运行续签脚本。

配套 Mac 源码位于 [client](client)，依赖 [ios/Shared](ios/Shared) 中的通信代码。安装 Rust、Node.js 和 Xcode 后，回到仓库根目录执行以下命令。

```sh
rustup target add aarch64-apple-darwin x86_64-apple-darwin
(cd client && npm ci --no-audit --no-fund --ignore-scripts)
(cd client/src-tauri && cargo fetch --locked --target aarch64-apple-darwin --target x86_64-apple-darwin)
zsh build-universal.zsh
```

## 验证范围

本次归档通过了 Xcode 工程生成、Swift 语法检查、同步事务、1,440 组键位布局和选区计算测试。尚未从干净环境完整构建并在手机验收此归档。选区计算通过不代表能在其他 App 中显示系统选区。键盘内直接录音、触感反馈与各宿主输入框的兼容性仍有限。此分支没有发布安装包。

## 许可与归属

Murphy 于 2026-12-21 整理此修改版。应用基于 [crosswk/SayIt](https://github.com/crosswk/SayIt/tree/905125dff08545f5147a3fdab92ee5226905bfc7)，沿用 [GNU AGPL v3](LICENSE)。上游版权声明保留。模型权重、词库与第三方组件分别适用其自身条款，详见 [NOTICE.md](NOTICE.md)。
