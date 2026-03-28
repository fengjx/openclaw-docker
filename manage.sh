#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

ENV_FILE="$SCRIPT_DIR/.env"
DEFAULT_OPENCLAW_IMAGE_REPO="ghcr.io/openclaw/openclaw"
DEFAULT_OPENCLAW_IMAGE_TAG="2026.3.23-2-slim"
DEFAULT_OPENCLAW_GATEWAY_BIND="lan"
DEFAULT_OPENCLAW_GATEWAY_PORT="18789"
DEFAULT_OPENCLAW_BRIDGE_PORT="18790"
DEFAULT_OPENCLAW_DATA_DIR="./data"
DEFAULT_OPENCLAW_TZ="Asia/Shanghai"
DEFAULT_OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH="true"
DEFAULT_OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH="false"

log() {
  printf '[openclaw-manage] %s\n' "$*"
}

die() {
  printf '[openclaw-manage] 错误: %s\n' "$*" >&2
  exit 1
}

docker_compose() {
  docker compose "$@"
}

set_env_value() {
  local key="$1"
  local value="$2"
  local file="$3"
  local tmp_file
  local found=0

  mkdir -p "$(dirname "$file")"
  tmp_file="$(mktemp "${file}.tmp.XXXXXX")"

  if [ -f "$file" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      if [[ "$line" == "${key}="* ]]; then
        printf '%s=%s\n' "$key" "$value" >>"$tmp_file"
        found=1
      else
        printf '%s\n' "$line" >>"$tmp_file"
      fi
    done <"$file"
  fi

  if [ "$found" -eq 0 ]; then
    printf '%s=%s\n' "$key" "$value" >>"$tmp_file"
  fi

  mv "$tmp_file" "$file"
}

load_env_file_if_present() {
  if [ ! -f "$ENV_FILE" ]; then
    return
  fi

  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
}

apply_defaults() {
  OPENCLAW_IMAGE_REPO="${OPENCLAW_IMAGE_REPO:-$DEFAULT_OPENCLAW_IMAGE_REPO}"
  OPENCLAW_IMAGE_TAG="${OPENCLAW_IMAGE_TAG:-$DEFAULT_OPENCLAW_IMAGE_TAG}"
  OPENCLAW_GATEWAY_BIND="${OPENCLAW_GATEWAY_BIND:-$DEFAULT_OPENCLAW_GATEWAY_BIND}"
  OPENCLAW_GATEWAY_PORT="${OPENCLAW_GATEWAY_PORT:-$DEFAULT_OPENCLAW_GATEWAY_PORT}"
  OPENCLAW_BRIDGE_PORT="${OPENCLAW_BRIDGE_PORT:-$DEFAULT_OPENCLAW_BRIDGE_PORT}"
  OPENCLAW_DATA_DIR="${OPENCLAW_DATA_DIR:-$DEFAULT_OPENCLAW_DATA_DIR}"
  OPENCLAW_TZ="${OPENCLAW_TZ:-$DEFAULT_OPENCLAW_TZ}"
  OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH="${OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH:-$DEFAULT_OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH}"
  OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH="${OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH:-$DEFAULT_OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH}"
}

normalize_bool() {
  local value="${1:-}"
  local lower_value

  lower_value="$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')"

  case "$lower_value" in
    1|true|yes|on)
      printf 'true\n'
      ;;
    0|false|no|off|'')
      printf 'false\n'
      ;;
    *)
      die "布尔值只支持 true/false、1/0、yes/no、on/off"
      ;;
  esac
}

export_runtime_env() {
  export OPENCLAW_IMAGE_REPO
  export OPENCLAW_IMAGE_TAG
  export OPENCLAW_GATEWAY_BIND
  export OPENCLAW_GATEWAY_PORT
  export OPENCLAW_BRIDGE_PORT
  export OPENCLAW_DATA_DIR
  export OPENCLAW_TZ
  export OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH
  export OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH
  export OPENCLAW_GATEWAY_TOKEN="${OPENCLAW_GATEWAY_TOKEN:-}"
}

