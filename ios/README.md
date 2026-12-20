# 声笺 1.4.2 开发记录 · iPhone 本地听写与 Mac 联动

本版尚未通过真机验收。按键触感和其他应用里免跳转录音待测。空格拖动无法在其他应用中创建系统选区。

## 从旧版升级

原位更新后先打开声笺一次。声笺将原有的 Mac 配对交给同组键盘使用，通过本机钥匙串共享，不用重新扫码。保留原应用标识、个人词库和学习记录。新版本只提供雾凇全拼，旧的九键、双拼配置自动回到全拼。

## 首次使用

1. 若提示「不受信任的开发者」，在设置 → 通用 → VPN 与设备管理中核对自己的开发者账号及声笺，按系统提示信任并联网验证。打开声笺，在听写页轻点圆按钮，允许麦克风，再点一下结束。
2. 在设置 → 通用 → 键盘 → 键盘 → 添加新键盘中选择声笺，再点声笺允许完全访问。完全访问是系统授予的较大权限。键盘通过 App Group 交换听写命令、状态、结果和拼音词表。键盘不读取通讯录，不保存输入框上下文。
3. 需要配对时，双方连接同一局域网。在 Mac 的 SayIt Local → 设置 → iPhone 联动开启并显示配对码。用手机声笺 → 联动扫码，允许相机和本地网络。配对码含本机密钥，请勿转发。关闭电脑联动可撤销原配对码。解除配对保留已同步到本机的资料。

## 键盘听写

- 在输入框长按地球键切到声笺。搜索或换行右侧的麦克风点一次开始，再点一次结束。等「正在听」出现再说话。允许键盘完全访问，按需允许麦克风和本地网络。密码框及部分应用会切回系统键盘。
- 有配对且启用了「连接时优先用 Mac 识别」，手机没有待命时会尝试键盘内录音。仅使用内置 WebKit 页面，页面不联网。单次最长约两分钟，录音仅交给已配对的 Mac。切走键盘会取消尚未结束的录音。听写成功的文本存入共享目录，主程序运行时合并到记录。停止后若位置变化，可点候选栏右侧补输入。平时长按笑脸选择「补输入上次听写」。
- 若 Mac 未返回结果，两分钟内点「用手机转写」，把这段录音交给声笺本机处理，完成后回键盘补输入。未点时不会为此写入录音文件。点后交接文件在读取后清除，若过期，在下次检查时清理。识别失败可在主程序重试。
- 离线、未配对、关闭优先使用 Mac 或系统拒绝键盘采音时，点「打开声笺待命」后回到输入框。若系统拦截跳转，在声笺点「开启键盘听写」。待命期间麦克风指示灯会亮，未开始录音的采样直接丢弃。闲置十分钟或被系统中断后需重新开启。待命时由手机主程序录音，视连接和偏好决定转写设备。

## 雾凇拼音与本机词库

