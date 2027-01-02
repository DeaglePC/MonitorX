# MonitorX 隐私政策 / Privacy Policy

最后更新 / Last updated: 2027-01-02

## 简体中文

MonitorX 不向开发者收集或上传个人信息，不含统计、广告或崩溃上报。

- **系统监控在本机完成**：CPU、内存、网络、磁盘等系统监控不发起网络请求。
- **直装版手动更新**时，点击「检查更新」会向 GitHub 请求公开的最新正式版信息，在本机比较版本。点击「下载更新」后，才会从 GitHub 及其文件分发服务下载更新包和所需的校验信息。GitHub 可收到 IP 地址等常规请求信息。请求不包含监控读数、额度、会话内容或账号凭证。App Store 版不发起这些请求。
- **可选 Codex 额度监控（直装版）**：默认由本机官方 Codex CLI 查询额度。主动启用「Codex 直接查询」并确认授权后，MonitorX 会读取本机 Codex `auth.json` 中的访问令牌和账号标识，仅发送给 ChatGPT 官方额度端点。令牌仅在请求期间保留于内存，不保存、导出、刷新或向开发者发送；不发起模型任务。可点击「仅使用 CLI」撤销直接读取授权，也可关闭卡片和菜单栏额度来停止查询。额度及更新时间保存在进程内存中。
- **数据只在本机**：CPU、内存、网络、磁盘、电池和硬件信息都在你的 Mac 上实时读取并显示，不会离开这台设备。
- **本地设置**：菜单栏显示项、语言、开机启动及额度授权等偏好设置保存在本机的 macOS 偏好设置中。额度授权可在 App 内撤销；删除 App 不会删除用户选择的源快照文件。
- **可选 Claude 额度监控（直装版）**：确认授权后，只读访问官方 Claude Code 本机 OAuth 凭证文件或 macOS Keychain 项，仅将访问令牌发送到 Anthropic 官方额度端点。令牌只在请求期间存在于内存，不保存、导出、刷新或向开发者发送；不会发起模型任务或读取对话。后台查询不显示 Keychain 授权提示，手动连接/刷新可触发系统授权。额度及更新时间保存在进程内存中；断开撤销访问并清除读数。若此前使用状态栏桥接，断开也会恢复原状态栏配置。第三方使用订阅凭证存在服务条款风险。
- **可选 Antigravity 额度监控（直装版）**：通过本机官方 `agy usage --json` CLI 只读查询额度，登录凭证完全保留在 Antigravity 内，MonitorX 不读取、保存或上传任何令牌。
- **多 Agent Token 统计（直装版）**：在本机增量扫描 Antigravity、Claude Code、Codex、Gemini CLI 的会话日志文件，仅提取时间戳、模型名称与 token 计数用于展示统计与热力图，不读取或保存对话正文，也不上传任何数据。汇总缓存保存在本机 `Application Support/MonitorX`。
- **额度文件与日志目录授权（App Store 版）**：额度快照仅读取你通过系统文件选择框明确选择的 JSON 文件，拒绝登录凭证和非额度字段；Token 统计仅在你通过系统文件夹选择框明确授权日志目录后，以只读 security-scoped bookmark 在本机提取 token 数值（不读取登录凭证、不保存对话内容、不运行外部 CLI、不联网）。随时可在 App 内断开单个或全部授权并清除内存读数，不删除源文件。
- **分享导出**：只有在你主动选择复制或保存时，MonitorX 才会把当前页面的图片或文字放到剪贴板或你选择的位置。导出内容可能包含 Codex、Claude、Antigravity 额度及 Token 统计信息，不含设备序列号。

如果本政策有变更，会在此页面更新。如有疑问，请在 [GitHub Issues](https://github.com/DeaglePC/MonitorX/issues) 联系我们。

## English

MonitorX does not collect or upload personal information to the developer. It contains no analytics, ads or crash reporting.

- **Local system monitoring**: CPU, memory, network and disk monitoring make no network requests.
- **Manual updates in the direct edition** contact GitHub when you choose Check for Updates. MonitorX compares versions locally. Choosing Download Update retrieves the installer and any required checksum file from GitHub and its download hosts. GitHub receives standard request information such as your IP address. The requests contain no monitoring data, quotas, conversation content or account credentials. The App Store edition makes none of these requests.
- **Optional Codex quota monitoring (direct edition)**: by default, the official local Codex CLI queries quota. After you explicitly enable direct queries and confirm consent, MonitorX reads the access token and account identifier from the local Codex `auth.json` and sends them only to the official ChatGPT quota endpoint. The token is held in memory only during the request; it is never saved, exported, renewed or sent to the developer. No model task is initiated. Use CLI only revokes direct credential access; disabling both quota displays stops polling. Readings and timestamps stay in process memory.
- **Your data stays on your Mac**: CPU, memory, network, disk, battery and hardware information is read and displayed locally and never leaves your device.
- **Local settings**: preferences such as menu bar items, language, launch at login and quota grants are stored in macOS preferences on your Mac. Quota access can be revoked in the app. Removing the app does not delete user-selected source snapshots.
- **Optional Claude quota monitoring (direct edition)**: after explicit consent, MonitorX reads official local Claude Code OAuth credentials from its file or macOS Keychain item and sends the access token only to the official Anthropic quota endpoint. Tokens remain in request memory and are never saved, exported, renewed or sent to the developer. No model tasks or conversation reads occur. Background requests never display Keychain prompts; manual connect/refresh can request system authorization. Quota readings and timestamps remain in process memory. Disconnect revokes access and clears readings, restoring any previously installed MonitorX status-line bridge. Third-party subscription credential reuse carries service terms risk.
- **Optional Antigravity quota monitoring (direct edition)**: queries quota read-only via the official local `agy usage --json` CLI. Credentials remain entirely inside Antigravity; MonitorX never reads, stores, or transmits tokens.
- **Multi-agent token statistics (direct edition)**: incrementally scans local Antigravity, Claude Code, Codex, and Gemini CLI session logs to extract only timestamps, model names, and token counts. Conversation text is never stored or uploaded; numeric summaries are cached locally in `Application Support/MonitorX`.
- **Quota file & log folder access (App Store edition)**: quota snapshots read only JSON files explicitly selected via the system file picker (credential files and non-quota fields are rejected). Token statistics scan only log folders explicitly granted through the system folder picker using read-only security-scoped bookmarks, reading only token counts locally with no credential access, no conversation storage, no external CLI execution, and no network access. You can revoke individual or all grants anytime inside the app without affecting source files.
- **Sharing**: only when you choose to copy or save does MonitorX put page images or text on the clipboard or in your selected location. Exports may include Codex, Claude, Antigravity quota and token statistics and omit the device serial number.

Any changes to this policy will be posted on this page. Questions: [GitHub Issues](https://github.com/DeaglePC/MonitorX/issues).
