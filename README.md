# Personal Site + Digital Self Chat Template

这是一个可开源复用的个人网站模板：根目录的 `index.html` 提供个人主页，`server/app.py` 提供 Flask 后端、留言表单和数字分身聊天接口。模板默认不包含真实个人信息，你需要把占位内容替换为自己的公开资料。

## 目录结构

- `index.html`: 个人主页、项目展示、联系表单和聊天前端。
- `placeholder-profile.svg`: 默认头像占位图，可替换为你自己的公开头像。
- `profile.example.md`: 填写公开个人资料的起点。
- `.agents/skills/myself/`: 默认数字分身资料源。
- `.agents/skills/create-yourself/`: 生成 `SKILL.md` 的工具与提示词模板。
- `server/app.py`: Flask 服务，提供 `/`、`/api/health`、`/api/chat`、`/api/contact`。
- `server/.env.example`: 本地环境变量示例。
- `start-site.cmd` / `start-site.ps1`: Windows 本地启动入口。
- `deploy/ecs/`: Linux ECS 部署示例。

## 快速开始

1. 创建本地环境文件：

```powershell
Copy-Item server\.env.example server\.env.local
```

2. 编辑 `server/.env.local`，至少填写：

```env
ANTHROPIC_BASE_URL=https://api.minimaxi.com/anthropic
ANTHROPIC_API_KEY=your_real_key
SELF_SKILL_SLUG=myself
PORT=5000
FLASK_DEBUG=true
```

留言表单需要 SMTP 配置；如果暂时不配置 `CONTACT_*`，聊天功能仍可使用，留言接口会返回明确的配置缺失提示。

3. 安装后端依赖：

```powershell
.\.venv\Scripts\python.exe -m pip install -r server\requirements.txt
```

没有现成虚拟环境时，可先执行：

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r server\requirements.txt
```

4. 启动主页和后端：

```powershell
.\start-site.cmd
```

启动后访问：

- `http://127.0.0.1:5000/`
- `http://127.0.0.1:5000/api/health`
- `http://127.0.0.1:5000/api/chat`

如果你仍想通过 8000 端口静态预览页面，同时保留 5000 端口后端：

```powershell
.\start-static-dev.cmd
```

## 改成你的个人网站

上线前至少修改这些位置：

1. `profile.example.md`
   - 填写你的公开姓名、身份、项目、社交链接和简介。
2. `index.html`
   - 替换 `Your Name`、`you@example.com`、`https://github.com/yourname`、项目卡片和介绍文案。
3. `.agents/skills/myself/meta.json`
   - 填写你的基础资料和标签。
4. `.agents/skills/myself/self.md`
   - 写入你愿意让数字分身使用的公开经历和项目记忆。
5. `.agents/skills/myself/persona.md`
   - 调整回答语气、边界和示例回答。

修改数字分身资料后重新生成最终提示词：

```powershell
python .agents\skills\create-yourself\tools\skill_writer.py --action combine --slug myself --base-dir .\.agents\skills
```

`server/app.py` 默认读取 `.agents/skills/myself/SKILL.md`。如果你创建了其他分身目录，可以设置：

```env
SELF_SKILL_SLUG=your-slug
```

## 前端接口策略

`index.html` 中的 Self Chat 请求顺序如下：

1. 如果页面显式设置了 `window.SELF_API_URL`，优先请求该地址。
2. 如果页面通过 `file://` 打开，默认请求 `http://127.0.0.1:5000/api/chat`。
3. 如果页面由 Flask 或生产服务托管，默认请求同源 `/api/chat`。
4. 页面初始化时会探测 `/api/health`，优先使用已知可用的接口地址。

## 环境变量

本地示例见 `server/.env.example`，生产示例见 `deploy/ecs/personal-site.env.example`。

常用变量：

- `ANTHROPIC_BASE_URL`: Anthropic 兼容接口地址。
- `ANTHROPIC_API_KEY`: 模型服务密钥。
- `SELF_SKILL_SLUG`: 数字分身目录名，默认 `myself`。
- `CONTACT_SMTP_*`: 留言表单发信配置。
- `PORT`: Flask 监听端口，默认 `5000`。
- `FLASK_DEBUG`: 本地可设为 `true`，生产应为 `false`。

真实密钥、SMTP 授权码和生产环境文件不要提交到仓库。

## Linux ECS 部署

部署示例默认使用：

- 应用目录：`/var/www/personal-site`
- systemd 服务名：`personal-site`
- 环境文件：`deploy/ecs/personal-site.env`
- Nginx 配置：`deploy/ecs/nginx-personal-site.conf`

一键安装示例：

```bash
cd /var/www/personal-site
chmod +x deploy/ecs/install.sh deploy/ecs/reload.sh
sudo APP_DIR=/var/www/personal-site SERVER_NAME=your-domain.example ./deploy/ecs/install.sh
```

非交互部署时可显式传入密钥：

```bash
sudo ANTHROPIC_API_KEY=your_real_key APP_DIR=/var/www/personal-site SERVER_NAME=your-domain.example ./deploy/ecs/install.sh
```

更新代码后重载：

```bash
cd /var/www/personal-site
sudo APP_DIR=/var/www/personal-site SERVER_NAME=your-domain.example ./deploy/ecs/reload.sh
```

只重启服务、不重装依赖：

```bash
sudo REINSTALL_PYTHON_DEPS=0 APP_DIR=/var/www/personal-site SERVER_NAME=your-domain.example ./deploy/ecs/reload.sh
```

常用检查：

```bash
curl http://127.0.0.1:5000/api/health
curl -I http://127.0.0.1:5000/
sudo systemctl status personal-site
sudo systemctl status nginx
```

## 常见问题

### Self Chat 无法连接

- 确认已运行 `.\start-site.cmd`。
- 访问 `http://127.0.0.1:5000/api/health` 是否返回 `{ "status": "ok" }`。
- 如果使用静态 8000 端口，请通过 `.\start-static-dev.cmd` 启动，而不是只运行 `python -m http.server 8000`。
- 如果部署在其他域名，确认同源 `/api/chat` 或 `window.SELF_API_URL` 指向正确地址。

### 返回鉴权失败

- 检查 `server/.env.local` 或生产环境文件是否存在。
- 检查 `ANTHROPIC_API_KEY` 是否填写。
- 检查 shell 环境变量是否覆盖了本地文件。

### 留言表单提示 SMTP 未配置

补齐这些变量：

```env
CONTACT_SMTP_HOST=smtp.example.com
CONTACT_SMTP_PORT=465
CONTACT_SMTP_USE_SSL=true
CONTACT_SMTP_USER=you@example.com
CONTACT_SMTP_PASSWORD=your_smtp_app_password
CONTACT_FROM_EMAIL=you@example.com
CONTACT_TO_EMAIL=you@example.com
```
