#!/bin/bash
# 让 Codex（命令行版 + 桌面版）走 Router 网关。可重复运行，改之前自动备份 config.toml。
# 一行安装：curl -fsSL https://raw.githubusercontent.com/qurg/pilot-releases/main/codex-router/setup.sh | bash -s -- -k sk-你的令牌
#
#   ./setup.sh                   开启 Router（令牌：-k 参数 > 环境变量 ROUTER_API_KEY > 现场输入）
#   ./setup.sh -k sk-xxx         指定令牌
#   ./setup.sh -m glm-5.3-flash  指定默认模型（不给就保留现在的，现在的不在 Router 上就用 deepseek-flash）
#   ./setup.sh --public          用公网地址 https://api.szcvip.com/v1（不在家里局域网时用）
#   ./setup.sh status            看现在的状态
#   ./setup.sh off               切回 ChatGPT 账号登录
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || pwd)"
RAW="https://raw.githubusercontent.com/qurg/pilot-releases/main/codex-router"
CODEX_HOME="${CODEX_HOME:-$HOME/.codex}"
CFG="$CODEX_HOME/config.toml"
LAN_URL="http://192.168.31.216:8400/v1"
PUBLIC_URL="https://api.szcvip.com/v1"
case "${SHELL:-}" in *bash) DEFAULT_RC="$HOME/.bashrc" ;; *) DEFAULT_RC="$HOME/.zshrc" ;; esac
RC="${ROUTER_RC:-$DEFAULT_RC}"

mode=on key="" model="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    on|off|status) mode=$1 ;;
    -k|--key) key="$2"; shift ;;
    -m|--model) model="$2"; shift ;;
    --public) url=$PUBLIC_URL ;;
    --lan) url=$LAN_URL ;;
    -h|--help) sed -n 2,11p "$0" 2>/dev/null || echo "用法见 https://github.com/qurg/pilot-releases/tree/main/codex-router"; exit 0 ;;
    *) echo "不认识的参数：$1（看 ./setup.sh -h）" >&2; exit 1 ;;
  esac
  shift
done

mkdir -p "$CODEX_HOME"
touch "$CFG"

if [ "$mode" = status ]; then
  grep -E '^(model_provider|model|model_reasoning_effort|base_url|model_catalog_json|web_search)\s*=' "$CFG" || echo "（没设 Router，走 Codex 默认的 ChatGPT 登录）"
  if [ -n "${ROUTER_API_KEY:-}" ]; then echo "ROUTER_API_KEY 已设（${ROUTER_API_KEY:0:6}…）"; else echo "当前 shell 没有 ROUTER_API_KEY"; fi
  exit 0
fi

cp "$CFG" "$CFG.bak-$(date +%Y%m%d-%H%M%S)"

if [ "$mode" = off ]; then
  python3 - "$CFG" off <<'PY'
import re, sys
path = sys.argv[1]
lines = open(path).read().split("\n")
out, section, skip = [], None, False
for line in lines:
    m = re.match(r"^\s*\[(.+)\]\s*$", line)
    if m:
        section = m.group(1).strip()
        skip = section == "model_providers.router"
    if skip:
        continue
    if section is None and re.match(r"^(model_provider|model_catalog_json)\s*=", line):
        continue
    if section is None and re.match(r"^model\s*=", line) and not re.search(r'"gpt-', line):
        continue
    if line.startswith("# codex-router"):
        continue
    # 记忆模型是给 Router 设的，ChatGPT 登录时用 Codex 默认值
    if section == "memories" and re.match(r"^(extract_model|consolidation_model)\s*=", line):
        continue
    out.append(line)
open(path, "w").write("\n".join(out))
PY
  echo "已切回 ChatGPT 登录（Router 配置已移除，备份在 $CFG.bak-*）。没登录过就运行：codex login"
  exit 0
fi

# ---- 开启 Router ----
[ -n "$key" ] || key="${ROUTER_API_KEY:-}"
if [ -z "$key" ]; then
  read -r -s -p "Router 令牌（sk-…）：" key </dev/tty; echo
fi
[ -n "$key" ] || { echo "没有令牌，退出" >&2; exit 1; }

# 地址：没指定就先试局域网，不通用公网
if [ -z "$url" ]; then
  if curl -s -m 3 -o /dev/null "$LAN_URL/models" -H "Authorization: Bearer $key"; then url=$LAN_URL; else url=$PUBLIC_URL; fi
fi

# 检查令牌
code=$(curl -s -m 10 -o /tmp/codex-router-models.$$ -w '%{http_code}' "$url/models" -H "Authorization: Bearer $key" || true)
if [ "$code" != 200 ]; then
  echo "令牌或地址不对：$url/models 返回 $code" >&2; rm -f /tmp/codex-router-models.$$; exit 1
