# 参与贡献

欢迎提交 Issue 和 Pull Request。请先创建 Issue 说明问题、复现场景和期望行为；涉及校园页面、账号、支付或个人数据的截图请先脱敏。

## 本地检查

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

提交前请保持改动聚焦，补充对应测试，并把可公开的发布说明同步写入 `CHANGELOG.md`。不要提交 `.dart_tool/`、`build/`、`release/`、`android/.gradle/`、`android/local.properties`、任何 `*.jks`、`key.properties`、真实课表、个人账号或设备日志。

## 许可

贡献到本项目的原创修改按根目录 `LICENSE` 的 MIT 许可发布；来自其他上游的文件保留其原作者许可与署名，见 `NOTICE.md`。
