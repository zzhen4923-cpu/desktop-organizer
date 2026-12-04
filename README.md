# Desktop Organizer（一键整理桌面）

[![Windows](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6?logo=windows)](https://www.microsoft.com/windows)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell)](https://learn.microsoft.com/powershell/)
[![License: MIT](https://img.shields.io/badge/License-MIT-22C55E.svg)](LICENSE)

面向 Windows 10 / 11 的轻量级 **一键桌面整理工具**，零第三方运行库依赖（纯原生 PowerShell + WinForms 深色面板），深度适配开源桌面玻璃分区工具 **[PecoFence](https://github.com/DayuanJiang/PecoFence)**，也可脱离 PecoFence 独立使用。

---

## 核心特性

- **真·一键整理，无黑框闪烁**：通过 `launch-organizer.vbs` 静默唤起深色结果面板，直观展示归类明细，并提供 **「再次整理」「仅预览」「撤销上次整理」「打开桌面资料」** 等交互按钮。
- **五大分区框自动分流 + 统一前缀命名**：自动识别新安装软件的快捷方式（`.lnk` / `.url`），加上清晰的 `[分类]` 前缀并同步归入对应目录：
  | 目标分区框 | 实际目录（`桌面资料\` 下） | 自动识别前缀 |
  | --- | --- | --- |
  | **常用工具箱** | `常用工具箱` | `[AI]`、`[VPN]`、`[浏览器]`、`[办公]` |
  | **生产力工具箱** | `生产力工具箱` | `[3D]`、`[CAD]`、`[设计]`、`[开发]` |
  | **娱乐工具箱** | `娱乐工具箱` | `[视频]`、`[音乐]`、`[游戏]` |
  | **社交工具箱** | `社交工具箱` | `[社交]` |
  | **终端与 PowerShell** | `终端与PowerShell` | `[终端]` |
  | **其他软件** | `软件快捷方式` / 公用 `其他软件（公用）` | 未命中以上关键词的软件快捷方式 |
- **散落桌面文件按类型归档**：
  - 图片与设计素材（`.png/.jpg/.psd/.blend/.dwg/.unity` 等）→ `桌面资料\图片与设计素材`
  - 文档资料（`.docx/.xlsx/.pptx/.pdf/.txt/.md` 等）→ `桌面资料\文档资料\工作与其他资料`
  - 安装包与压缩包（`.zip/.rar/.7z/.exe/.msi/.iso` 等）→ `桌面资料\安装包与压缩包`
  - 脚本 / 网页 / 影音录屏 → `项目与工具\启动脚本`、`项目与工具\网页`、`影音与录屏`
  - 桌面已有文件夹默认保留原位，不误移动；同名文件自动追加 `(2)`、`(3)` 防覆盖。
- **安全体检 + 100% 可撤销**：
  - 自动对各工具箱内的快捷方式执行**去重**、**失效检测**（卸载残留的死链）以及**广告劫持拦截**（如带 `hao360` 劫持参数的 IE 快捷方式）。
  - 所有被清理项均**不会永久删除**，而是安全隔离到 `桌面资料\_整理回收备份\<时间戳>`；每次整理都会生成 `last-run-manifest.json`，随时一键原路撤销。
- **按需提权处理公用桌面**：日常整理无需 UAC 弹窗；当检测到 `C:\Users\Public\Desktop` 有新安装软件留下的快捷方式时，界面自动显示 **「提权整理公用桌面」** 按钮按需处理。
- **联动 PecoFence 自适应**：整理后自动检查 PecoFence 运行状态，并对所有门户框与文件夹框执行 `fence fit` 自适应高度，保留你手动调整的摆放位置与收起状态。

---

## 快速开始

### 1. 克隆项目

```powershell
git clone https://github.com/zzhen4923-cpu/desktop-organizer.git
cd desktop-organizer
```

### 2. 一键初始化目录与快捷方式

仅创建目录与「一键整理桌面」快捷方式：

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

如果希望同时自动安装并配置 **PecoFence** 五大桌面玻璃分区框：

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -WithPecoFence
```

*(如果想把「一键整理桌面」快捷方式直接放在桌面根目录，可追加 `-PutOnDesktop`。)*

---

## 使用方式

- **图形界面一键整理**：双击创建好的 **`[办公] 一键整理桌面`** 快捷方式，或直接运行 [一键整理桌面.bat](一键整理桌面.bat)。
- **一键撤销**：点击结果窗口里的 **「撤销上次整理」**，或双击 [撤销上次整理.bat](撤销上次整理.bat)。
- **命令行 / 定时任务静默模式**：
  ```powershell
  # 仅预览演练（不移动任何文件）
  powershell -ExecutionPolicy Bypass -File .\organize-desktop.ps1 -DryRun -Silent

  # 静默执行一键整理
  powershell -ExecutionPolicy Bypass -File .\organize-desktop.ps1 -Silent

  # 静默撤销最近一次整理
  powershell -ExecutionPolicy Bypass -File .\organize-desktop.ps1 -Undo -Silent
  ```

---

## 自定义分类与白名单规则

- **公共默认规则**：直接编辑 [rules.json](rules.json) 可增减软件关键词、分类前缀、文件扩展名映射或广告拦截正则。
- **本机私有规则（推荐）**：复制 [rules.local.example.json](rules.local.example.json) 为 `rules.local.json`（已被 `.gitignore` 忽略），填入只属于本机的受保护目录或额外规则，脚本启动时会自动合并：
  ```json
  {
    "protectedDesktopNames": [
      "我的重要项目文件夹"
    ]
  }
  ```

---

## 目录结构

```text
desktop-organizer/
├── organize-desktop.ps1      # 核心整理引擎、撤销逻辑、PecoFence 联动与 WinForms 深色界面
├── rules.json                # 通用分类规则、扩展名映射与广告过滤配置
├── rules.local.example.json  # 本机私有覆盖规则模板（复制为 rules.local.json 生效）
├── install.ps1               # 一键初始化脚本（可选自动配置 PecoFence 分区框）
├── launch-organizer.vbs      # 无黑框静默启动器
├── 一键整理桌面.bat           # 一键整理批处理入口
├── 撤销上次整理.bat           # 一键撤销批处理入口
├── organizer.ico             # 工具箱应用图标
├── LICENSE                   # MIT 开源许可证
└── README.md                 # 项目说明文档
```

## License

本项目基于 [MIT License](LICENSE) 开源。
