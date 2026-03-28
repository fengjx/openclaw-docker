# OpenClaw Docker 一键安装

这个项目提供一个基于 Docker Compose 的 OpenClaw 一键安装方案，默认使用官方镜像、默认配置和本地 `./data` 持久化目录。首次安装不要求填写模型或 API Key，后续直接通过 Web 界面补充配置即可。

配置优先级固定为：默认值 < `.env` < 命令行参数。

默认会开启 `allowInsecureAuth=true`，这样本机通过普通 HTTP 打开控制台时更顺手；默认仍保留设备配对，不会直接跳过安全校验。

## 目录说明

- `./data/openclaw.json`: OpenClaw 主配置文件
- `./data/workspace/`: 工作区与相关产物
- `./data/`: 其他运行时状态与持久化数据

## 快速开始

```bash
chmod +x install.sh manage.sh
./install.sh help
./install.sh
```

如果你想在首次安装时直接指定访问端口，可以这样执行：

```bash
./install.sh --port 28089
./install.sh --port 28089 --bridge-port 28090
./install.sh --disable-device-auth
```

如果你想临时跳过浏览器首次设备配对，可以在安装时增加 `--disable-device-auth`，或者在 `.env` 中设置：

```bash
OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH=true
```

这属于降低安全性的 break-glass 模式，只建议在你完全信任的本机或内网环境中临时使用。

如果项目目录下存在 `.env`，安装脚本会自动读取；如果没有 `.env`，则直接使用默认值并忽略环境配置文件。

安装完成后：

- 本机访问: `http://localhost:18789/`
- 局域网访问: `http://<宿主机IP>:18789/`
- 获取带 token 的本机登录链接: `./manage.sh token`

## 常用命令

```bash
./manage.sh help
./manage.sh status
./manage.sh logs
./manage.sh up
./manage.sh down
./manage.sh restart
./manage.sh token
./manage.sh login-url
./manage.sh set-port 28089
./manage.sh set-port 28089 28090
./manage.sh set-login-mode default
./manage.sh set-login-mode skip-pairing
./manage.sh update 2026.3.23-2-slim
```

如果你想切换到其他官方镜像 tag，直接把目标 tag 传给 `update` 即可。更新只会替换镜像版本，不会删除 `./data` 中的配置和数据。

## 端口说明

- `port` / `OPENCLAW_GATEWAY_PORT`
  这是 OpenClaw 的主访问端口，也是你平时真正会用到的端口。
  浏览器打开的 Web 控制台、Gateway WebSocket、健康检查都走这个端口，默认值是 `18789`。

- `bridge-port` / `OPENCLAW_BRIDGE_PORT`
  这是旧版 TCP bridge 的预留端口，默认值是 `18790`。
  根据 OpenClaw 官方网络模型文档，当前版本的 legacy TCP bridge 已弃用，所以这个端口现在主要是兼容历史命名和预留扩展位。
  对大多数只通过浏览器使用 OpenClaw 的场景来说，这个端口可以保持默认，不需要修改。

- 实际怎么选
  如果你只是想改网页访问地址，例如从 `18789` 改成 `28089`，只改 `port` 就够了。
  只有你明确想保留一个单独的预留 bridge 端口时，才需要同时传第二个 `bridge-port`。

示例：

```bash
./install.sh --port 28089
./manage.sh set-port 28089
```

如果你确实想同时改两个端口：

```bash
./install.sh --port 28089 --bridge-port 28090
./manage.sh set-port 28089 28090
```

## 默认配置

- 镜像仓库: `ghcr.io/openclaw/openclaw`
- 默认镜像 tag: `2026.3.23-2-slim`
- 网关绑定模式: `lan`
- Gateway 主访问端口: `18789`
- Legacy Bridge 预留端口: `18790`
- 时区: `Asia/Shanghai`
- 持久化目录: `./data`
- 本机控制台认证: `allowInsecureAuth=true`
- 设备配对: 默认开启

## 环境变量

`.env` 是可选的。存在时会被加载，不存在时会直接忽略。你可以手动创建 `.env` 来覆盖默认值，例如：

```bash
OPENCLAW_GATEWAY_PORT=28089
OPENCLAW_BRIDGE_PORT=28090
OPENCLAW_IMAGE_TAG=2026.3.23-2-slim
OPENCLAW_DATA_DIR=./data
OPENCLAW_CONTROL_UI_ALLOW_INSECURE_AUTH=true
OPENCLAW_CONTROL_UI_DISABLE_DEVICE_AUTH=false
```

如需调整镜像版本、端口或数据目录，可直接修改 `.env` 后执行：

```bash
./manage.sh restart
```

如果只是修改访问端口，推荐直接使用：

```bash
./manage.sh set-port 28089
```

这会更新 `.env` 中的 `OPENCLAW_GATEWAY_PORT`，并自动重建 `openclaw-gateway` 容器使新端口生效。若同时需要修改 Bridge 端口，可以传第二个参数。

如果当前没有 `.env`，`set-port` 和 `update` 会按需创建该文件，仅写入需要持久化的配置项。

## 登录与配对

推荐直接执行：

```bash
./manage.sh token
```

它会直接输出：

- 当前 gateway token
- `http://127.0.0.1:<port>/#token=...` 形式的本机登录链接
- 当前是否启用了 `allowInsecureAuth`
- 当前是否启用了跳过设备配对

默认情况下：

- `127.0.0.1` 本机访问更顺畅
- 仍然保留设备首次配对
- 如果你明确想跳过配对，可使用 `./manage.sh set-login-mode skip-pairing`

脚本也会在安装或改端口时自动把 `allowedOrigins` 修正为你当前宿主机暴露的访问端口，所以自定义端口下本机登录也能正常工作。

## 版本更新

当前默认固定到已验证的官方 GHCR 镜像 tag `2026.3.23-2-slim`。后续升级建议使用：

```bash
./manage.sh update <新的镜像tag>
```

例如：

```bash
./manage.sh update 2026.3.23-2-slim
```

升级后原有 `./data` 目录会继续复用，因此通过 Web 界面修改过的配置不会丢失。