fi
available=$(python3 -c "import json,sys;print(' '.join(m['id'] for m in json.load(open(sys.argv[1])).get('data',[])))" /tmp/codex-router-models.$$)
rm -f /tmp/codex-router-models.$$

if [ -f "$DIR/router-models.json" ]; then
  cp "$DIR/router-models.json" "$CODEX_HOME/router-models.json"
else
  curl -fsSL "$RAW/router-models.json" -o "$CODEX_HOME/router-models.json.tmp" && mv "$CODEX_HOME/router-models.json.tmp" "$CODEX_HOME/router-models.json"
fi

python3 - "$CFG" "$url" "$model" "$available" <<'PY'
import json, re, sys
path, url, want, available = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4].split()
import os
home_dir = path.rsplit("/", 1)[0]
catalog = [m["slug"] for m in json.load(open(home_dir + "/router-models.json"))["models"]]
catalog_path = "~/.codex/router-models.json" if os.path.realpath(home_dir) == os.path.realpath(os.path.expanduser("~/.codex")) else home_dir + "/router-models.json"
text = open(path).read()
lines = text.split("\n")

current = None
for line in lines:
    if re.match(r"^\s*\[", line):
        break
    m = re.match(r'^model\s*=\s*"([^"]+)"', line)
    if m:
        current = m.group(1)
model = want or (current if current in catalog else "deepseek-flash")
if model not in catalog:
    print(f"提醒：{model} 不在 router-models.json 里，Codex 会提示缺模型元数据")
if available and model not in available:
    print(f"提醒：这把令牌在 Router 上看不到 {model}（能用的：{' '.join(available)}）")

managed_top = ("model_provider", "model", "model_reasoning_effort", "model_catalog_json", "web_search")
top, rest, section, skip = [], [], None, False
for line in lines:
    m = re.match(r"^\s*\[(.+)\]\s*$", line)
    if m:
        section = m.group(1).strip()
        skip = section == "model_providers.router"
    if skip or line.startswith("# codex-router"):
        continue
    if section is None:
        if re.match(r"^(%s)\s*=" % "|".join(managed_top), line):
            continue
        top.append(line)
    else:
        rest.append(line)

while top and top[-1].strip() == "":
    top.pop()
block = [
    "# codex-router：以下几行由 codex-router/setup.sh（github.com/qurg/pilot-releases）管理",
    'model_provider = "router"',
    f'model = "{model}"',
    "# codex-router：high 是 Router 上 8 个模型都支持的思考档位（GLM 不支持 medium）",
    'model_reasoning_effort = "high"',
    f'model_catalog_json = "{catalog_path}"',
    "# codex-router：Gemini 等第三方接口不认 Codex 内置网页搜索",
    'web_search = "disabled"',
]
provider = [
    "",
    "[model_providers.router]",
    'name = "Router"',
    f'base_url = "{url}"',
    'env_key = "ROUTER_API_KEY"',
    'wire_api = "responses"',
]

# 记忆功能默认用 gpt-5.6-luna/terra，Router 上没有，会反复报 model_not_found
body = "\n".join(rest)
if re.search(r"^\[memories\]\s*$", body, re.M):
    body = re.sub(r"^(extract_model|consolidation_model)\s*=.*\n?", "", body, flags=re.M)
    body = re.sub(r"^\[memories\]\s*$", '[memories]\nextract_model = "deepseek-flash"\nconsolidation_model = "deepseek-flash"', body, count=1, flags=re.M)
else:
    body += '\n\n[memories]\nextract_model = "deepseek-flash"\nconsolidation_model = "deepseek-flash"\n'

out = "\n".join(top + ([""] if top else []) + block + provider) + "\n" + ("\n" if not body.startswith("\n") else "") + body
out = re.sub(r"\n{3,}", "\n\n", out)
open(path, "w").write(out)
print(f"Codex 已改走 Router：{url}，默认模型 {model}")
PY

# 令牌写进 shell 配置（命令行版用）
touch "$RC"
python3 - "$RC" "$key" <<'PY'
import re, sys
path, key = sys.argv[1], sys.argv[2]
s = open(path).read()
line = f'export ROUTER_API_KEY="{key}"  # Codex 走 Router 用的令牌（codex-router/setup.sh 写入）'
if re.search(r"^export ROUTER_API_KEY=.*$", s, re.M):
    s = re.sub(r"^export ROUTER_API_KEY=.*$", lambda _: line, s, count=1, flags=re.M)
else:
    s = s.rstrip("\n") + "\n\n" + line + "\n"
open(path, "w").write(s)
PY
# 桌面版从程序坞打开时读不到 .zshrc，给图形界面也设一份（重启电脑后再跑一次本脚本，或从终端 open 桌面版）
launchctl setenv ROUTER_API_KEY "$key" 2>/dev/null || true

echo "令牌已写进 $RC。新开的终端直接用 codex；当前终端先运行：source $RC"
echo "桌面版：退出后重新打开即可。"
