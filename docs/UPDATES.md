# 更新发布 / Releasing updates

## v1.0.0 公开发行包

`更多设置 → 检查更新 / 自动更新 / 关于`。About 显示实际 bundle 版本、上游署名与 MIT 许可。默认不联网：没有设定 GlowLogoStudio 官方仓库的测试版本不查询 LogoLight 或任何假定的仓库。

官方发行包使用 `STUDIO_GITHUB_REPOSITORY=gaoxinkevin/GlowLogoStudio make controls`。默认源码构建仍不配置仓库；衍生项目可显式设置自己的 OWNER/REPO。构建时将仓库固定至 Info.plist。手动检查通过 GitHub REST API `releases/latest` 读取正式 Release，比较三段数字版本，而非字符串；忽略预发行、拒绝不属于该仓库的 URL，404 或网络失败明确提示。开启自动更新设置中的每日检查后，应用运行期间最多每日检查一次，发现新版本提示一次。可进入官方发布页面下载；此模式不会覆盖或安装软件。

## 正式签名自动更新（可选）

不要用未经签名的 ZIP 或自写解压覆盖脚本自动替换应用。GlowLogoStudio 提供可选的 [Sparkle 2](https://sparkle-project.org/documentation/) 发行构建链：由 Sparkle 验证更新签名、下载、安装及重启。用户可独立选择每日检查或自动下载并安装。默认关闭，未配置发布源时没有自动安装路径。菜单栏和控制中心版使用相同宿主标识，因此**分别使用独立更新源**，避免更新后失去 Control Center 扩展。

1. 从 [Sparkle 官方 Releases](https://github.com/sparkle-project/Sparkle/releases) 下载固定审核版 Sparkle 2.11.2 官方 SDK 归档，保存在源码外部；脚本验证固定 SHA-256 后在私有暂存目录解压。未来升级依赖时重新审核并更新固定哈希。保留 SDK 的 LICENSE，不把 SDK 二进制或签名私钥提交至仓库。
2. 确定稳定 bundle ID、Developer ID Application 证书，按 [Sparkle 签名指南](https://sparkle-project.org/documentation/publishing/) 生成并安全保存 EdDSA 私钥，仅将**公钥**注入构建。不要使用演示私钥。签名 appcast（SURequireSignedFeed）和应用归档；包含与宿主一致的 sparkle:bundleIdentifier；提前验证更新归档，禁用 pkg 更新、签名失败后降级及解包前密钥轮换。密钥丢失需要重新手动安装可信版本。
3. 为两个版本分别建立签名 appcast（如 GitHub 的 release asset 或同仓库稳定分支 raw URL）。示例变量属于维护者，命令本身不会发布：

```sh
STUDIO_GITHUB_REPOSITORY='OWNER/REPO' \
STUDIO_SPARKLE_ARCHIVE='/path/to/Sparkle-2.11.2.tar.xz' \
STUDIO_UPDATE_FEED_URL='https://raw.githubusercontent.com/OWNER/REPO/main/updates/control-center.xml' \
STUDIO_UPDATE_PUBLIC_KEY='<base64 EdDSA PUBLIC key>' \
SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
BUNDLE_ID='your.stable.bundle.id' \
make controls
```

完整发行包使用标准 GlowLogoStudio-版本.app 名称（包含控制中心）；可选纯菜单栏包使用 -MenuBar 后缀。使用 `make app` 时将 feed 改成独立的 menu-bar.xml，并设置 STUDIO_CONFIGURATION=release。不能使用 ad-hoc 签名启用自更新。构建脚本会联编 Sparkle、嵌入框架、按内层到外层重签名其服务与辅助应用，最后签名宿主；签名检查不等同于公证。
4. 使用 Apple Developer ID 公证与 staple，保留每次发布的 ZIP、版本号、递增 CFBundleVersion。使用官方 `generate_appcast` 和 `sign_update` 工具签名归档及 appcast；按 Sparkle 文档确认签名公钥匹配、最低 macOS 版本、链接及两种独立分发变体。
5. 在独立测试环境先验证：从上一真实签名版手动检查；检查拒绝被篡改的归档、签名错误、网络离线和回退；用户拒绝自动检查时无后台联网；确认自动安装后重启、旧偏好保留、控制中心控件仍正常。通过这些测试后再发布公开稳定版。

**当前边界**：1.0.0 已配置官方 GitHub Releases 检查，但未配置签名 appcast、签名私钥、公证或自动升级。可选 Sparkle 源代码已与官方 SDK 编译核对；真实下载、验证、安装及控制中心迁移必须在正式发布源配置后实测。

English: Unconfigured builds stay offline. A configured GitHub source enables stable-release checks and optional daily notifications. Signed distribution builds can use Sparkle to verify and install updates only after the maintainer configures a signed appcast and EdDSA public key, signs and notarizes both variants, and validates an actual upgrade. Never commit private signing material.
