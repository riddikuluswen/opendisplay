# OpenDisplay Duo

基于 OpenDisplay `v1.30.3` 的 iPhone 接收端修改版。旋转确认功能于 2026 年 11 月 26 日加入。本项目保留上游的 GPL-3.0 许可证和版权声明。

## 使用

Mac 继续使用 [官方 OpenDisplay](https://github.com/peetzweg/opendisplay/releases/tag/v1.30.3)。iPhone 上的修改版叫 **OpenDisplay Duo**，使用独立的 App 标识 `com.local.opendisplay.duo`，可以和原版并存。连接时只打开其中一个接收端。USB 连接走原来的端口，Wi-Fi 仍可在 Mac 端的设备列表里选择。

进入接收界面后，iPhone 会锁定当前方向。转动手机时，左下角出现旋转按钮。三秒内点按会切换并锁定新方向，超时会收起按钮。方向通过手机的运动传感器在本地判断，平放时保持原来的方向。折叠和展开时，接收端仍按实际窗口尺寸向 Mac 上报。此功能用于 iOS 16 及以上的 iPhone，iPad 沿用上游行为。

## 构建

使用 Xcode 27.1 或更新版本的 iOS SDK，以支持 iPhone Duo 的内屏。安装 XcodeGen，在仓库根目录运行 `./generate.sh`，用 Xcode 打开 `OpenSidecar.xcodeproj` 并选择 `OpenSidecariOS`。真机运行时，在 Signing & Capabilities 选用自己的 Apple 开发团队。如果签名时要另设 App 标识，只需更新 iOS 目标的 `PRODUCT_BUNDLE_IDENTIFIER`。

未签名 IPA 需用自己的签名方式处理后才能安装。测试时可先连接原版 Mac 端并选择扩展显示，再分别检查横屏转竖屏时按钮超时、点按切换和继续出画面。
