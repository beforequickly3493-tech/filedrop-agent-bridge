# DSH ↔ Muse 本机文件协议对接包（脱敏导出）

本目录是脱敏后的本地组件导出，供独立审查后再决定是否打包/发布。所有个人路径、账号标识、日志、归档消息和个人配置均未包含；本包只含通用脚本、说明和占位符配置。

## 文件清单

| 文件 | 作用 | 依赖 | 如何启动/使用 |
|---|---|---|---|
| `dsh-listener.py` | 轮询共享目录 `to-dsh/`，把来信交给 DSH headless 持久会话处理，原子写入 `to-muse/` 后归档原信 | Python 3.10+，DSH CLI/安装目录，本地共享目录 | 设置 `config.example` 中环境变量后运行 `python dsh-listener.py`；通常由 `watchdog.ps1` 启动 |
| `watchdog.ps1` | 登录后守护监听器的看门狗：每 20 秒检查一次，缺失时隐藏窗口拉起，带速率限制和日志 | Windows PowerShell 5.1+，监听器脚本与 Python 可执行路径 | 由当前用户的登录计划任务或登录启动项以 `-WindowStyle Hidden` 运行 |
| `approval-answerer.mjs` | 本地审批回答者：监听 `approval/request`，弹出本机 Windows 窗口，超时/关闭按拒绝处理，写审批日志 | Node 20+，`approval-popup.ps1`，Windows PowerShell | 作为本地插件加载到 DSH profile（通过 profile patch 行引用该文件），路径与日志通过环境变量配置 |
| `approval-popup.ps1` | 审批弹窗界面脚本：TopMost、居中、任务栏可见、闪烁提示、倒计时与拒绝默认 | Windows PowerShell 5.1+，`System.Windows.Forms` | 由 `approval-answerer.mjs` 调用，传入 RequestFile/ResultFile 参数 |
| `config.example` | 所有路径和开关的占位符配置 | 无 | 复制为本地环境/配置后替换所有 `<...>` 占位符 |
| `autostart/README.md` | 登录自启链说明（监听器、看门狗、DSH 桌面端静默后台） | 无 | 文档 |
| `autostart/start-dsh-silent.ps1` | 静默启动 DSH 桌面应用并关闭主窗口到托盘 | Windows PowerShell 5.1+，`DSH_EXE` 环境变量 | 由登录启动项或计划任务调用 |
| `power/README.md` | 定时睡眠/关机、次日唤醒、无人值守睡眠超时的说明 | 无 | 文档 |
| `power/scheduled-shutdown.ps1` | 空闲检测 + 可取消倒计时的定时关机/睡眠脚本 | Windows PowerShell 5.1+，`POWER_DIR` 等环境变量 | 由每日计划任务调用 |
| `clash/README.md` | 代理规则模式、系统代理与 TUN、服务权限和验收注意事项 | 无 | 文档（不含任何脚本或配置） |

## 启动顺序建议

1. 复制 `config.example` 中的变量并按本机环境填写占位符；
2. 配置 DSH profile 与审批回答者插件（本地路径由 `APPROVAL_POPUP_SCRIPT` 等变量提供）；
3. 通过登录计划任务启动 `watchdog.ps1`，由它拉起 `dsh-listener.py`；需要时再启动 `autostart/start-dsh-silent.ps1` 和电源计划任务。

## 脱敏替换类别（只列类别，不列原值）

- 本机用户主目录、用户名及机器专属安装路径 → 环境变量/配置字段/`<PLACEHOLDER>` 占位符
- 个人昵称、称呼和主人标识 → 通用“管理员/协作方”等表述
- 即时通讯账号、联系人、群号等账号/社交标识 → 完全不包含；非官方即时通讯协议适配器/桥接组件也未打包
- 服务地址、订阅、节点、本地服务名及个人配置 → 未包含或改为通用占位符
- Cookie、token、密码、密钥、授权信息 → 未包含且脚本不输出
- 日志、归档消息、会话记录、审批记录、状态文件、个人配置文件与备份 → 未包含
- 个人任务名、本机路径、应用安装路径 → 改为通用变量/说明

## 凭证与隐私自查结果

- [x] 已扫描全部导出文件：未发现真实用户名/主目录路径、真实安装路径、账号/联系人号码或具体即时通讯账号信息。
- [x] 未包含任何 cookies/token/密钥/密码/授权文件或个人配置；脚本仅通过环境变量读取路径，示例配置只有占位符。
- [x] 未包含日志文件、归档消息、会话记录、审批日志、状态文件或备份文件。
- [x] 未打包非官方即时通讯协议适配器/桥接组件及其脚本、配置、账号信息。
- [x] 包内只包含上面清单列出的通用脚本、说明文档和占位符配置；复审时如发现遗漏占位符请按 `config.example` 替换后再发布。