load_runtime_config() {
  load_env_file_if_present
  apply_defaults
  OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH="$(normalize_bool "${OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH}")"
  OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH="$(normalize_bool "${OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH}")"
  export_runtime_env
}

usage() {
  cat <<'EOF'
用法:
  ./manage.sh help
  ./manage.sh --help
  ./manage.sh up
  ./manage.sh down
  ./manage.sh restart
  ./manage.sh status
  ./manage.sh logs
  ./manage.sh token
  ./manage.sh login-url
  ./manage.sh set-port <访问端口> [Bridge端口]
  ./manage.sh set-login-mode <default|skip-pairing>
  ./manage.sh update <tag>

端口说明:
  set-port <访问端口> [Bridge端口]
    访问端口: Gateway 主端口，对外提供 Web 控制台、WebSocket、健康检查，默认 18789
    Bridge端口: 旧版 TCP bridge 预留端口，默认 18790；当前 OpenClaw 基本不用，通常不用改
    只需要网页登录时，执行 ./manage.sh set-port <新端口> 即可

配置优先级:
  默认值 < .env < 命令行参数
EOF
}

validate_port() {
  local name="$1"
  local value="$2"

  [[ "$value" =~ ^[0-9]+$ ]] || die "${name} 必须是数字端口"
  [ "$value" -ge 1 ] && [ "$value" -le 65535 ] || die "${name} 必须在 1-65535 之间"
}

ensure_docker() {
  command -v docker >/dev/null 2>&1 || die "缺少命令: docker"
  docker compose version >/dev/null 2>&1 || die "未检测到 docker compose v2"
}

config_file() {
  printf '%s/openclaw.json\n' "${OPENCLAW_DATA_DIR}"
}

sync_control_ui_config() {
  local config_path

  config_path="$(config_file)"
  [ -f "$config_path" ] || die "未找到 OpenClaw 配置文件: $config_path"
  command -v python3 >/dev/null 2>&1 || die "缺少命令: python3"

  OPENCLAW_CONFIG_FILE="$config_path" python3 - <<'PY'
import json
import os
from pathlib import Path

config_path = Path(os.environ["OPENCLAW_CONFIG_FILE"])
data = json.loads(config_path.read_text())

gateway = data.setdefault("gateway", {})
control_ui = gateway.setdefault("controlUi", {})
host_port = os.environ["OPENCLAW_GATEWAY_PORT"]
control_ui["allowedOrigins"] = [
    f"http://localhost:{host_port}",
    f"http://127.0.0.1:{host_port}",
]
control_ui["allowInsecureAuth"] = os.environ["OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH"] == "true"
control_ui["dangerouslyDisableDeviceAuth"] = os.environ["OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH"] == "true"

config_path.write_text(json.dumps(data, indent=2) + "\n")
PY
}

print_login_info() {
  local config_path

  load_runtime_config
  config_path="$(config_file)"
  [ -f "$config_path" ] || die "未找到 OpenClaw 配置文件: $config_path"
  command -v python3 >/dev/null 2>&1 || die "缺少命令: python3"

  OPENCLAW_CONFIG_FILE="$config_path" python3 - <<'PY'
import json
import os
from pathlib import Path

config_path = Path(os.environ["OPENCLAW_CONFIG_FILE"])
data = json.loads(config_path.read_text())
gateway = data.get("gateway", {})
auth = gateway.get("auth", {})
control_ui = gateway.get("controlUi", {})
token = auth.get("token", "")
port = os.environ["OPENCLAW_GATEWAY_PORT"]
allow_insecure = bool(control_ui.get("allowInsecureAuth", False))
disable_pairing = bool(control_ui.get("dangerouslyDisableDeviceAuth", False))

if not token:
    raise SystemExit("未在 openclaw.json 中找到 gateway.auth.token")

print(f"Token: {token}")
print(f"本机登录链接: http://127.0.0.1:{port}/#token={token}")
print(f"本机备用链接: http://localhost:{port}/#token={token}")
print(f"allowInsecureAuth: {str(allow_insecure).lower()}")
print(f"dangerouslyDisableDeviceAuth: {str(disable_pairing).lower()}")
PY
}

