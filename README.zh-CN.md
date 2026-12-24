<p align="center"><img src="docs/images/icon.png" alt="" width="100"></p>

# FocusDesk

**切回一个项目，就知道下一步做什么。**

FocusDesk 是为独立开发者和自由职业者设计的 Mac 项目管理工具。把问题截图、复现步骤和测试清单放在同一条任务下。隔几天再打开项目，选中任务就能接着做。所有资料都保存在本机。

macOS 14 及以上 · SwiftUI · 无需账号 · 离线可用 · 八种界面语言

[官网与演示](https://haarlike.github.io/FocusDesk/zh.html) · [English](README.md) · **简体中文** · [使用手册](docs/guide.zh-CN.md) · [更新记录](CHANGELOG.md) · [参与开发](CONTRIBUTING.md)

**[下载 Mac 版 · v0.9.1-beta（ZIP）](https://github.com/haarlike/FocusDesk/releases/download/v0.9.1-beta/FocusDesk-0.9.1-beta-universal.zip)** · [SHA-256 校验文件](https://github.com/haarlike/FocusDesk/releases/download/v0.9.1-beta/FocusDesk-0.9.1-beta-universal.zip.sha256) · [发布说明](https://github.com/haarlike/FocusDesk/releases/tag/v0.9.1-beta)

支持 Apple 芯片和 Intel。此测试版未经 Apple 公证，请先[校验并安装](#快速开始)。[首次打开被拦截？](#如果-macos-阻止打开-focusdesk)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/main-dark.png">
  <img src="docs/images/main-light.png" alt="FocusDesk 的项目树、嵌套任务、完成进度与筛选器">
</picture>

## 在一棵任务树中整理工作

- **总览项目**　选中目录即可查看全部下级任务。折叠暂时不用的分支，或通过标签跨项目查看相关工作。
- **快速录入**　回车行内编辑，⇧回车新建同级任务，Tab 调整缩进。拖动父任务可一次移动整个分支。
- **资料随任务走**　粘贴截图、拖入文件或写 Markdown 备注。选中任务查看详情，空格预览第一个附件。
- **找回历史版本**　从本机快照找回单条任务，或用完整 ZIP 把资料迁到另一台 Mac。

### 24 秒演示 · 从复现问题到准备发布

查看复现步骤，新增测试任务，把版本说明拖成子任务，附上 Markdown 文件，最后筛出已标记的工作。

![FocusDesk 修复版的任务拆解与附件操作](docs/images/workflow.gif)

## 快速开始

1. 将 [Mac 安装包](https://github.com/haarlike/FocusDesk/releases/download/v0.9.1-beta/FocusDesk-0.9.1-beta-universal.zip) 和 [校验文件](https://github.com/haarlike/FocusDesk/releases/download/v0.9.1-beta/FocusDesk-0.9.1-beta-universal.zip.sha256) 保存到同一文件夹。在该文件夹打开终端，运行 `shasum -a 256 -c FocusDesk-0.9.1-beta-universal.zip.sha256`，确认结果为 `OK`。[校验说明](docs/install.md#check-a-zip--校验安装包)
2. 升级前先导出完整的资料库 ZIP 并退出旧版。解压安装包，将 **FocusDesk.app** 拖入“应用程序”，双击打开。
3. 在空资料库选择 **添加示例项目**。阅读选中任务的备注，将“撰写版本说明”拖到“发布修复版”中央。按 ⌘Z 撤销拖动，再按一次可撤销添加示例。

未手动选择过语言时，应用跟随 macOS 的首选语言，匹配不到时使用英语。已有语言选择会保留。可在右上角 **… → 语言** 更改，已有项目内容保持原文。

### 如果 macOS 阻止打开 FocusDesk

这个测试版使用临时签名，尚未经过 Apple 公证。如果 macOS 提示无法验证开发者身份，或无法检查 FocusDesk 是否包含恶意软件，请先确认下载来源可信，且校验结果为 `OK`，再按以下步骤操作。

1. 在“应用程序”中双击 **FocusDesk**。关闭警告窗口，保留应用。
2. 打开 **苹果菜单 → 系统设置 → 隐私与安全性**，向下滚动到“安全性”区域。
3. 找到提到 **FocusDesk** 的拦截提示，点击 **“仍要打开”**，再确认 **“打开”**。如有提示，请完成身份验证。

如果没有看到“仍要打开”，请再次双击 FocusDesk，然后回到“隐私与安全性”查看。如果 Mac 由公司或学校管理，且该选项不可用，请联系管理员。

**如果校验失败，或 macOS 提示应用“已损坏”或“将损坏你的电脑”，请停止操作。** 删除这份副本，重新从发布页下载。请保持系统安全防护开启。详见 [Apple 官方安全打开应用指南](https://support.apple.com/zh-cn/102445)。

### 从源码试用

需要 macOS 14 或更高版本，建议使用 Xcode 16 或更新版本。首次下载源码时可运行以下命令。脚本会关闭同目录下正在运行的开发副本，请先保存编辑。

```sh
git clone https://github.com/haarlike/FocusDesk.git
cd FocusDesk
./script/build_and_run.sh --demo
```

[数据与恢复](docs/guide.zh-CN.md#数据与备份) · [MIT 许可](LICENSE)

演示库与正式资料库分开，外观和语言等偏好可能共用。日常使用时运行 `./script/build_and_run.sh`，应用生成在 `dist/FocusDesk.app`。在正式库添加示例也会写入真实数据，可以撤销。

### 个性化

- **文件夹颜色**　右键点击项目或目录，打开“文件夹颜色”。子目录选回“默认”后，会继续跟随上级颜色。
- **标签颜色**　在侧栏右键点标签，打开“标签颜色”。圆点和色名可预览九种颜色，勾号标出当前选择。拖动标签可调整顺序。
- **语言和外观**　右上角“更多操作”最下方是“偏好设置”和“语言”。按 ⌘, 也能打开偏好设置，更改主题色、字号、行距或已完成任务删除线。

### 创建第一个项目

1. 按 ⇧⌘N，输入项目名，回车保存。
2. 按 ⌘N，输入第一条任务，回车保存。
3. 第一条任务处于选中状态时，按 ⇧回车创建第二条。保存后，确保第二条高亮，再按 Tab 将它缩进为子任务。
4. 选中父任务，拖入文件。点击左侧箭头收起整个分支。

| 常用操作 | 快捷键 |
| --- | --- |
| 切换项目或标签 | ⌘K |
| 搜索当前范围 / 全部活动项目 | ⌘F / ⇧⌘F |
| 编辑或保存 / 取消 | 回车 / Esc |
| 选中时新增同级 / 子任务 | ⇧回车 / ⇧⌘回车 |
| 编辑中换行 | ⇧回车 |
| 增加 / 减少缩进 | Tab / ⇧Tab |
| 切换完成 / 标记 | ⌘回车 / ⇧⌘L |
| 撤销 / 重做 | ⌘Z / ⇧⌘Z |
| 偏好设置 / 数据与备份 | ⌘, / ⇧⌘, |

## 数据与隐私

资料库位于 `~/Library/Application Support/FocusDesk/`。自动备份默认和资料库在同一块磁盘上。换机或试用新版前，请保存编辑并导出完整 ZIP 到其他磁盘。**备份与导出文件均未加密。** 单独的 JSON 仅包含附件索引。全库恢复会替换当前资料库。

[详细操作](docs/guide.zh-CN.md) · [备份与恢复](docs/guide.zh-CN.md#数据与备份) · [安全反馈](SECURITY.md)

## 开发与计划

Swift 包无第三方依赖。使用 `swift test` 运行测试，`swift build -c release` 构建优化后的可执行文件。打包脚本会一并放入图标、应用信息和语言资源。

测试版优先关注任务树操作、数据恢复和无障碍体验。欢迎反馈大规模任务库、键盘导航和多语言场景的问题。请用虚构数据演示，避免在截图或问题报告中暴露真实工作内容。

[架构说明](docs/architecture.md) · [贡献指南](CONTRIBUTING.md) · [维护与审查](docs/maintenance.md) · [MIT 许可证](LICENSE)
