# record_myself

一个面向个人的「行为记录 + LLM 解析 + 统计 + 计划对照」应用：用一句话记录今天做了什么，由大模型解析成结构化活动，再生成日/周/月统计、问题卡和复盘。

## 功能

- 自然语言记录：一句话解析成活动、分类、时长、时间精度
- 上下文承接：结合最近记录理解“又/继续/还是”等省略说法
- 统计：分类时长、行为趋势、每日时间窗口、未记录时长提示
- 计划对照：每天一件最重要的事 + 晚间完成/部分/未完成 + 原因
- 问题卡：娱乐占比、最耗时行为、高发时段、计划完成情况
- 复盘：基于周期数据生成带分节的文字复盘
- 认证：注册、邮箱验证、登录、refresh token、找回密码、注销、导出

## 技术栈

- 后端：Python 3.12+、FastAPI、SQLAlchemy 2 async、Alembic、PostgreSQL
- LLM：兼容 OpenAI 风格的 JSON 输出接口，Prompt 版本化管理
- 客户端：Flutter（Web + Android）
- 部署：Nginx + systemd、Dockerfile、备份脚本

## 目录

```
backend/    FastAPI 服务、迁移、测试、评测脚本
client/     Flutter Web/Android 客户端
deploy/     部署配置与脚本
docs/       设计、路线图、JD 参考
```

## 本地运行（后端）

```bash
cd backend
uv sync
cp .env.example .env   # 填入数据库和 LLM 配置
uv run alembic upgrade head
uv run uvicorn app.main:app --reload
```

## 测试

```bash
cd backend
uv run pytest

cd ../client
flutter test
flutter analyze
```

## 解析评测

```bash
cd backend
uv run python scripts/eval_parser.py
```

评测集位于 `backend/tests/fixtures/parse_cases.jsonl`，覆盖 did/did_not、时长、分类、上下文承接等场景。

## 安全

- `.env`、构建产物、聊天记录不会提交
- 生产环境请使用独立的数据库密码和 LLM API key
- 公开仓库不包含个人聊天记录、API key 和服务器地址；提交前请再次确认没有个人数据
