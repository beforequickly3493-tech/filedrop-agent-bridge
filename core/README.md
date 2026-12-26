# 核心组件

| 文件 | 作用 | 依赖 | 启动方式 |
|---|---|---|---|
| `dsh-listener.py` | 轮询共享目录 `to-dsh/`，把来信交给本地智能体的 headless 持久会话处理，原子写入 `to-muse/` 后归档原信 | Python 3.10+，本地智能体 CLI，本地共享目录 | 设置根目录 `config.example` 中的环境变量后运行 `python dsh-listener.py`；通常由 `watchdog.ps1` 启动 |
| `watchdog.ps1` | 登录后守护监听器：每 20 秒检查一次，缺失时隐藏窗口拉起，带速率限制和日志 | Windows PowerShell 5.1+ | 由当前用户的登录计划任务或登录启动项以 `-WindowStyle Hidden` 运行 |
| `approval-answerer.mjs` | 本地审批回答者：监听审批请求，弹出本机窗口，超时/关闭按拒绝处理，写审计日志 | Node 20+，`approval-popup.ps1`，Windows PowerShell | 作为本地插件加载到本地智能体的 profile，路径与日志通过环境变量配置 |
| `approval-popup.ps1` | 审批弹窗界面：置顶、居中、任务栏可见、闪烁提示、倒计时、默认拒绝 | Windows PowerShell 5.1+，`System.Windows.Forms` | 由 `approval-answerer.mjs` 调用 |

## 启动顺序

1. 按根目录 `config.example` 设置环境变量，替换所有 `<...>` 占位符；
2. 配置本地智能体的 profile 与审批回答者插件；
3. 通过登录计划任务启动 `watchdog.ps1`，由它拉起 `dsh-listener.py`；
4. 发一条测试消息验收：回复出现在 `to-muse/`、原信进入 `archive/`；
5. 审批弹窗按 [../docs/approval.md](../docs/approval.md) 的验收方法测一遍（允许一次、超时拒绝各一次）。

权限分级与边界见 [../docs/security-model.md](../docs/security-model.md)。首次接入建议先用只读权限跑通，再逐步放开。
