<p align="center">
  <img src="assets/icon.png" width="88" alt="滁职通 CZ-Connect 应用图标">
</p>

<h1 align="center">滁职通 · CZ-Connect</h1>

<p align="center">面向滁州职业技术学院学生的校园课表与生活助手</p>

<p align="center">
  <a href="https://github.com/LYX3412/CZ-Connect"><strong>GitHub 项目主页</strong></a> ·
  <a href="https://github.com/LYX3412/CZ-Connect/releases"><strong>版本发布与安装包</strong></a> ·
  <a href="CHANGELOG.md">更新日志</a>
</p>

> 本项目是滁职通（CZConnect）的 Android 开源仓库，应用包名为 `com.Hello.CZConnect`。项目基于 [adnogpu/newclass](https://github.com/adnogpu/newclass) 发展，并适配、吸收 [拾光课程表](https://github.com/ShiguangSchedule/shiguangschedule) 的课表与个性化方案。

## 下载与更新

- **最新版下载**：[GitHub Releases · 最新版本](https://github.com/LYX3412/CZ-Connect/releases/latest)
- **当前版本安装包**：[czconnect.apk](https://github.com/LYX3412/CZ-Connect/releases/latest/download/czconnect.apk)
- **更新元数据**：[version.json](https://github.com/LYX3412/CZ-Connect/releases/latest/download/version.json)
- **版本发布页**：[全部 Releases](https://github.com/LYX3412/CZ-Connect/releases)

应用内「设置 → 检查更新」会从本仓库 Releases 的 `latest` 版本读取 `version.json`，校验版本号、安装包大小和 SHA-256 后下载安装。由于国内网络可能无法直接访问 GitHub，客户端使用 `gh-proxy.org` 的 v4、标准、IPv6、CDN 线路访问同一份 GitHub Release；可在更新设置中切换线路。

> 安装包仅提供 Android ARM64 签名版。新包名与旧版 `com.adnogpu.newclass` 相互独立，Android 会把它们识别为两个应用；从旧版切换时请重新安装并核对版本号与校验值。iOS 源码来自上游工程，本仓库目前不对 iOS 分发签名作保证。

## 主要功能

- **课表**：拾光风格的单节课表、连续左右滑动切换周次、周视图/今日视图、课程自适应排版；支持非本周课程显示、下拉添加课程或活动，以及可关闭的课表下拉操作。
- **作息方案**：内置多套方案，可单独调整每节课的上下课时间、自动顺延后续节次，或通过默认课时/课间时长统一联动。
- **课表导入**：支持文件导入、导出/备份与恢复，以及在学习页中打开教务适配仓库、维护适配脚本。
- **个性化**：集中管理主题、壁纸、今日页布局、触感反馈、校园页显示和桌面组件；课表外观支持实时界面预览。
- **校园与生活**：宿舍电费与历史趋势、校园天气、学习/生活入口、系统日历导出、桌面小组件等；校园页面可在个性化设置中开关。
- **开源与致谢**：关于页展示本项目与两个上游开源项目及作者，可直接跳转项目主页。

不同版本的实际功能与修复见 [CHANGELOG.md](CHANGELOG.md)；校园接口、教务适配和系统权限受学校系统与设备固件影响。

## 安全与隐私

- 请勿在 Issue、截图、日志、提交或 Release 中上传真实账号、密码、Cookie、学号、身份证、银行卡、个人二维码、签名密钥或 `key.properties`。
- 教务账号与登录信息仅保存在设备本地受保护存储中；本项目不会收集或上传你的密码。课表导入文件由你主动选择。
- 应用请求的权限与功能相关：网络、通知、精确闹钟、电池优化忽略、安装未知来源应用、相机/图片、位置、震动以及系统日历读写等。拒绝某项权限只会影响对应功能，请在系统设置中按需授权。
- 上游 `newclass` 的部分可选功能可能保留其原有的自愿使用统计；本仓库不部署统计服务，也不会将你的个人校园数据用于商业用途。是否启用某项可选功能以应用内说明为准。
- 学校电费、教务、门户与第三方缴费页面由学校或第三方运营，请只在学校官方渠道验证和缴纳费用，不要向任何脚本或第三方泄露支付密码。

发现安全问题时请按 [SECURITY.md](SECURITY.md) 私下报告，不要公开敏感证明材料。

## 本地开发与构建

环境：Flutter 3.50.x / Dart 3.14.x、JDK 17+（本项目验证过 JDK 21）、Android SDK 36、Android Build Tools 与 `apksigner`。

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --split-per-abi --target-platform android-arm64 --no-pub
```

发布前请把 `pubspec.yaml` 的 `version` 同时递增（例如 `2.6.0+64`），在 [CHANGELOG.md](CHANGELOG.md) 记录说明，并生成：

1. `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`，以 Release 资产名 `czconnect.apk` 上传；
2. `version.json`，格式如下（客户端会校验 `apk`、SHA-256、大小、版本号和 `history`）：

```json
{
  "versionName": "2.6.0",
  "versionCode": 64,
  "apk": "czconnect.apk",
  "sha256": "<64位小写 SHA-256>",
  "size": 26000000,
  "notes": "本版本更新说明",
  "publishedAt": "2026-12-23T00:00:00Z",
  "history": [
    {"versionName": "2.6.0", "notes": "本版本更新说明"}
  ]
}
```

### 签名配置

仓库不包含任何真实签名密钥。Android 正式包使用 `android/app/key.properties`（已被 `.gitignore` 忽略），其 `storeFile` 可指向你本机的 `.jks` 文件，也可通过环境变量/CI Secret 注入。未配置时 Gradle 回退到调试签名，只适合本地测试。发布前请执行：

```powershell
apksigner verify --verbose --print-certs .\czconnect.apk
aapt dump badging .\czconnect.apk | Select-String '^package:|^native-code:'
```

确认 `package: name='com.Hello.CZConnect' versionCode='…' versionName='…'`、唯一 `native-code: 'arm64-v8a'`，并核对 SHA-256 与 `version.json` 一致。

## 开源许可与致谢

本仓库的原创修改以 MIT 许可发布。它继承并依赖以下上游工作，详见 [NOTICE.md](NOTICE.md)：

- **CZ-Connect / 滁职通**：本项目，作者与维护者 LYX3412，[仓库地址](https://github.com/LYX3412/CZ-Connect)。
- **adnogpu/newclass**：校园助手基座，MIT，[原作者仓库](https://github.com/adnogpu/newclass)。
- **拾光课程表 / shiguangschedule**：课表设计、个性化与适配工作流参考，Apache-2.0，[上游仓库](https://github.com/ShiguangSchedule/shiguangschedule)。

欢迎提交 Issue 与改进建议；提交代码前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。
