# DeepSeek 峰时提醒（Windows）

在 DeepSeek API **高峰时段开始和结束**的那一刻，在 Windows 电脑上弹出置顶提醒窗口、响一声提示音，并往系统通知中心放一条通知。

纯 Windows 自带组件实现（PowerShell + .NET WinForms / WinRT），**不需要安装 Python、Node 或任何依赖**，也不联网、不调用任何 DeepSeek API。

> 非 DeepSeek 官方项目，仅读取公开的峰谷定价规则做本地提醒；请以 [DeepSeek 官方定价页](https://api-docs.deepseek.com/quick_start/pricing) 为准。

## 提醒规则

依据 DeepSeek 官方定价页（2026 年 12 月版）：

> Peak hours are 01:00 - 04:00 and 06:00 - 10:00 UTC, Monday through Friday, excluding Chinese public holidays.
> （高峰时段为北京时间 9:00–12:00、14:00–18:00，仅周一至周五，排除中国法定节假日；其余时间均为闲时，闲时价格为峰时的一半。）

| 时间（北京时间） | 提醒 |
| --- | --- |
| 09:00 | 峰时开始（9:00–12:00） |
| 12:00 | 上午峰时结束 |
| 14:00 | 峰时开始（14:00–18:00） |
| 18:00 | 下午峰时结束 |

- 只在**周一至周五**提醒；周六、周日和中国法定节假日不提醒（与官方口径一致，调休补班的周六/周日也不算）。
- 已内置**国务院办公厅 2027 年部分节假日安排**的全部放假日期（共 29 天）。
- 到点时电脑关机/睡眠而错过的（超过 60 秒）**不补发**。
- 安装后开机登录自动在后台常驻，不需要手动启动。

## 提醒效果

- **屏幕中央弹窗**：置顶显示在当前窗口上方，但不抢键盘焦点；带一声系统提示音；点「知道了」或按 `Esc` 关闭。峰时开始为橙红色、结束为绿色。
- **Windows 系统通知**：来源显示为「DeepSeek 峰时提醒」，留在通知中心（`Win + N` 查看）。
- 如果 Windows 设置里开着**请勿打扰**，系统通知不会滑出横幅、只会直接进入通知中心；弹窗和提示音不受影响。

## 安装

适用于 Windows 10 / 11（系统需要自带 Windows PowerShell 5.1，所有 Win10/11 都有）。

1. 点页面上方 **Code → Download ZIP** 下载仓库，**解压到一个固定的目录**（不要直接在压缩包里运行；路径带中文或空格都可以）。
2. 双击 **`install.cmd`**。成功后会有三行 `[OK]`：开机自启快捷方式、开始菜单快捷方式 + 通知标识、后台守护进程。
3. 想马上看一次效果：
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\notify.ps1 -Index 0
   ```
   `-Index` 取 0–3，分别对应 09:00 / 12:00 / 14:00 / 18:00 四条提醒。
4. 完之后这个文件夹**不要删、不要移动**（开机自启快捷方式指向这里）；如需换位置，移动后重新运行一次 `install.cmd`。

也可以在 PowerShell 里运行 `powershell -ExecutionPolicy Bypass -File .\install.ps1`（支持 `-Restart` 重启守护进程）。

## 卸载

双击 **`uninstall.cmd`**：停止后台守护进程，并删除开机自启和开始菜单快捷方式（程序文件保留，可随时再运行 `install.cmd` 装回来）。

## 自定义

所有可调项都在 `config.json`，改完保存即生效（守护进程每 10 秒检测一次文件变化，无需重启）。

| 字段 | 含义 |
| --- | --- |
| `triggers[].time` | 触发时间，24 小时制 `HH:mm`，按 `timezone` 时区解释 |
| `triggers[].badge` / `title` / `message` | 弹窗大字、窗口标题、通知正文 |
| `triggers[].accent` | 弹窗配色（默认峰时开始橙红 `#D9480F`、结束绿色 `#0E8A6D`） |
| `holidays` | 不提醒的放假日（`yyyy-MM-dd`） |
| `excludeWeekends` | 是否跳过周六周日，默认 `true` |
| `graceSeconds` | 允许的延迟秒数（默认 60）；超过即视为错过、不补发 |
| `pollSeconds` | 守护进程检查间隔（默认 10 秒） |
| `popup.sound` | 提示音：`Exclamation` / `Asterisk` / `Question` / `Hand` / `Beep` / `none` |
| `popup.okText` | 弹窗按钮文字 |
| `toast.enabled` | 是否发 Windows 系统通知，默认 `true` |
| `footnote` | 弹窗左下角的小字说明 |

**DeepSeek 调整规则时**：改 `triggers` 里的时间（以及文案）即可。
**后续年份的节假日**：等国务院公布新一年放假安排后，把放假日期按 `"2028-01-01"` 的格式追加进 `holidays` 数组（调休补班的周末不用加，因为本来就不在周一至周五范围内）。

**查看接下来会在哪些时间提醒**：

```powershell
powershell -ExecutionPolicy Bypass -File .\daemon.ps1 -Preview -PreviewDays 30
```

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `config.json` | 全部可调项：时间点、文案、节假日表、提示音、通知开关等 |
| `daemon.ps1` | 后台守护进程：算出下一个提醒时间，到点拉起 `notify.ps1`；带 `-Preview` 预览模式 |
| `notify.ps1` | 一次提醒：发系统通知 + 播放提示音 + 弹出居中窗口 |
| `start-hidden.vbs` | 无窗口启动守护进程（快捷方式指向它） |
| `install.ps1` / `install.cmd` | 安装/修复：创建快捷方式、注册通知应用标识、启动守护进程 |
| `uninstall.ps1` / `uninstall.cmd` | 停用：停止守护进程、删除快捷方式 |
| `daemon.log` / `notify.log` | 运行日志（下次提醒时间、已触发/已跳过记录、报错），运行后生成 |

## 原理与常见问题

- **怎么做到的**：`daemon.ps1` 每 10 秒用当前时间对比配置生成的下一次触发时间（按 `China Standard Time` 计算，所以电脑改时区也不影响）。到点后启动 `notify.ps1`：用 WinRT `ToastNotificationManager` 发系统通知（利用开始菜单快捷方式注册的 AppUserModelID，所以通知来源显示为「DeepSeek 峰时提醒」），用 `SystemSounds` 播提示音，用 WinForms 画置顶弹窗（`SetProcessDpiAwareness` 适配高分屏缩放）。
- **开机自启**：`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\DeepSeek峰时提醒.lnk` → `wscript.exe start-hidden.vbs` → 隐藏窗口运行 `daemon.ps1`。
- **为什么通知中心有时看不到横幅**：系统开着「请勿打扰」（设置 → 系统 → 通知），此时所有通知都只进通知中心。弹窗和声音不受影响。
- **没弹提醒？** 先看 `daemon.log`：正常时会有 `Next reminder: yyyy-MM-dd HH:mm`，到点会有 `Fired reminder`；若时间早过了 60 秒会记 `Skipped missed reminder`（关机/睡眠错过，不补发）。再看 `notify.log` 有无报错。
- **会被杀毒软件拦吗**：脚本只做本地窗口/通知/声音，不联网不写系统目录（只写当前目录日志 + 用户自己的开始菜单/启动快捷方式）。如被拦截请放行；介意的可以只跑 `notify.ps1` 前先读代码。
- **依赖浏览器/编辑器吗**：不依赖，只要求 Windows PowerShell 5.1（系统自带）。

## License

[MIT](LICENSE)
