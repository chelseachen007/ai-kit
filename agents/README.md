# ~/ai/agents — 五类 agent 配置的单一源

这里是 Hooks / 环境变量 / 子代理 / 斜杠命令 / 规则 的唯一源。magpie 的 Library 界面
（magpie 应用里的 Library 标签，或 `magpie web`）是**可视化编辑器**，`~/ai` 是**权威副本**。

工作流（direction A：以 ~/ai 为准 → 注入各 agent）：

```
   ~/ai/agents/<type>/          编辑这里（或让 AI 改这里）
        │  magpie-agents apply
        ▼
   写进 magpie 的 library.json  ── magpie 再写进每个 agent 的原生文件
        │
        ▼
   ~/.claude/…  ~/.codex/…  …      各 agent 实际读取的位置
```

反向也能拉：`magpie-agents capture` 把 magpie 里当前的配置**导出回 ~/ai**（适合先在
magpie UI 里改、再固化到 ~/ai）。

## 目录结构

| 目录 | 每项一个文件 | 格式 | 对应 magpie 标签 |
|---|---|---|---|
| `hooks/` | `<name>.json` | JSON | Hooks |
| `env/` | `<name>.json` | JSON | 环境变量 |
| `subagents/` | `<name>.md` | Markdown（front matter + 正文=prompt） | 子代理 |
| `commands/` | `<name>.md` | Markdown（front matter + 正文=prompt） | 斜杠命令 |
| `rules/` | `<name>.md` | Markdown（front matter + 正文=规则正文） | 规则 |

`name` 只能包含字母、数字、`-`、`_`（magpie 的硬约束）。文件名（去掉扩展名）即 name。

### 字段

- **hook**：`name, description, event, matcher, command, timeout, agents`
  - `event` 只能是：`turn-end` / `after-tool` / `before-tool` / `prompt` / `session-start`
- **env**：`name, value`（或用 `keychain` 引用），`agents`
  - `keychain: "service/account"` 时，`apply` 会从 macOS 钥匙串取真实值再写入，**不落明文**。
- **subagent**：front matter `name, description, model?, effort?, skills?, mcp?, sandbox_mode?, agents`；正文 = prompt
- **command**：front matter `name, description, args?, agents`；正文 = prompt
- **rule**：front matter `name, paths?, agents`；正文 = 规则正文
- `agents`：要把这一项注入哪些 agent（数组）。留空 `[]` = 只在 magpie 里可见可编辑，**暂不写进任何 agent**。

## 命令

```bash
~/ai/scripts/magpie-agents.sh status     # 只读：~/ai 与 magpie 的差异
~/ai/scripts/magpie-agents.sh apply      # 把 ~/ai 推进 magpie，并注入各 agent（按每项 agents）
~/ai/scripts/magpie-agents.sh apply --prune   # 额外删除 magpie 里有、~/ai 里没有的项
~/ai/scripts/magpie-agents.sh capture    # 把 magpie 当前配置导出回 ~/ai
```

`apply` 前会自动备份 `library.json` 到 `~/ai/agents/.backups/`。注入只写每项 `agents`
里列出的 agent，且只针对该 agent 支持的类型（magpie 自身有支持矩阵）。

## 支持矩阵（来自 magpie，2026-11-26）

| 类型 | 可注入的 agent |
|---|---|
| 环境变量 | claude（settings.json）、codex（config.toml） |
| 子代理 | claude / codex / gemini / cursor / copilot（各有 agents 目录） |
| 斜杠命令 | claude（.claude/commands）、gemini（.gemini/commands） |
| 规则 | claude（.claude/rules） |
| Hooks | claude 等（各自 settings 的 hooks） |

## 同步机制

`magpie-agents` 通过 magpie 的本地 HTTP API（`magpie web` 提供）读写 Library；API key 存在
`~/.config/magpie_agents/.magpie_key`（600，localhost 专用；`~/ai/agents/.magpie_key` 是指向它的软链，不进档案备份）。若 web 没在跑，脚本会自动用这把固定 key 起一个。

## 密钥类环境变量（不进 magpie）

`ANTHROPIC_AUTH_TOKEN` 这类真密钥**不写入 library.json、不同步、不注入明文**。它只存两处：
macOS keychain（`security find-generic-password -s ai-agents -a ANTHROPIC_AUTH_TOKEN -w`）
和 `~/ai/agents/env/ANTHROPIC_AUTH_TOKEN.json` 里的 keychain 引用（字段 `keychain`）。
`apply` 会跳过它（status 里显示「🔒 本地密钥」）。

## 现状（2026-11-26）

| 类型 | ~/ai | magpie | 注入 agent | 说明 |
|---|---|---|---|---|
| 环境变量 | 10（含 1 个本地密钥） | 9 | 暂无 | 非密钥 9 个已入库；密钥 1 个不同步 |
| 子代理 | 32 | 32 | 无（仅目录） | 源自 ~/.codex/agents/*.toml；agents=[] 避免与 codex 原生 toml 重复 |
| 规则 / Hooks / 斜杠命令 | 0 | 0 | — | 原来没有存量，管线已搭好，新增文件后 `apply` 即可 |

- 工具专用 web 实例：`http://127.0.0.1:3577`（key 在 `~/.config/magpie_agents/.magpie_key`）。可视化查看/编辑直接用 magpie 应用里的 Library 标签即可，改完在终端跑 `capture` 拉回 ~/ai。
- magpie 桌面 app 的网关在 `127.0.0.1:3425`（只服务 /v1/*，不含 Library API）。
