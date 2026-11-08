# 让 Codex 走 Router

一条命令让 OpenAI 的 Codex（命令行版和桌面版）改用 Router（https://api.szcvip.com）上的模型。只支持 Mac 和 Linux。

## 安装

先装好 Codex（命令行版 `npm i -g @openai/codex`，或者装 Codex 桌面版），再到 [Router 令牌页](https://api.szcvip.com/console/token) 新建一个令牌，复制 Key，然后在终端运行：

```bash
curl -fsSL https://raw.githubusercontent.com/qurg/pilot-releases/main/codex-router/setup.sh | bash -s -- -k sk-你的令牌
```

装完新开一个终端直接用 `codex`；桌面版退出后重新打开。临时换模型：`codex -m kimi-k3`。

## 它做了什么

- 检查令牌能不能用。
- 选地址：能连上 Router 所在的局域网就用局域网（更快），否则用公网 `https://api.szcvip.com/v1`。
- 改 `~/.codex/config.toml`：设成走 Router，思考档位 `high`，带上模型元数据，关掉 Codex 内置网页搜索（Router 上的第三方模型不支持），记忆功能改用 deepseek-flash。
- 下载 `router-models.json`（Router 上各模型的上下文长度、能不能看图、思考档位）到 `~/.codex/`。
- 把令牌写进 `~/.zshrc`（用 bash 的写 `~/.bashrc`）的 `ROUTER_API_KEY`，再给桌面版也设一份。

改之前自动备份成 `config.toml.bak-时间`。可以重复运行，你在 Codex 里的其他设置（插件、MCP、项目信任等）都不动。

## 其他用法

把脚本下载下来再运行（`curl -fsSLO …/setup.sh && chmod +x setup.sh`），或者在 `| bash -s --` 后面接参数：

| 参数 | 作用 |
|---|---|
| `-k sk-…` | 令牌。不给就读 `ROUTER_API_KEY`，再没有就现场输入（不显示） |
| `-m deepseek-flash` | 设默认模型。不给就保留现在的；现在的不在 Router 上就用 deepseek-flash |
| `--public` / `--lan` | 强制用公网 / 局域网地址 |
| `status` | 看现在的配置 |
| `off` | 切回 ChatGPT 账号登录 |

## 可选的模型

deepseek-flash（默认，便宜）、deepseek-v4-pro、glm-5.3-flash、glm-5.3、kimi-k3（贵十几倍）、gemini-3.8-flash，以及 gpt-6.1-sol、gpt-6-astra（只有令牌所在分组开了这两个模型才能用）。实际能用哪些，以你令牌在 Router「模型广场」里看到的为准，脚本发现默认模型用不了会提醒。

## 常见问题

- **桌面版报「Missing environment variable: ROUTER_API_KEY」**：桌面版从程序坞打开时读不到 `.zshrc`，脚本给它单独设了一份，但重启电脑后会丢。再运行一次安装命令就好。
- **提示缺模型元数据**：Router 新加的模型还没写进 `router-models.json`。告诉管理员补上，再运行一次安装命令。