cmd_up() {
  load_runtime_config
  docker_compose up -d openclaw-gateway
}

cmd_down() {
  load_runtime_config
  docker_compose down
}

cmd_restart() {
  load_runtime_config
  docker_compose restart openclaw-gateway
}

cmd_status() {
  load_runtime_config
  docker_compose ps
}

cmd_logs() {
  load_runtime_config
  docker_compose logs -f openclaw-gateway
}

cmd_token() {
  print_login_info
}

cmd_login_url() {
  print_login_info
}

cmd_set_port() {
  local gateway_port="${1:-}"
  local bridge_port="${2:-}"

  [ -n "$gateway_port" ] || die "请提供访问端口，例如: ./manage.sh set-port 28089"
  validate_port "访问端口" "$gateway_port"

  load_runtime_config

  if [ -z "$bridge_port" ]; then
    bridge_port="${OPENCLAW_BRIDGE_PORT}"
  fi

  validate_port "Bridge端口" "$bridge_port"
  [ "$gateway_port" != "$bridge_port" ] || die "访问端口与 Bridge 端口不能相同"

  set_env_value "OPENCLAW_GATEWAY_PORT" "$gateway_port" "$ENV_FILE"
  set_env_value "OPENCLAW_BRIDGE_PORT" "$bridge_port" "$ENV_FILE"
  load_runtime_config
  sync_control_ui_config

  log "已更新访问端口为 ${OPENCLAW_GATEWAY_PORT}，Bridge 端口为 ${OPENCLAW_BRIDGE_PORT}"
  docker_compose up -d openclaw-gateway
}

cmd_set_login_mode() {
  local mode="${1:-}"

  case "$mode" in
    default|safe)
      set_env_value "OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH" "true" "$ENV_FILE"
      set_env_value "OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH" "false" "$ENV_FILE"
      ;;
    skip-pairing)
      set_env_value "OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH" "true" "$ENV_FILE"
      set_env_value "OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH" "true" "$ENV_FILE"
      ;;
    *)
      die "登录模式只支持 default 或 skip-pairing"
      ;;
  esac

  load_runtime_config
  sync_control_ui_config

  log "已应用登录模式: ${mode}"
  docker_compose up -d openclaw-gateway
}

cmd_update() {
  local new_tag="${1:-}"

  [ -n "$new_tag" ] || die "请提供目标镜像 tag，例如: ./manage.sh update 2026.3.23-2-slim"

  load_runtime_config
  set_env_value "OPENCLAW_IMAGE_TAG" "$new_tag" "$ENV_FILE"
  load_runtime_config

  log "已切换镜像版本到 ${OPENCLAW_IMAGE_REPO}:${OPENCLAW_IMAGE_TAG}"
  docker_compose pull openclaw-gateway openclaw-cli
  docker_compose up -d openclaw-gateway
}

main() {
  local command="${1:-}"

  ensure_docker

  case "$command" in
    up)
      cmd_up
      ;;
    down)
      cmd_down
      ;;
    restart)
      cmd_restart
      ;;
    status)
      cmd_status
      ;;
    logs)
      cmd_logs
      ;;
    token)
      cmd_token
      ;;
    login-url)
      cmd_login_url
      ;;
    set-port)
      shift || true
      cmd_set_port "${1:-}" "${2:-}"
      ;;
    set-login-mode)
      shift || true
      cmd_set_login_mode "${1:-}"
      ;;
    update)
      shift || true
      cmd_update "${1:-}"
      ;;
    ""|-h|--help|help)
      usage
      ;;
    *)
      usage
      die "不支持的命令: $command"
      ;;
  esac
}

main "$@"
