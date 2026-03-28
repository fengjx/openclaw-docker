#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

ENV_FILE="$SCRIPT_DIR/.env"
CUSTOM_GATEWAY_PORT=""
CUSTOM_BRIDGE_PORT=""
CUSTOM_ALLOW_INSECURE_AUTH=""
CUSTOM_DISABLE_DEVICE_AUTH=""
DEFAULT_OPENCLAW_IMAGE_REPO="ghcr.io/openclaw/openclaw"
DEFAULT_OPENCLAW_IMAGE_TAG="2026.3.24-slim"
DEFAULT_OPENCLAW_GATEWAY_BIND="lan"
DEFAULT_OPENCLAW_GATEWAY_PORT="18789"
DEFAULT_OPENCLAW_BRIDGE_PORT="18790"
DEFAULT_OPENCLAW_DATA_DIR="./data"
DEFAULT_OPENCLAW_TZ="Asia/Shanghai"
DEFAULT_OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH="true"
DEFAULT_OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH="false"

log() {
  printf '[openclaw-install] %s\n' "$*"
}

die() {
  printf '[openclaw-install] 错误: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "缺少命令: $1"
}

usage() {
  cat <<'EOF'
用法:
  ./install.sh help
  ./install.sh --help
  ./install.sh
  ./install.sh --port <访问端口>
  ./install.sh --port <访问端口> --bridge-port <Bridge端口>
  ./install.sh --allow-insecure-auth
  ./install.sh --disable-device-auth

端口说明:
  --port         Gateway 主端口，对外提供 Web 控制台、WebSocket、健康检查，默认 18789
  --bridge-port  旧版 TCP bridge 预留端口，默认 18790；当前 OpenClaw 基本不用，通常保持默认即可
                 如果你只是通过浏览器访问 OpenClaw，只需要修改 --port

配置优先级:
  默认值 < .env < 命令行参数
EOF
}

docker_compose() {
  docker compose "$@"
}

validate_port() {
  local name="$1"
  local value="$2"

  [[ "$value" =~ ^[0-9]+$ ]] || die "${name} 必须是数字端口"
  [ "$value" -ge 1 ] && [ "$value" -le 65535 ] || die "${name} 必须在 1-65535 之间"
}

validate_ports() {
  validate_port "OPENCLAW_GATEWAY_PORT" "${OPENCLAW_GATEWAY_PORT}"
  validate_port "OPENCLAW_BRIDGE_PORT" "${OPENCLAW_BRIDGE_PORT}"

  if [ "${OPENCLAW_GATEWAY_PORT}" = "${OPENCLAW_BRIDGE_PORT}" ]; then
    die "OPENCLAW_GATEWAY_PORT 与 OPENCLAW_BRIDGE_PORT 不能相同"
  fi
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

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --port)
        [ "$#" -ge 2 ] || die "--port 需要一个端口值"
        CUSTOM_GATEWAY_PORT="$2"
        shift 2
        ;;
      --bridge-port)
        [ "$#" -ge 2 ] || die "--bridge-port 需要一个端口值"
        CUSTOM_BRIDGE_PORT="$2"
        shift 2
        ;;
      --allow-insecure-auth)
        CUSTOM_ALLOW_INSECURE_AUTH="true"
        shift
        ;;
      --disable-device-auth|--skip-device-pairing)
        CUSTOM_DISABLE_DEVICE_AUTH="true"
        shift
        ;;
      -h|--help|help)
        usage
        exit 0
        ;;
      *)
        usage
        die "不支持的参数: $1"
        ;;
    esac
  done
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

apply_cli_overrides() {
  if [ -n "$CUSTOM_GATEWAY_PORT" ]; then
    validate_port "--port" "$CUSTOM_GATEWAY_PORT"
    OPENCLAW_GATEWAY_PORT="$CUSTOM_GATEWAY_PORT"
  fi

  if [ -n "$CUSTOM_BRIDGE_PORT" ]; then
    validate_port "--bridge-port" "$CUSTOM_BRIDGE_PORT"
    OPENCLAW_BRIDGE_PORT="$CUSTOM_BRIDGE_PORT"
  fi

  if [ -n "$CUSTOM_ALLOW_INSECURE_AUTH" ]; then
    OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH="$CUSTOM_ALLOW_INSECURE_AUTH"
  fi

  if [ -n "$CUSTOM_DISABLE_DEVICE_AUTH" ]; then
    OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH="$CUSTOM_DISABLE_DEVICE_AUTH"
  fi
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
  apply_cli_overrides
  validate_ports
  OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH="$(normalize_bool "${OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH}")"
  OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH="$(normalize_bool "${OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH}")"
  export_runtime_env
}

