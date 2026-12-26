/**
 * Local human approval answerer for a headless DSH profile (generic edition).
 *
 * Listen to the `approval/request` waterfall, show a local Windows popup, and
 * return only closed outcomes: approve -> 'allowed-once', reject/close/timeout
 * -> 'rejected', withdrawn -> 'cancelled', failure -> 'unavailable'.
 * Settings come from environment variables (see config.example).
 */
import { spawn } from 'node:child_process'
import { appendFileSync, mkdirSync, readFileSync, unlinkSync, writeFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'
import { dirname, join } from 'node:path'
import { tmpdir } from 'node:os'

export const name = 'approval-answerer'

const DEFAULTS = {
  timeoutMs: Number(process.env.APPROVAL_TIMEOUT_MS || 120000),
  logFile: process.env.APPROVAL_LOG_FILE || '<LOG_DIR>/approvals.log',
  popupScript: process.env.APPROVAL_POPUP_SCRIPT || '<APPROVAL_POPUP_SCRIPT>',
  powershell: process.env.POWERSHELL_EXE || '<POWERSHELL_EXE>',
}

const TOOL_FRIENDLY = {
  pwsh: '运行 PowerShell 命令',
  bash: '运行命令行命令',
  write: '创建或写入文件',
  edit: '修改文件',
  read: '读取文件',
  glob: '查找文件',
  grep: '搜索文件内容',
  web_search: '联网搜索',
  web_fetch: '访问网页',
  job_kill: '停止后台任务',
  delete: '删除文件',
}

function sanitize(value, max = 1500) {
  let text = String(value ?? '')
  text = text.replace(/(bearer\s+)\S+/gi, '$1[redacted]')
  text = text.replace(/((?:api[_-]?key|token|cookie|password|passwd|secret|authorization)\s*[:=]\s*)\S+/gi, '$1[redacted]')
  text = text.replace(/[A-Za-z0-9+/=_-]{64,}/g, '[blob]')
  text = text.replace(/\r\n/g, '\n').replace(/\r/g, '\n')
  return text.length > max ? text.slice(0, max) + '…' : text
}

function parseArguments(raw) {
  if (typeof raw !== 'string' || raw.trim() === '') return {}
  try {
    const parsed = JSON.parse(raw)
    return parsed && typeof parsed === 'object' ? parsed : {}
  } catch { return null }
}

function ensureDir(path) { try { mkdirSync(path, { recursive: true }) } catch {} }

function appendLog(logFile, entry) {
  try {
    ensureDir(dirname(logFile))
    appendFileSync(logFile, JSON.stringify(entry) + '\n', 'utf8')
  } catch {}
}

function friendlyTool(toolName) { return TOOL_FRIENDLY[toolName] || '工具调用' }

function buildPopupRequest(cfg, request, toolInfo) {
  const session = request?.agent?.session
  const sessionId = String(request?.agent?.id ?? session?.id ?? session?.header?.id ?? '未知会话')
  const cwd = String(session?.header?.cwd ?? '')
  const toolName = String(request?.toolName || '未知工具')
  const callId = request?.callId === undefined ? '' : String(request.callId)
  const rawArgs = toolInfo?.arguments ?? ''
  const args = parseArguments(rawArgs)
  const reasonText = String(request?.reason ?? '')
  const escalation = reasonText.match(/^escalate sandbox to ([a-z-]+):\s*(.*)$/s)

  const opLines = []
  let impact = '仅影响本次工具调用；拒绝、超时或关闭窗口后该操作不会执行，也不会影响后续操作。'
  if (escalation) {
    const mode = escalation[1]
    impact = `这次调用会临时把权限提升到 ${mode}（可越过当前沙箱限制）；仅对这一次工具调用有效，不会长期记住授权，也不会自动批准后续请求。`
  }

  const argObj = args && typeof args === 'object' ? args : null
  if (toolName === 'pwsh' || toolName === 'bash') {
    opLines.push(`操作：${friendlyTool(toolName)}`)
    if (argObj) {
      if (typeof argObj.command === 'string') opLines.push('命令：\n' + sanitize(argObj.command, 1400))
      if (typeof argObj.description === 'string' && argObj.description.trim()) opLines.push('命令说明：' + sanitize(argObj.description, 300))
      if (typeof argObj.workdir === 'string' && argObj.workdir.trim()) opLines.push('工作目录：' + sanitize(argObj.workdir, 300))
    }
  } else if (toolName === 'write') {
    opLines.push('操作：创建或写入文件')
    if (argObj) {
      const target = argObj.file_path ?? argObj.path
      if (typeof target === 'string' && target.trim()) opLines.push('目标文件：' + sanitize(target, 400))
      if (typeof argObj.content === 'string') opLines.push('写入内容（预览）：\n' + sanitize(argObj.content, 400))
    }
  } else if (toolName === 'edit') {
    opLines.push('操作：修改文件')
    if (argObj) {
      const target = argObj.file_path ?? argObj.path
      if (typeof target === 'string' && target.trim()) opLines.push('目标文件：' + sanitize(target, 400))
      if (typeof argObj.old_string === 'string') opLines.push('原内容（预览）：\n' + sanitize(argObj.old_string, 260))
      if (typeof argObj.new_string === 'string') opLines.push('新内容（预览）：\n' + sanitize(argObj.new_string, 260))
    }
  } else {
    opLines.push(`操作：调用工具 ${toolName}（${friendlyTool(toolName)}）`)
    if (typeof rawArgs === 'string' && rawArgs.trim()) opLines.push('工具参数（预览）：\n' + sanitize(rawArgs, 1000))
    else if (argObj && Object.keys(argObj).length > 0) opLines.push('工具参数（预览）：\n' + sanitize(JSON.stringify(argObj), 1000))
  }
  if (opLines.length === 0) opLines.push(`操作：调用工具 ${toolName}（${friendlyTool(toolName)}）`)

  const humanReason = request?.displayReason?.zh || request?.displayReason?.en || request?.reason || '（未提供说明）'
  const timeoutSeconds = Math.max(5, Math.round(cfg.timeoutMs / 1000))
  const lines = [
    '发起方：DSH 本机代理会话（headless；由共享文件监听任务或本机验收测试驱动）',
    `会话 ID：${sessionId}`,
    cwd ? `工作目录：${sanitize(cwd, 300)}` : '',
    '',
    `工具：${toolName}（${friendlyTool(toolName)}）`,
    callId ? `调用 ID：${callId}` : '',
    '',
    ...opLines,
    '',
    `影响范围：${impact}`,
    '',
    `申请说明：${sanitize(humanReason, 700)}`,
    '',
    `只有点击“批准这一次”按钮才会执行这一次；点“拒绝”、关闭窗口、或 ${timeoutSeconds} 秒内未选择，都按拒绝处理，不会自动批准。`,
  ]
  return {
    WindowTitle: 'DSH 审批请求',
    Title: 'DSH 需要管理员确认一次操作',
    Subtitle: `请管理员本人选择；若 ${timeoutSeconds} 秒内未选择，将自动按拒绝处理。`,
    Details: sanitize(lines.join('\n'), 4200),
    ApproveLabel: '批准这一次',
    RejectLabel: '拒绝',
    TimeoutLabel: '剩余时间：{0} 秒（超时自动拒绝）',
    TimeoutSeconds: timeoutSeconds,
    _meta: { sessionId, callId, toolName, reason: sanitize(reasonText, 500), operation: sanitize(opLines.join(' | '), 1000) },
  }
}

function showPopup(cfg, payload, signal) {
  return new Promise((resolve) => {
    const workDir = join(tmpdir(), 'dsh-approval')
    ensureDir(workDir)
    const key = `${process.pid}-${Date.now()}-${randomUUID()}`
    const requestFile = join(workDir, `${key}.request.json`)
    const resultFile = join(workDir, `${key}.result.json`)
    let settled = false
    let child = null
    let safety = null
    let stderr = ''

    const cleanup = () => {
      try { unlinkSync(requestFile) } catch {}
      try { unlinkSync(resultFile) } catch {}
      try { unlinkSync(resultFile + '.err') } catch {}
    }
    const finish = (result) => {
      if (settled) return
      settled = true
      if (safety) clearTimeout(safety)
      if (signal) signal.removeEventListener('abort', onAbort)
      try { if (child && child.exitCode === null) child.kill() } catch {}
      resolve(result)
    }
    const onAbort = () => finish({ outcome: 'cancelled', timedOut: false, error: 'request_aborted' })

    if (signal?.aborted) {
      finish({ outcome: 'cancelled', timedOut: false, error: 'request_aborted' })
      cleanup()
      return
    }
    try {
      writeFileSync(requestFile, JSON.stringify({
        WindowTitle: payload.WindowTitle, Title: payload.Title, Subtitle: payload.Subtitle,
        Details: payload.Details, ApproveLabel: payload.ApproveLabel, RejectLabel: payload.RejectLabel,
        TimeoutLabel: payload.TimeoutLabel, TimeoutSeconds: payload.TimeoutSeconds,
      }), 'utf8')
    } catch (error) {
      finish({ outcome: 'unavailable', timedOut: false, error: `write_request_failed: ${String(error)}` })
      cleanup()
      return
    }

    const args = [
      '-NoLogo', '-NoProfile', '-NonInteractive', '-STA', '-ExecutionPolicy', 'Bypass',
      '-File', cfg.popupScript, '-RequestFile', requestFile, '-ResultFile', resultFile,
    ]
    try {
      // windowsHide must stay false: SW_HIDE also hides the WinForms popup.
      // approval-popup.ps1 hides its own console after the form is shown.
      child = spawn(cfg.powershell, args, { windowsHide: false, stdio: ['ignore', 'ignore', 'pipe'] })
    } catch (error) {
      finish({ outcome: 'unavailable', timedOut: false, error: `spawn_failed: ${String(error)}` })
      cleanup()
      return
    }
    if (child.stderr) child.stderr.on('data', (chunk) => { if (stderr.length < 2000) stderr += String(chunk) })
    child.once('error', (error) => {
      finish({ outcome: 'unavailable', timedOut: false, error: `spawn_error: ${String(error)}` })
      cleanup()
    })
    child.once('exit', (code) => {
      if (settled) return
      let parsed = null
      try { parsed = JSON.parse(readFileSync(resultFile, 'utf8')) } catch {}
      if (parsed && parsed.decision === 'approved' && code === 0) {
        finish({ outcome: 'allowed-once', timedOut: false, error: '' })
      } else if (parsed && (parsed.decision === 'rejected' || parsed.decision === 'timeout')) {
        finish({ outcome: 'rejected', timedOut: parsed.decision === 'timeout' || parsed.timedOut === true, error: '' })
      } else {
        const errText = (parsed ? String(parsed.decision ?? '') : '').trim()
        finish({ outcome: 'unavailable', timedOut: false, error: `popup_failed(exit=${String(code)}${errText ? ',result=' + errText : ''}${stderr ? ',stderr=' + stderr.trim().slice(0, 500) : ''})` })
      }
      cleanup()
    })
    safety = setTimeout(() => {
      if (settled) return
      try { if (child) child.kill() } catch {}
      finish({ outcome: 'rejected', timedOut: true, error: 'host_timeout' })
      cleanup()
    }, Math.max(5000, cfg.timeoutMs + 5000))
    if (signal) signal.addEventListener('abort', onAbort, { once: true })
  })
}

export function apply(ctx, config = {}) {
  const cfg = { ...DEFAULTS, ...(config && typeof config === 'object' ? config : {}) }
  const calls = new Map()
  let queue = Promise.resolve()

  appendLog(cfg.logFile, { time: new Date().toISOString(), event: 'answerer_loaded', pid: process.pid, timeoutMs: cfg.timeoutMs })
  ctx.on('session/event', (session, event) => {
    if (!event || event.type !== 'tool/call') return
    const data = event.data || {}
    if (typeof data.callId !== 'string' || !data.callId) return
    calls.set(data.callId, { name: String(data.name || ''), arguments: typeof data.arguments === 'string' ? data.arguments : '' })
    if (calls.size > 250) {
      for (const key of calls.keys()) { calls.delete(key); if (calls.size <= 200) break }
    }
  })

  ctx.on('approval/request', (request) => {
    const run = queue.then(async () => {
      const started = Date.now()
      const toolInfo = request?.callId !== undefined ? calls.get(String(request.callId)) : undefined
      const payload = buildPopupRequest(cfg, request, toolInfo)
      const meta = payload._meta
      if (request?.signal?.aborted) {
        appendLog(cfg.logFile, { time: new Date().toISOString(), event: 'decision', sessionId: meta.sessionId, callId: meta.callId, toolName: meta.toolName, reason: meta.reason, operation: meta.operation, outcome: 'cancelled', timedOut: false, durationMs: Date.now() - started })
        return 'cancelled'
      }
      appendLog(cfg.logFile, { time: new Date().toISOString(), event: 'request', sessionId: meta.sessionId, callId: meta.callId, toolName: meta.toolName, reason: meta.reason, operation: meta.operation })
      const result = await showPopup(cfg, payload, request?.signal)
      const outcome = ['allowed-once', 'rejected', 'cancelled', 'unavailable'].includes(result.outcome) ? result.outcome : 'unavailable'
      appendLog(cfg.logFile, { time: new Date().toISOString(), event: 'decision', sessionId: meta.sessionId, callId: meta.callId, toolName: meta.toolName, reason: meta.reason, operation: meta.operation, outcome, timedOut: result.timedOut === true, durationMs: Date.now() - started, error: result.error || undefined })
      return outcome
    })
    queue = run.then(() => undefined, () => undefined)
    return run
  })
}
