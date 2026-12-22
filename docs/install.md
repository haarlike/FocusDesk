# Install FocusDesk · 安装 FocusDesk

[English home](../README.md) · [中文首页](../README.zh-CN.md)

## Run from source · 从源码运行

Use macOS 14+ and a recent Xcode (16+ recommended). From the repository root, save open work before running the development script. It stops the existing development copy.

需要 macOS 14 或更新版本，建议使用 Xcode 16 或更新版本。在仓库根目录执行命令。开发脚本会关闭已有开发副本，请先保存编辑。

| Command | Purpose | 用途 |
| --- | --- | --- |
| `./script/build_and_run.sh --demo` | Run with a temporary task library | 用临时库试用 |
| `./script/build_and_run.sh` | Build and open `dist/FocusDesk.app` | 使用正常任务库 |
| `./script/release.sh` | Create a ZIP for the host architecture | 构建本机架构压缩包 |
| `./script/release.sh --universal` | Create a ZIP for Apple silicon and Intel | 构建双架构压缩包 |

The welcome screen's sample project is a real, undoable addition to the current library. Use demo mode for disposable data. Interface preferences may be shared with your regular session.

没有项目和任务时，欢迎页的“添加示例项目”会向当前资料库加入一个可撤销的真实项目，已有标签保留。只想临时体验时请用演示模式。界面偏好可能与正常使用时共用。

## Check a ZIP · 校验安装包

Use a build you trust. A local release build writes a ZIP and a matching checksum to `dist/release/`. Place both files together, switch to that folder and adapt this command to the actual filename.

只使用可信来源的构建。本地打包输出到 `dist/release/`。将 ZIP 和对应的校验文件放在同一目录，在该目录运行以下命令，文件名按实际版本和架构替换。

```sh
shasum -a 256 -c FocusDesk-0.9.0-beta-universal.zip.sha256
```

Expect `OK`. A checksum detects changes relative to the checksum file. It cannot establish who built the app. On mismatch, discard the download. After verification, quit FocusDesk, unzip the archive and move FocusDesk.app to Applications. Before upgrading, export a complete ZIP of your **data** separately.

应看到 `OK`。校验值可用于检测文件变化，无法证明发布者身份。校验失败请丢弃下载。确认无误后退出应用、解压，将 FocusDesk.app 放入“应用程序”。升级前另行导出完整的**资料库 ZIP**。

## Signing · 签名

Local builds use ad hoc signing by default. macOS may block downloaded copies. If the build cannot be verified, build from reviewed source or obtain a trusted signed copy. Keep system protections enabled.

本地默认使用临时签名。下载的副本可能被 macOS 拦截。若无法验证来源，请自行审阅源码后构建，或获取可信签名版本。保留系统安全设置。

Maintainers with Developer ID credentials can set `SIGNING_IDENTITY` and `NOTARY_PROFILE` for an explicitly notarized build. This requires a configured keychain profile and sends the app to Apple. Keep credentials outside the repository.

维护者可配置 Developer ID 签名身份和钥匙串中的公证配置，并显式指定 `SIGNING_IDENTITY` 与 `NOTARY_PROFILE`。公证会向 Apple 提交应用。请勿提交任何凭证。