ensure_data_dirs() {
  mkdir -p "${OPENCLAW_DATA_DIR}"
  mkdir -p "${OPENCLAW_DATA_DIR}/workspace"
}

init_openclaw_config() {
  if [ -f "${OPENCLAW_DATA_DIR}/openclaw.json" ]; then
    log "检测到已有配置，跳过初始化"
    return
  fi

  if [ -z "${OPENCLAW_GATEWAY_TOKEN:-}" ]; then
    OPENCLAW_GATEWAY_TOKEN="$(openssl rand -hex 32)"
    export OPENCLAW_GATEWAY_TOKEN
    log "未检测到 OPENCLAW_GATEWAY_TOKEN，已生成随机 token 并直接写入 OpenClaw 配置"
  else
    log "检测到 OPENCLAW_GATEWAY_TOKEN 配置，初始化时将直接写入 OpenClaw 配置"
  fi

  log "正在执行 OpenClaw 首次非交互初始化"
  docker_compose run --rm --entrypoint node openclaw-gateway \
    dist/index.js onboard \
    --non-interactive \
    --mode local \
    --flow manual \
    --auth-choice skip \
    --workspace /home/node/.openclaw/workspace \
    --gateway-bind "${OPENCLAW_GATEWAY_BIND}" \
    --gateway-port 18789 \
    --gateway-auth token \
    --gateway-token "${OPENCLAW_GATEWAY_TOKEN}" \
    --tailscale off \
    --no-install-daemon \
    --skip-channels \
    --skip-skills \
    --skip-health \
    --skip-ui \
    --accept-risk
}

sync_control_ui_config() {
  local config_file="${OPENCLAW_DATA_DIR}/openclaw.json"

  [ -f "$config_file" ] || die "未找到 OpenClaw 配置文件: $config_file"

  OPENCLAW_CONFIG_FILE="$config_file" python3 - <<'PY'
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

  if [ "${OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH}" = "true" ]; then
    log "已启用跳过设备配对模式，仅建议在可信本机或内网环境临时使用"
  fi
}

wait_for_gateway() {
  local container_id=""
  local status=""
  local attempts=0
  local max_attempts=60

  log "等待网关健康检查通过"

  while [ "$attempts" -lt "$max_attempts" ]; do
    container_id="$(docker_compose ps -q openclaw-gateway)"

    if [ -n "$container_id" ]; then
      status="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$container_id" 2>/dev/null || true)"

      case "$status" in
        healthy|running)
          return 0
          ;;
        exited|dead)
          docker_compose logs --tail=100 openclaw-gateway || true
          die "openclaw-gateway 启动失败"
          ;;
      esac
    fi

    attempts=$((attempts + 1))
    sleep 2
  done

  docker_compose logs --tail=100 openclaw-gateway || true
  die "等待 openclaw-gateway 就绪超时"
}

print_next_steps() {
  printf '\n'
  log "安装完成"
  printf '访问地址: http://localhost:%s/\n' "${OPENCLAW_GATEWAY_PORT}"
  printf '本机登录链接命令: ./manage.sh token\n'
  printf '局域网访问: http://<宿主机IP>:%s/\n' "${OPENCLAW_GATEWAY_PORT}"
  printf '当前镜像: %s:%s\n' "${OPENCLAW_IMAGE_REPO}" "${OPENCLAW_IMAGE_TAG}"
  printf '配置目录: %s\n' "${OPENCLAW_DATA_DIR}"
  printf 'allowInsecureAuth: %s\n' "${OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH}"
  printf 'dangerouslyDisableDeviceAuth: %s\n' "${OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH}"
  if [ -f "$ENV_FILE" ]; then
    printf '已加载配置文件: %s\n' "$ENV_FILE"
  else
    printf '未检测到 .env，当前使用脚本默认值和命令行参数\n'
  fi
  printf '查看状态: ./manage.sh status\n'
}

main() {
  parse_args "$@"

  require_cmd docker
  require_cmd openssl
  require_cmd python3

  docker compose version >/dev/null 2>&1 || die "未检测到 docker compose v2"

  load_runtime_config
  ensure_data_dirs

  log "拉取 OpenClaw 镜像"
  docker_compose pull openclaw-gateway openclaw-cli

  init_openclaw_config
  sync_control_ui_config

  log "启动 OpenClaw Gateway"
  docker_compose up -d openclaw-gateway

  wait_for_gateway
  print_next_steps
}

main "$@"
