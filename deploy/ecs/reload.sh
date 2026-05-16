#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=deploy/ecs/common.sh
source "$SCRIPT_DIR/common.sh"

reinstall_python_dependencies() {
    if [[ "${REINSTALL_PYTHON_DEPS:-1}" != "1" ]]; then
        log "跳过 Python 依赖重装。"
        return
    fi

    [[ -x "$VENV_DIR/bin/pip" ]] || die "未找到虚拟环境，请先执行 deploy/ecs/install.sh。"
    log "更新 Python 依赖"
    "$VENV_DIR/bin/pip" install -r "$APP_DIR/server/requirements.txt"
}

restart_services() {
    write_systemd_unit
    write_nginx_config

    systemctl daemon-reload
    systemctl restart "$SERVICE_NAME"
    nginx -t
    systemctl reload nginx
}

main() {
    require_root
    ensure_app_user
    sync_repo_to_app_dir
    ensure_env_file
    reinstall_python_dependencies
    restart_services

    if ! wait_for_health 20; then
        journalctl -u "$SERVICE_NAME" -n 50 --no-pager || true
        die "reload 后健康检查失败。"
    fi

    print_access_summary
}

main "$@"