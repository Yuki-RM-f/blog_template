import os
import smtplib
import ssl
from email.message import EmailMessage
from email.utils import formataddr
from typing import Any

from anthropic import Anthropic
from flask import Flask, jsonify, request, send_from_directory
from flask_cors import CORS

PROJECT_ROOT = os.path.dirname(os.path.dirname(__file__))
DEFAULT_SELF_SKILL_SLUG = "myself"

app = Flask(__name__, static_folder=PROJECT_ROOT, static_url_path="")
CORS(app)


def load_local_env() -> None:
    base_dir = os.path.dirname(__file__)

    for file_name in (".env.local", ".env"):
        file_path = os.path.join(base_dir, file_name)
        if not os.path.exists(file_path):
            continue

        with open(file_path, "r", encoding="utf-8") as env_file:
            for raw_line in env_file:
                line = raw_line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue

                key, value = line.split("=", 1)
                normalized_key = key.strip().lstrip("\ufeff")
                normalized_value = value.strip().strip('"').strip("'")
                if normalized_key:
                    os.environ.setdefault(normalized_key, normalized_value)


load_local_env()


def get_self_skill_prompt_path() -> str:
    slug = os.environ.get("SELF_SKILL_SLUG", DEFAULT_SELF_SKILL_SLUG).strip() or DEFAULT_SELF_SKILL_SLUG
    return os.path.join(PROJECT_ROOT, ".agents", "skills", slug, "SKILL.md")


def load_system_prompt() -> str:
    prompt_path = get_self_skill_prompt_path()
    try:
        with open(prompt_path, "r", encoding="utf-8") as prompt_file:
            prompt = prompt_file.read().strip()
    except FileNotFoundError as exc:
        raise RuntimeError(f"Self skill prompt not found: {prompt_path}") from exc
    except OSError as exc:
        raise RuntimeError(f"Unable to read self skill prompt: {exc}") from exc

    if not prompt:
        raise RuntimeError(f"Self skill prompt is empty: {prompt_path}")

    return prompt


def create_client() -> Anthropic:
    api_key = os.environ.get("ANTHROPIC_API_KEY")
    if not api_key:
        raise RuntimeError("Missing ANTHROPIC_API_KEY environment variable")

    base_url = os.environ.get("ANTHROPIC_BASE_URL", "https://api.minimaxi.com/anthropic")
    return Anthropic(api_key=api_key, base_url=base_url)


def parse_bool_env(name: str, default: bool) -> bool:
    value = os.environ.get(name)
    if value is None:
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


def get_contact_smtp_config() -> dict[str, Any]:
    use_ssl = parse_bool_env("CONTACT_SMTP_USE_SSL", True)
    default_port = 465 if use_ssl else 587

    config: dict[str, Any] = {
        "host": os.environ.get("CONTACT_SMTP_HOST", "").strip(),
        "port": int(os.environ.get("CONTACT_SMTP_PORT", str(default_port))),
        "use_ssl": use_ssl,
        "user": os.environ.get("CONTACT_SMTP_USER", "").strip(),
        "password": os.environ.get("CONTACT_SMTP_PASSWORD", "").strip(),
        "from_email": os.environ.get("CONTACT_FROM_EMAIL", "").strip(),
        "to_email": os.environ.get("CONTACT_TO_EMAIL", "").strip(),
        "timeout": int(os.environ.get("CONTACT_SMTP_TIMEOUT", "15")),
    }
    config["from_email"] = config["from_email"] or config["user"]

    required_env_names = {
        "host": "CONTACT_SMTP_HOST",
        "user": "CONTACT_SMTP_USER",
        "password": "CONTACT_SMTP_PASSWORD",
        "from_email": "CONTACT_FROM_EMAIL",
        "to_email": "CONTACT_TO_EMAIL",
    }
    missing = [env_name for key, env_name in required_env_names.items() if not config[key]]
    if missing:
        names = ", ".join(missing)
        raise RuntimeError(f"留言邮件服务未配置完整，请检查 {names}。")

    return config


def sanitize_email_header(value: str) -> str:
    return value.replace("\r", " ").replace("\n", " ").strip()


