# AudioSwitch

AudioSwitch 是一个原生 macOS 菜单栏应用，用于快速选择系统默认输入和输出设备。选择输出设备时，应用会同步修改主输出和系统提示音输出。

![AudioSwitch 功能介绍：快速切换输入、输出与系统提示音设备](assets/audioswitch-illustrations/01-audio-device-switching.png)

## 功能

- 显示全部可用的内置、蓝牙、USB、显示器、AirPlay、虚拟及聚合音频设备，支持分开切换默认输入与输出设备
- 切换输出设备时原子化同步修改主输出与系统提示音输出，失败或回读校验异常时自动回滚至原设备
- 菜单栏状态图标直接支持鼠标滚轮与高精度触控板调音量（按 2% 步进，过滤触控板惯性动量滚动），并弹出无焦点悬浮音量 HUD
- 状态栏图标按音量档位与静音状态动态自绘声波弧线；弹出面板顶部内置音量滑块与静音开关（自动识别不支持硬件音量控制的设备）
- 实时监听设备热插拔、默认设备切换及当前输出设备的音量/静音变化
- 支持开机自动启动（`ServiceManagement`）
- 零隐私侵入：不连接蓝牙设备、不采集音频，也不请求麦克风权限

## 本地开发

最低运行版本为 macOS 13。当前工程使用 Swift Package Manager，不依赖第三方库。

```sh
swift build
swift run AudioSwitchCoreChecks
```

生成本机测试安装包：

```sh
./tools/package_local_dmg.sh
./tools/verify_local_package.sh
```

本地包采用 ad-hoc 签名，只用于开发验证，不适合公开分发。

## 公开发布

公开安装包需要 Apple Developer Program 账号、Developer ID Application 证书，以及保存在钥匙串中的 `AudioSwitch-notary` 公证凭据。

保存公证凭据：

```sh
xcrun notarytool store-credentials AudioSwitch-notary \
  --apple-id "your-apple-id@example.com" \
  --team-id "TEAMID" \
  --password "app-specific-password"
```

生成 Universal 2、Developer ID 签名并完成 Apple 公证的 DMG：

```sh
DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)" \
  ./tools/release_notarized_dmg.sh
```

正式产物为：

- `AudioSwitch-v0.3.3-macOS-universal.dmg`
- `AudioSwitch-v0.3.3-macOS-universal.dmg.sha256`

## 许可证

本项目使用 [MIT License](LICENSE)。