- 在「词库 → 拼音设置与词库同步」可以切换繁简、英文混合候选、表情、全角、英文标点和辅码优先单字。回到键盘时生效。
- 普通拼音使用 [iOS 原位组字](https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards)。候选栏不占用首列显示编码。默认只列汉字词，专用命令可显示结果。点右侧箭头展开，空格选首词，确认保留原拼写，拼音输入期间长按 Shift 可分词。长按笑脸键可用日期、计算、数字大写和拆字等工具。标记样式由输入框控制。已经选中文字时保留原文，到选词时才替换。
- 「从同步文件夹合并」读取所选文件夹内的 rime_ice.userdb.txt、同名冲突副本和 custom_phrase.txt。完整快照去重后由 Rime 原生词典管理器合并，保留本机已有学习记录，并在首次导入前留快照。切到键盘时执行。在词库设置页查看完成状态。仅在本机处理，不回写源文件夹，不自动上传个人词库。
- 选词后收起键盘会更新内部快照。点「更新本机快照与配置」在「文件 → 我的 iPhone → 声笺 → Rime」生成 SayIt.json 和 sync 下的独立快照。手动编辑后可点「读取本机配置与词库」。本机导入仅解析界面支持的配置与[标准 Rime 词库快照](https://github.com/rime/home/wiki/UserGuide)，不加载外部可执行脚本或桌面外观配置。与 Mac 的语音文本同步互相独立。

## 键盘操作

键盘用 UIKit 原生按钮、滚动视图和菜单。笑脸采用 UIKit 绘制的模板图标，其余图标使用 SF Symbols。浅色、深色跟随系统，宿主指定深色键盘时优先采用。首选词有底色。搜索字段显示蓝色放大镜，点下会确认尚未选词的拼音并发送换行指令，具体搜索响应由宿主决定。输入框的拼音标记颜色、系统地球键所在底栏由宿主和 iOS 控制。为保留可用的声笺麦克风，空格比系统键盘短。

点笑脸打开常用表情，点 ABC 回到字母页。长按笑脸可切换中英文或使用拼音工具。按住空格进入触控板前，快速横划超过 42 点也可以切换中英文。仅预计算数字、符号、表情页的布局数据，复用当前页面按钮。候选按可见范围加载，键盘收起时停掉状态轮询。

长按空格约 0.34 秒，按键字符淡出后拖动，光标随之移动。另一根手指轻点键盘固定当下位置。此时键盘内部记录一段范围，输入框里只有光标在移动。拇指向右扩展、向左回缩，跨过起点后选左侧。松手不会删除或写入文字。候选栏显示范围，可点复制、退格、输入或语音替换。局部文字与光标不符合预期时请使用系统选区。第三方键盘只获得宿主愿意提供的上下文。按段落移动不等于按视觉折行移动。键盘自身的高亮无法变成宿主蓝色选区，跨应用编辑也没有系统级原子替换保证。重要长文本推荐使用系统选区。

主程序的「键盘触感反馈」可独立关闭。触感强度、发声和宿主响应取决于系统和设备。使用系统键盘容器，并非 Apple 键盘完整复刻。

## 数据和升级

- 本机默认优先使用 Fun-ASR Nano 2512 Q8，最多传入 24 个提示词、共 240 字节，完整词库仍参与后处理。首次加载可用内存不足 1.3 GB、未打包大模型、加载或识别失败时使用 SenseVoice Small Q8。成功转写后清除临时音频，失败时可在手机重试或清除。历史同步只含记录标识、时间、时长和文字，不交换历史音频、应用名或输入框上下文。
- 配对后，手机在启动、回到前台、网络变化、听写完成时尝试同步。运行时已连接约每 20 秒检查，断线约每 12 秒重试。iOS 暂停程序后下次唤醒再继续。每批最多送出 50 条、接收 100 条，按游标继续，不截断整库。Mac 对已同步历史的编辑与删除会传播到手机。手机新增听写和个人热词发给 Mac，Mac 回传历史、有效热词、学习结果、替换和快捷短语。配对后即包含已有记录，请先确认两端的数据范围。
- 默认优先让连通的 Mac 处理本次语音。当前录音通过局域网加密传到配对电脑，使用该电脑的识别引擎和文字处理。关掉「连接时优先用 Mac 识别」可只同步文字和词库。主程序录音遇到超时、未连接或超出单次传输大小时在手机处理。键盘直连失败需点「用手机转写」。重新连接只补传文字，不重新上传旧录音。连接采用 Bonjour 与 Network.framework 的 TLS 预共享密钥。
- 电脑新增的规则数据可自动带到手机，协议兼容的电脑端处理改进在使用电脑识别时生效。手机离线引擎、键盘、界面和新协议需升级手机程序。离线 SenseVoice 不具备 Fun-ASR Nano 的提示词能力，手机侧使用规则替换、快捷短语和词形校正。拼音候选采用 Rime 和个人词表。系统键盘的私有学习词库不在同步范围。电脑上手动导出的 Apple 文本替换 plist 可在联动页预览并合并。

## 构建和续签

需要 Xcode、iOS SDK、Python 3.11 或更高版本、CMake 和项目内的 transcribe-cpp 源码与模型。运行目录为 ios。目标 iOS 17 或以上，iPhone arm64。构建脚本优先复用 Build/Fun-ASR-Nano-2512-Q8_0.gguf，缺失时会读取环境变量 SHENGJIAN_NANO 指定的模型文件或这台 Mac 的 SayIt 默认模型路径，校验 SHA-256 后打包。源码包未附这份 850 MiB 的大模型。没有可用模型文件时仅打包 SenseVoice Small。首次构建从 GitHub 下载指定的 librime 1.18.0 静态包并校验 SHA-256。无签名编译使用 `bash build-app.sh`。设置自己的 DEVELOPMENT_TEAM 和唯一的 SAYIT_BASE_ID 后，在 Mac 上更新已登记的手机时，连接并解锁原手机，用 `xcrun xctrace list devices` 核对 UDID，空闲时运行 `bash renew-device.sh 设备UDID`。此命令会联系 Apple 办理开发签名，并把同标识的测试版覆盖安装到指定手机。请保留原应用和原开发团队。签名有效期以两个描述文件中较早者为准。更新后检查新的到期时间。勿在录音期间安装。

可用 `bash build-model.sh macosx && bash check-model.sh` 在 Mac 运行中文样本，`bash check-rime.sh` 在 Mac 检查拼音。`swiftc Shared/Library.swift Tests/SyncCheck.swift -o Build/sync-test && Build/sync-test` 验证同步事务。网络回环测试用 `swiftc Shared/Link.swift Tests/LinkCheck.swift -o Build/link-test && Build/link-test`。这些不能代替真机的麦克风、键盘和局域网测试。

## 来源与边界

- [Apple 自定义键盘](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard)与 [UILexicon](https://developer.apple.com/documentation/uikit/uilexicon)。本版使用系统键盘容器自行排版，未请求系统补充词典。
- [Rime 1.18.0](https://github.com/rime/librime)、[静态包](https://github.com/ghostflyby/librime-xcframework)、[雾凇拼音](https://github.com/iDvel/rime-ice/tree/a324536f15d62f0f46315c4ee93f58d01d294342)。许可证与第三方声明见 Keyboard。1.3 保留全拼、腾讯扩展词库、英文、拆字、Lua 和 [OpenCC 简繁转换](https://github.com/BYVoid/OpenCC/tree/ver.1.1.9)。公开归档不含预编译词库或个人词表。可用 bash build-ice.sh 校验上游归档并重建，bash check-ice.sh 使用合成数据测试词库导入、旧设置迁移和回读。
- [Apple 自定义键盘限制](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html)、[系统听写键](https://developer.apple.com/documentation/uikit/uiinputviewcontroller/hasdictationkey)、[文字代理](https://developer.apple.com/documentation/uikit/uitextdocumentproxy) 与 [原生触控板手势](https://support.apple.com/zh-cn/guide/iphone/-iph1a9cae52c/ios)。
- [Wurstfinger 对第三方键盘选区限制的说明](https://github.com/cl445/wurstfinger/blob/develop/docs/FAQ.md)与 [WebKit 键盘录音源码](https://github.com/stephancill/ios-keyboard-dictation/blob/main/Sources/KeyboardDictationDemoKeyboard/WebAudioCapture.swift)。键盘页就绪后才启动，页面失去心跳或中断时关闭。模拟器使用合成音频，不能验证系统会授予实际采音权限。
- [Apple 开发账号和个人签名限制](https://developer.apple.com/help/account/basics/about-your-developer-account)。个人测试不包含 App Store 分发。

- [键盘布局与系统高度](https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface)、[WebKit 录音参考实现](https://github.com/stephancill/ios-keyboard-dictation)、[钥匙串共享](https://developer.apple.com/documentation/security/ksecattraccessgroup) 和 [Fun-ASR Nano](https://huggingface.co/FunAudioLLM/Fun-ASR-Nano-2512)。键盘内录音、跳转受 iOS 版本和宿主应用限制，在目标系统上需要实测。
