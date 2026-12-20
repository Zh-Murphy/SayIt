# SayIt Local 发布约定

- 维护者 Murphy。上游版本和本项目版本分开记录。v09 是最后一个仅 Intel 的版本。
- 从 v10 起，每次公开构建递增一个发布号。标签 v10 对应系统版本 10.0.0 和构建号 10。补发变更也使用新号，不覆盖旧标签或资产。
- 应用名称 SayIt Local、程序标识和原安装位置保持稳定。签名变化仍可能需要重新授权。
- 先更新首页、关于页面、更新说明及各清单版本。运行 `python3 check-release.py v10` 检查一致性。执行 README 的测试和构建命令。
- 只从干净源码和已校验的模型构建。用 `zsh package-public.zsh` 创建通用 DMG。逐架构核对二进制、签名、依赖和最低系统，检查个人路径、证书、配置、录音、数据库和日志。记录两类 Mac 的实际测试范围。
- 从已提交的标签生成源码归档。按 SayIt-Local-macOS-Universal-v10.dmg、SayIt-Local-Source-v10.zip 和 SayIt-Local-SHA256-v10.txt 命名，更新版本后同步替换所有后缀。先检查草稿和上传摘要，再正式发布。历史版本通过 GitHub Releases 保留。
