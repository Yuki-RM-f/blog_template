#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

SERVICE_NAME="${SERVICE_NAME:-personal-site}"
APP_DIR="${APP_DIR:-/var/www/personal-site}"
APP_USER="${APP_USER:-www-data}"
APP_GROUP="${APP_GROUP:-$APP_USER}"
SERVER_NAME="${SERVER_NAME:-your-domain.example}"
APP_PORT="${APP_PORT:-5000}"
VENV_DIR="${VENV_DIR:-$APP_DIR/.venv}"
ENV_FILE="${ENV_FILE:-$APP_DIR/deploy/ecs/personal-site.env}"
SYSTEMD_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
NGINX_SITE_FILE="/etc/nginx/sites-available/${SERVICE_NAME}"
NGINX_CONF_D_FILE="/etc/nginx/conf.d/${SERVICE_NAME}.conf"

log() {
    printf '[personal-site-ecs] %s\n' "$*"
}

die() {
    printf '[personal-site-ecs] ERROR: %s\n' "$*" >&2
    exit 1
}

require_root() {
    if [[ "${EUID}" -ne 0 ]]; then
        die "请用 sudo 运行脚本。"
    fi
}

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

get_env_value() {
    local key="$1"
    local env_file="$2"
    local line

    line="$(grep -E "^${key}=" "$env_file" | tail -n 1 || true)"
    if [[ -z "$line" ]]; then
        return 0
    fi

    printf '%s' "${line#*=}"
}

prompt_for_secret() {
    local key="$1"
    local prompt_value

    if [[ ! -t 0 ]]; then
        die "缺少 ${key}，且当前不是交互式终端。请先导出 ${key} 或提前写入环境变量文件。"
    fi

    printf '[personal-site-ecs] 请输入 %s: ' "$key" >&2
    read -r -s prompt_value
    printf '\n' >&2

    if [[ -z "$prompt_value" ]]; then
        die "${key} 不能为空。"
    fi

    printf -v "$key" '%s' "$prompt_value"
    export "$key"
}

ensure_secret_value() {
    local key="$1"
    local placeholder="$2"
    local env_file="$3"
    local current_value

    if [[ -n "${!key:-}" ]]; then
        return
    fi

    current_value="$(get_env_value "$key" "$env_file")"
    if [[ -n "$current_value" ]] && [[ "$current_value" != "$placeholder" ]]; then
        return
    fi

    prompt_for_secret "$key"
}

validate_required_value() {
    local key="$1"
    local placeholder="$2"
    local env_file="$3"
    local current_value

    current_value="$(get_env_value "$key" "$env_file")"
    if [[ -z "$current_value" ]] || [[ "$current_value" == "$placeholder" ]]; then
        die "$env_file 里的 ${key} 仍未配置。请先编辑它，或在执行脚本前导出 ${key}。"
    fi
}

detect_package_manager() {
    if command_exists apt-get; then
        echo apt
        return
    fi

    if command_exists dnf; then
        echo dnf
        return
    fi

    if command_exists yum; then
        echo yum
        return
    fi

    die "未识别到 apt-get、dnf 或 yum，无法自动安装依赖。"
}

ensure_app_user() {
    if getent group "$APP_GROUP" >/dev/null 2>&1; then
        :
    else
        log "创建运行组: $APP_GROUP"
        groupadd --system "$APP_GROUP"
    fi

    if id "$APP_USER" >/dev/null 2>&1; then
        :
    else
        log "创建运行用户: $APP_USER"
        useradd --system --gid "$APP_GROUP" --home-dir "$APP_DIR" --shell /usr/sbin/nologin "$APP_USER"
    fi
}

sync_repo_to_app_dir() {
    mkdir -p "$APP_DIR"

    if [[ "$REPO_ROOT" != "$APP_DIR" ]]; then
        log "同步仓库到 $APP_DIR"
        if command_exists rsync; then
            rsync -a --delete \
                --exclude '.git/' \
                --exclude '.venv/' \
                --exclude 'server/.runtime/' \
                --exclude 'deploy/ecs/personal-site.env' \
                "$REPO_ROOT/" "$APP_DIR/"
        else
            cp -a "$REPO_ROOT/." "$APP_DIR/"
            rm -rf "$APP_DIR/.git" "$APP_DIR/.venv" "$APP_DIR/server/.runtime"
        fi
    fi

    chown -R "$APP_USER:$APP_GROUP" "$APP_DIR"
}

