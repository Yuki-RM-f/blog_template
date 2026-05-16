#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=deploy/ecs/common.sh
source "$SCRIPT_DIR/common.sh"

install_system_packages() {
    local pkg_manager
    pkg_manager="$(detect_package_manager)"

    case "$pkg_manager" in
        apt)
            log "使用 apt 安装系统依赖"
            apt-get update
            DEBIAN_FRONTEND=noninteractive apt-get install -y \
                python3 \
                python3-venv \
                python3-pip \
                nginx \
                curl \
                git \
                rsync
            ;;
        dnf)
            log "使用 dnf 安装系统依赖"
            dnf install -y \
                python3 \
                python3-pip \
                nginx \
                curl \
                git \
                rsync
            ;;
        yum)
            log "使用 yum 安装系统依赖"
            yum install -y \
                python3 \
                python3-pip \
                nginx \
                curl \
                git \
                rsync
            ;;
        *)
            die "不支持的包管理器: $pkg_manager"
            ;;
    esac
}

setup_python_env() {
    log "创建 Python 虚拟环境: $VENV_DIR"
    python3 -m venv "$VENV_DIR"
    "$VENV_DIR/bin/pip" install --upgrade pip
    "$VENV_DIR/bin/pip" install -r "$APP_DIR/server/requirements.txt"
}

configure_services() {
    write_systemd_unit
    write_nginx_config

    systemctl daemon-reload
    systemctl enable "$SERVICE_NAME"
    systemctl restart "$SERVICE_NAME"

    nginx -t
    systemctl enable nginx
    systemctl restart nginx
}

main() {
    require_root
    install_system_packages
    ensure_app_user
    sync_repo_to_app_dir
    setup_python_env
    ensure_env_file
    configure_services

    if ! wait_for_health 30; then
        journalctl -u "$SERVICE_NAME" -n 50 --no-pager || true
        die "服务未能在预期时间内通过健康检查。"
    fi

    print_access_summary
}

main "$@"