def send_contact_email(name: str, email: str, message: str) -> None:
    config = get_contact_smtp_config()
    safe_name = sanitize_email_header(name)
    safe_email = sanitize_email_header(email)

    mail = EmailMessage()
    mail["Subject"] = f"Personal site message - {safe_name}"
    mail["From"] = formataddr(("Personal Site Contact", config["from_email"]))
    mail["To"] = config["to_email"]
    mail["Reply-To"] = formataddr((safe_name, safe_email))
    mail.set_content(
        "\n".join(
            [
                "Your personal site received a new message:",
                "",
                f"Name: {name}",
                f"Email: {email}",
                "",
                "Message:",
                message,
            ]
        )
    )

    if config["use_ssl"]:
        context = ssl.create_default_context()
        with smtplib.SMTP_SSL(
            config["host"],
            config["port"],
            timeout=config["timeout"],
            context=context,
        ) as server:
            server.login(config["user"], config["password"])
            server.send_message(mail)
        return

    with smtplib.SMTP(config["host"], config["port"], timeout=config["timeout"]) as server:
        server.starttls(context=ssl.create_default_context())
        server.login(config["user"], config["password"])
        server.send_message(mail)


def normalize_messages(raw_messages: list[dict[str, Any]]) -> list[dict[str, Any]]:
    normalized: list[dict[str, Any]] = []
    for item in raw_messages:
        role = item.get("role")
        content = str(item.get("content", "")).strip()
        if role not in {"user", "assistant"} or not content:
            continue
        normalized.append(
            {
                "role": role,
                "content": [
                    {
                        "type": "text",
                        "text": content,
                    }
                ],
            }
        )
    return normalized


def extract_text_blocks(message: Any) -> str:
    parts: list[str] = []
    for block in getattr(message, "content", []):
        if getattr(block, "type", None) == "text":
            text = getattr(block, "text", "").strip()
            if text:
                parts.append(text)
    return "\n\n".join(parts).strip()


@app.get("/")
def serve_homepage() -> Any:
    return send_from_directory(PROJECT_ROOT, "index.html")


@app.get("/<path:asset_path>")
def serve_static_asset(asset_path: str) -> Any:
    if asset_path.startswith("api/"):
        return jsonify({"error": "Not found."}), 404
    return send_from_directory(PROJECT_ROOT, asset_path)


@app.get("/api/health")
def health_check() -> Any:
    return jsonify({"status": "ok"})


@app.post("/api/contact")
def contact() -> Any:
    payload = request.get_json(silent=True) or {}
    name = str(payload.get("name", "")).strip()
    email = str(payload.get("email", "")).strip()
    message = str(payload.get("message", "")).strip()

    if not name or not email or not message:
        return jsonify({"error": "姓名、邮箱和消息不能为空。"}), 400
    if "@" not in email or "." not in email:
        return jsonify({"error": "请输入有效的邮箱地址。"}), 400
    if len(name) > 80:
        return jsonify({"error": "姓名不能超过 80 个字符。"}), 400
    if len(email) > 160:
        return jsonify({"error": "邮箱不能超过 160 个字符。"}), 400
    if len(message) > 3000:
        return jsonify({"error": "消息不能超过 3000 个字符。"}), 400

    try:
        send_contact_email(name=name, email=email, message=message)
        return jsonify({"status": "ok"})
    except RuntimeError as exc:
        return jsonify({"error": str(exc)}), 503
    except Exception:
        return jsonify({"error": "留言发送失败，请稍后重试或直接通过邮箱联系我。"}), 502


@app.post("/api/chat")
def chat() -> Any:
    payload = request.get_json(silent=True) or {}
    messages = normalize_messages(payload.get("messages", []))

    if not messages:
        return jsonify({"error": "消息不能为空。"}), 400

    try:
        system_prompt = load_system_prompt()
        client = create_client()
        response = client.messages.create(
            model="MiniMax-M2.7",
            max_tokens=1000,
            system=system_prompt,
            messages=messages,
        )
        reply = extract_text_blocks(response)
        if not reply:
            return jsonify({"error": "模型没有返回可显示的文本内容。"}), 502
        return jsonify({"reply": reply})
    except Exception as exc:
        message = str(exc)
        status_code = 500

        if "api_key" in message.lower() or "authentication" in message.lower() or "auth" in message.lower():
            status_code = 401
            message = "鉴权失败，请检查 ANTHROPIC_API_KEY。"
        elif "rate" in message.lower() or "quota" in message.lower() or "limit" in message.lower():
            status_code = 429
            message = "请求过于频繁或额度不足，请稍后再试。"
        elif "timeout" in message.lower():
            status_code = 504
            message = "MiniMax 响应超时，请稍后重试。"

        return jsonify({"error": message}), status_code


if __name__ == "__main__":
    host = os.environ.get("HOST", "0.0.0.0")
    port = int(os.environ.get("PORT", "5000"))
    debug = os.environ.get("FLASK_DEBUG", "true").lower() in {"1", "true", "yes", "on"}
    app.run(host=host, port=port, debug=debug)