ensure_env_file() {
    local template_file
    template_file="$APP_DIR/deploy/ecs/personal-site.env.example"

    [[ -f "$template_file" ]] || die "未找到环境变量模板: $template_file"

    if [[ ! -f "$ENV_FILE" ]]; then
        log "创建环境变量文件: $ENV_FILE"
        cp "$template_file" "$ENV_FILE"
    fi

    ensure_secret_value "ANTHROPIC_API_KEY" "your_minimax_api_key" "$ENV_FILE"

    if [[ -n "${ANTHROPIC_BASE_URL:-}" ]]; then
        if grep -q '^ANTHROPIC_BASE_URL=' "$ENV_FILE"; then
            sed -i "s|^ANTHROPIC_BASE_URL=.*|ANTHROPIC_BASE_URL=${ANTHROPIC_BASE_URL}|" "$ENV_FILE"
        else
            printf 'ANTHROPIC_BASE_URL=%s\n' "$ANTHROPIC_BASE_URL" >> "$ENV_FILE"
        fi
    fi

    if [[ -n "${ANTHROPIC_API_KEY:-}" ]]; then
        if grep -q '^ANTHROPIC_API_KEY=' "$ENV_FILE"; then
            sed -i "s|^ANTHROPIC_API_KEY=.*|ANTHROPIC_API_KEY=${ANTHROPIC_API_KEY}|" "$ENV_FILE"
        else
            printf 'ANTHROPIC_API_KEY=%s\n' "$ANTHROPIC_API_KEY" >> "$ENV_FILE"
        fi
    fi

    if grep -q '^PORT=' "$ENV_FILE"; then
        sed -i "s|^PORT=.*|PORT=${APP_PORT}|" "$ENV_FILE"
    else
        printf 'PORT=%s\n' "$APP_PORT" >> "$ENV_FILE"
    fi

    chmod 600 "$ENV_FILE"
    chown "$APP_USER:$APP_GROUP" "$ENV_FILE"

    validate_required_value "ANTHROPIC_API_KEY" "your_minimax_api_key" "$ENV_FILE"
}

write_systemd_unit() {
    log "生成 systemd 服务文件: $SYSTEMD_FILE"
    cat > "$SYSTEMD_FILE" <<EOF
[Unit]
Description=Personal Site Flask service
After=network.target

[Service]
Type=simple
User=$APP_USER
Group=$APP_GROUP
WorkingDirectory=$APP_DIR
EnvironmentFile=$ENV_FILE
ExecStart=$VENV_DIR/bin/gunicorn --config $APP_DIR/deploy/ecs/gunicorn.conf.py server.app:app
Restart=always
RestartSec=5
TimeoutStartSec=30
TimeoutStopSec=30

[Install]
WantedBy=multi-user.target
EOF
}

write_nginx_config() {
    local target_file

    if [[ -d /etc/nginx/sites-available ]] && [[ -d /etc/nginx/sites-enabled ]]; then
        target_file="$NGINX_SITE_FILE"
    else
        mkdir -p /etc/nginx/conf.d
        target_file="$NGINX_CONF_D_FILE"
    fi

    log "生成 Nginx 配置: $target_file"
    cat > "$target_file" <<EOF
server {
    listen 80;
    server_name $SERVER_NAME;

    client_max_body_size 10m;

    location / {
        proxy_pass http://127.0.0.1:$APP_PORT;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Connection "";
        proxy_buffering off;
    }
}
EOF

    if [[ "$target_file" == "$NGINX_SITE_FILE" ]]; then
        ln -sf "$target_file" "/etc/nginx/sites-enabled/$SERVICE_NAME"
    fi
}

wait_for_health() {
    local url="http://127.0.0.1:${APP_PORT}/api/health"
    local attempts="${1:-20}"
    local attempt

    for ((attempt = 1; attempt <= attempts; attempt += 1)); do
        if curl --silent --fail "$url" >/dev/null 2>&1; then
            return 0
        fi
        sleep 1
    done

    return 1
}

print_access_summary() {
    log "部署完成。"
    log "本机调试地址: http://127.0.0.1:${APP_PORT}/"
    log "远程访问地址: http://${SERVER_NAME}/"
    log "如果公网还访问不到，请检查阿里云 ECS 安全组是否已放行 TCP 80。"
}
