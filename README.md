# ai-kit

一套**开箱即用**的 AI 配置：规则、记忆、技能只维护一份，被 DeepSeek Harness / Codex 等 harness 通过软链共用。

不含任何密钥、个人路径、账号信息。`memory/` 下是模板，装完填自己的。

```bash
git clone https://github.com/chelseachen007/ai-kit.git
cd ai-kit
./install.sh          # macOS / Linux
```
```powershell
git clone https://github.com/chelseachen007/ai-kit.git
cd ai-kit
powershell -ExecutionPolicy Bypass -File .\install.ps1   # Windows
```

装完新开一个会话，规则和技能就生效了。

---

## 为什么要有这个

换一次 harness、换一台机器，常见的结果是：

- 规则散在 `CLAUDE.md`、`AGENTS.md`、某个聊天窗口里，改一处漏三处
- 技能被复制成好几份副本，谁是最新的说不清
- 记忆写在平台私有目录里，换平台等于从零开始
- 同一套要求，每次都要重新跟模型解释一遍

这个仓库把这三层收成**单一源**，各平台只放软链接：

| 层 | 唯一源 | 各平台怎么读 |
|---|---|---|
| 规则 | `~/ai/rules/global.md` | 软链到 `~/.dsh/AGENTS.md`（DSH）、`~/.codex/AGENTS.md`（Codex） |
| 记忆 | `~/ai/memory/` | `USER.md` / `SOUL.md` / `MEMORY.md` / `daily/`；DSH 读合并文件 `memory/AGENTS.md` → 软链到 `~/.agents/AGENTS.md` |
| 技能 | `~/ai/skills/` | 每个技能一个目录 + `SKILL.md`；`~/.dsh/skills`、`~/.agents/skills`、`~/.codex/skills` 都指向它 |

改规则只改 `rules/global.md`，加技能只往 `skills/` 里放，其他位置全是链接。

## 目录

```
ai-kit/
├── rules/global.md          全局规则（唯一源）
├── memory/                  记忆（模板）
│   ├── IDENTITY.md          助手是谁
│   ├── USER.md              我是谁、怎么跟我合作
│   ├── SOUL.md              人格与边界
│   ├── MEMORY.md            长期记忆 / 工作区索引
│   ├── 待确认.md            AI 推测、待本人拍板
│   └── daily/               当天日志
├── skills/                  技能（每个目录一个 SKILL.md）
├── agents/subagents/        子 agent 定义（审阅、规划、排错等）
├── scripts/                 lib_ai_root / build-memory-agents
├── sync.sh / sync.ps1       链路体检与修复
└── install.sh / install.ps1 安装
```

## 装完做三件事

1. **填 `memory/USER.md`** —— 我是谁、怎么跟我合作。模板里的 `<...>` 换成自己的，不适用的整段删掉。
2. **填 `memory/SOUL.md`** —— 助手的人格与边界，决定它什么时候直接干、什么时候停下来问。
3. **跑一次体检**：
   ```bash
   ~/ai/sync.sh          # 加 --fix 自动修复
   ```
   ```powershell
   powershell -ExecutionPolicy Bypass -File ~\ai\sync.ps1   # 加 -Fix 自动修复
   ```

之后每次改完规则或记忆，跑一次 `sync`（它会把 `memory/AGENTS.md` 重新合并生成）。

## 平台怎么接

| 平台 | 接法 |
|---|---|
| **DeepSeek Harness** | `~/.dsh/AGENTS.md`（规则）→ `~/.agents/AGENTS.md`（记忆）→ 项目每层 `AGENTS.md`；技能扫 `~/.dsh/skills`、`~/.agents/skills` |
| **Codex** | `~/.codex/AGENTS.md` + `~/.codex/skills/<name>`；`.system` 保留 App 自己托管，不覆盖 |
| **其它** | 认 `AGENTS.md` 的直接软链 rules；认 Agent Skills 标准的把 `~/.agents/skills` 指过去即可 |

Windows 上建软链需要管理员权限或开发者模式。没有的话 `install.ps1` 会自动降级：目录用 junction、文件用复制，并在输出里标 `[JUNC]` / `[COPY]`——复制模式下改规则后要重跑一次 sync。

## 自带技能

**编码与工程**
`tdd-workflow` · `pytest` · `vitest` · `java-coding-standards` · `vue-best-practices` · `api-design-principles` · `commit` · `domain-modeling` · `mcp-builder` · `multi-agent-parallel-dev`

**设计与前端**
`design` · `design-system` · `ui-styling` · `ui-ux-pro-max` · `banner-design` · `brand` · `card-caster` · `pixel-replicate`

**文档与知识**
`docx` · `pptx` · `knap` · `obsidian-bases` · `ob-vault-overview`

**写作与研究**
`article-extractor` · `baoyu-translate` · `brainstorm` · `grilling` · `hv-analysis` · `sigma` · `travel-planner` · `last30days`

**技能与运维**
`skill-creator` · `yao-meta-skill` · `find-skills` · `storage-analyzer`

技能都遵循 Agent Skills 标准（目录 + `SKILL.md`，YAML frontmatter 里写 `name` / `description`），放进来就能被支持该标准的 harness 发现。

## 常用命令

| 目的 | 命令 |
|---|---|
| 体检（有问题退出码 1） | `~/ai/sync.sh` / `~\ai\sync.ps1` |
| 自动修复 | 加 `--fix` / `-Fix` |
| 重新合并记忆 | `scripts/build-memory-agents.sh` / `.ps1` |
| 换安装位置 | `AI_TARGET=D:\ai ./install.sh` / `-Target D:\ai` |

修复前会把被覆盖的文件备份到 `~/ai/.backup/links-fix-<时间戳>/`。

## 加东西

- **加规则**：直接改 `rules/global.md`。规则只写「现在是什么」和「为什么」，变更历史交给 git。
- **加技能**：`skills/<name>/SKILL.md`，frontmatter 至少写 `name` 和 `description`（description 写清触发场景）。**不要**往 `~/.codex/skills` 里新建目录——那是链接进来的入口。
- **加子 agent**：`agents/subagents/<name>.md`。
- **加项目**：长期项目给自己的工作区 + git + `README.md`/`AGENTS.md`，并登记到 `memory/MEMORY.md` 的工作区索引。

## 隐私

- 仓库里**没有**密钥、token、手机号、邮箱、内网地址、个人绝对路径。
- `memory/` 下全是模板，占位符是 `<...>`；`memory/AGENTS.md` 是生成物，已在 `.gitignore` 里。
- 密钥不进这个仓库：单条凭据放系统凭据库（macOS 钥匙串 / Windows `cmdkey`），结构化密钥放 `~/.config/<tool>/`（0600），`~/ai` 下只放软链。

## License

MIT
