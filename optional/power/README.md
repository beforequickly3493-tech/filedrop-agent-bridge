# 电源与定时睡眠/唤醒说明（可选模块）

本目录仅说明通用的定时睡眠/关机与次日唤醒思路，不含个人机器路径、账号或代理配置。

## 组件与依赖

- `scheduled-shutdown.ps1`：计划任务在每天固定时间运行，先检测空闲时间与编辑器窗口；若用户活跃则跳过，否则显示可取消的 5 分钟倒计时。结束后读取 `POWER_MODE_FILE`：内容为 `sleep` 时调用系统挂起 API，否则执行系统关机。
- **定时唤醒**：创建一个每天清晨运行的计划任务（动作可为 `cmd /c exit`），并在任务设置里启用 `WakeToRun`，使 Windows 能在睡眠/休眠状态按计划唤醒。
- **插电策略（建议）**：插电时“合盖不采取任何操作”、睡眠超时=0、休眠超时=0；电池策略保持原样。
- **无人值守睡眠超时**：Windows 隐藏设置 `System unattended sleep timeout`（子组 睡眠 / 设置 GUID `7bc4a2f9-d8fc-4469-b07b-33eb785aaca0`）默认约 2 分钟，会让被定时任务唤醒但无人操作的机器很快又睡回去。需要用 `powercfg /setacvalueindex SCHEME_CURRENT SUB_SLEEP 7bc4a2f9-d8fc-4469-b07b-33eb785aaca0 0` 把 AC 值设为 0（从不），再执行 `powercfg /setactive SCHEME_CURRENT` 生效；电池 DC 保持不变。
- **注意**：单纯的 `SetSuspendState` 调用在部分机器上可能只进入 Away Mode/仅灭屏；需要确认系统确实进入睡眠并能在计划时间被唤醒。

## 启动方式

在任务计划程序中注册每日触发任务指向 `scheduled-shutdown.ps1`，并通过环境变量提供 `POWER_DIR`、`POWER_MODE_FILE`、`POWER_LOG_FILE`（见 `../config.example`）。所有路径用占位符替换，不提交真实日志或机器名。
