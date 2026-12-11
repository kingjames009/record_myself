# 大模型应用开发能力补齐路线图

- 日期：2026-11-30
- 项目：`record_myself`（记录 + LLM 解析 + 统计 + 计划 + 复盘）
- 参考 JD：[深圳大模型应用开发岗技能清单（中小厂版）](../深圳大模型应用开发岗技能清单（中小厂版）.pdf)
- 目标：把现有“能上线的小产品”改造成能证明 **RAG / Agent / 评测 / 生产化** 的项目，用于深圳中小厂 15–30K 岗位投递与面试。

---

## 1. 当前基线（已完成，可作为简历证据）

| 能力 | 现状 |
|---|---|
| 后端 | FastAPI + 异步 SQLAlchemy + Alembic + PostgreSQL |
| 认证 | 注册、邮箱验证、登录、refresh token、找回密码、注销、导出 |
| 生产 | 腾讯云、Nginx、systemd、健康检查、备份脚本 |
| 限流 | 单机内存滑动窗口（auth / entries / summaries） |
| 日志 | 文本日志 + request_id + 耗时 |
| 测试 | 后端 219、客户端 158；解析评测 72/72 |
| 客户端 | Flutter Web + Android APK |
| LLM 工程 | Prompt 版本 `m2-v5`、结构化 JSON、行为归一化、失败保留原文可重解析 |
| 产品 | 今日记录、日/周/月统计、计划对照、问题卡、复盘 |

### 已知短板

- 没有 RAG、Agent、LangGraph、向量库、MCP、记忆、多 Agent。
- 评测只覆盖“解析正确性”，没有端到端任务、工具调用、时延、成本、幻觉/引用。
- 没有 CI/CD；Dockerfile 有但线上仍用 systemd + venv。
- 没有 Prometheus/OpenTelemetry/JSON 日志；限流单机；CORS 仍为 `*`。
- 没有多模型路由、fallback、token 成本账。
- 产品侧没有通知、留存、分析、付费；APK 手动发布。

---

## 2. 能力矩阵（对照 JD）

| JD 项 | 优先级 | 当前 | 对应任务 |
|---|---|---|---|
| FastAPI 生产级 | P0 | 基本达标，偏轻 | O1–O5 |
| RAG 全链路 | P0 | 缺失 | R1–R3 |
| Agent 基础范式 | P0 | 缺失 | A1–A2 |
| LangChain / LangGraph | P0 | 缺失 | A2 |
| Milvus / pgvector | P0 | 缺失 | R1 |
| Prompt / 上下文工程 | P0 | 强 | E1、E2、R2 |
| Agent 记忆 | P1 | 缺失 | A3 |
| 评测体系 | P1 | 部分（仅解析） | E1–E4 |
| 多 Agent | P1 | 缺失 | A5（可选） |
| MCP / 工具生态 | P1 | 缺失 | A4 |
| Docker + K8s 交付 | P1 | 部分（单机） | O1、O6 |
| 多模型路由/成本 | P1 | 缺失 | C1–C2 |
| GraphRAG / 微调 / 原理 | P2 | 不做 | 只了解概念 |

---

## 3. 执行顺序与阶段

> 原则：**每个阶段结束都要有可演示产物 + 可量化指标 + 测试**，否则不算完成。

### Phase 0：工程基线（约 3–5 天）
先补 CI 和容器化，否则后面每加一个功能都在手工验证。

- [ ] **B1 CI 流水线**
  - 后端：`pytest`、`ruff`、`mypy`（或 pyright）
  - 客户端：`flutter analyze`、`flutter test`
  - 构建：后端镜像 + Web
  - 产物：CI 配置文件；PR/提交必须绿
  - 验收：故意提交一个失败测试，CI 能拦住

- [ ] **B2 应用容器化**
  - `deploy/Dockerfile.api` 已存在，补 `docker-compose` 的 `api + db + caddy`
  - 环境变量从 `.env` 注入；健康检查 `depends_on`
  - 验收：一条 `docker compose up` 能起完整服务，`/readyz` 正常

- [ ] **B3 配置与安全基线**
  - CORS 从 `*` 收紧到 Web/APK 实际来源
  - 密钥只从环境变量/密钥文件读取；检查 `.env` 不入库
  - 加 `SECURITY.md`：令牌、密码、日志脱敏约定
  - 验收：`curl` 非法 Origin 不返回 `Access-Control-Allow-Origin: *`

### Phase 0.5：C0 上下文承接（2026-12-03 已完成）

目标：解决“第一条记录很完整，后面越记越省略”的问题。

- [x] **C0-1 后端上下文解析**
  - 解析时带最近 6 小时、最多 3 条 did 活动
  - Prompt `m2-v6`：只补主语/指代/省略，不猜时长，不编造细节
  - 验收：`又操作了25分钟` 能接上一条学习记录

- [x] **C0-2 客户端「继续」入口**
  - 输入框上方显示 `继续「上一件事」`
  - 点击后自动填入 `继续「…」，`，用户只补时长
  - 验收：composer 测试覆盖

- [x] **C0-3 多轮评测**
  - 评测集 72 → 78，新增 6 条上下文承接案例
  - 覆盖：学习承接、抖音承接、模糊“又看了”、继续、无时长
  - 验收：真实 LLM 78/78；后端 221、客户端 159

### Phase 1：RAG 问答（约 1.5–2 周）——最高性价比

目标：用户可以用自然语言问自己的记录，系统检索后回答并引用日期。

- [ ] **R1 向量存储与索引**
  - PostgreSQL 开启 `pgvector` 扩展
  - 表：`record_chunks(id, user_id, source_type, source_id, chunk_text, metadata, embedding, created_at)`
  - embedding 模型选型：优先复用现有 LLM 供应商的 embedding；若无，则本地 `bge-m3`（先做离线批量）
  - 索引：`ivfflat` 或 `hnsw`，记录参数与选择理由
  - 验收：10 万字符以内数据可批量入库；相似度查询 P95 < 200ms

- [ ] **R2 检索 + 生成 + 引用**
  - chunk 策略：按“单条记录 / 日总结 / 周总结”分块；保留日期、分类、行为 key 元数据
  - 召回 top-k（如 8）+ 简单重排（时间衰减/分类过滤）
  - Prompt：只基于检索内容回答；每条结论带 `[日期]` 引用；无依据时明确说“没有记录”
  - API：`POST /api/v1/qa`，返回 `answer + citations[] + latency_ms`
  - 客户端：今日页/统计页加“问记录”入口
  - 验收：问“我这周为什么没学习”能引用具体日期与记录，不编造

- [ ] **R3 RAG 评测**
  - 30–50 条问答 golden set（问题 + 期望引用日期/要点）
  - 指标：Recall@k、引用正确率、忠实度（LLM-as-Judge）、P95 时延
  - 记录调参前后对比（chunk size、top-k、重排）
  - 验收：形成一张指标表，写进 README/案例页

### Phase 2：Agent + LangGraph + MCP（约 2 周）

目标：从“问答”升级到“能调用工具完成任务”。

- [ ] **A1 工具契约**
  - 工具：`search_records(query, date_range)`、`get_stats(period)`、`create_plan(date, title, minutes)`、`check_plan(date, status, blocker)`
  - 每个工具：JSON Schema、权限校验、超时、错误返回
  - 验收：单测覆盖参数校验与越权

- [ ] **A2 LangGraph 编排**
  - 状态机：`理解意图 → 选工具 → 调工具 → 观察 → 回答/追问`
  - 支持中断与恢复（用户补充信息后继续）
  - 对比 ReAct / Plan-and-Execute 的取舍，写入文档
  - 验收：3 个典型任务端到端跑通；工具调用正确率有统计

- [ ] **A3 记忆**
  - 短期：会话窗口；长期：pgvector 存用户偏好/长期目标
  - 只存必要信息，提供“删除记忆”接口
  - 验收：跨会话能记住“我在准备转行大模型”，并可删除

- [ ] **A4 MCP Server**
  - 用 Python MCP SDK 暴露 `search_records` 工具
  - 文档：如何启动、如何接入 Claude/其他客户端
  - 验收：独立仓库或 `mcp/` 目录可复现运行

- [ ] **A5 多 Agent（可选，P1 加分）**
  - Supervisor + 两个子 Agent（查询 / 复盘），定义输入输出契约
  - 只在 A1–A3 稳定后做；不做也不影响主线

### Phase 3：评测体系 v2（约 1 周，可与 Phase 1/2 并行）

- [ ] **E1 评测框架**
  - 数据集：解析集（已有 72）+ RAG 问答集 + Agent 任务集
  - 指标：任务成功率、工具调用正确率、引用正确率、忠实度、P50/P95 时延、token 成本
  - 输出：JSON + Markdown 报告，可按 commit 对比

- [ ] **E2 Bad Case 闭环**
  - 每条失败：输入、期望、实际、归因（检索/提示词/工具/模型）
  - 修复后回归；失败案例进入 golden set
  - 验收：Bad Case 表 + 修复记录

- [ ] **E3 LLM-as-Judge + 人工抽检**
  - Judge prompt 固定版本；人工抽检 10%
  - 记录 Judge 与人工一致率
  - 验收：一致率 > 80%，否则调整 rubric

- [ ] **E4 CI 评测门禁**
  - 小规模快速集进 CI；全量集定时跑
  - 准确率/时延/成本低于阈值则失败
  - 验收：CI 能看到指标趋势

### Phase 4：生产化补齐（约 1–1.5 周）

- [ ] **O1 Docker Compose 全栈**
  - api + db + caddy/nginx；迁移作为启动 job
  - 验收：全新机器一条命令起服务

- [ ] **O2 JSON 日志 + 请求上下文**
  - 结构化字段：request_id、user_id、route、status、latency、model、tokens
  - 日志脱敏（密码、token、原文可选）
  - 验收：可按 request_id 串起一次请求

- [ ] **O3 Metrics + Tracing**
  - Prometheus：QPS、P95、错误率、LLM 时延、token、限流命中
  - OpenTelemetry：API → LLM → DB 的 trace
  - 验收：Grafana 面板能看四个黄金指标

- [ ] **O4 限流与安全**
  - Redis 滑动窗口，支持多实例
  - 所有写接口限流；登录失败锁定；审计日志
  - CORS 白名单；安全响应头
  - 验收：压测下 429 行为正确，不误伤正常用户

- [ ] **O5 压测与 SLO**
  - Locust/k6：记录创建、统计、QA 三条链路
  - 给出 P95、错误率、饱和点；写 SLO（如 P95 < 800ms）
  - 验收：报告 + 容量建议

- [ ] **O6 K8s（可选，交付岗再补）**
  - Deployment/Service/Ingress/HPA/ConfigMap/Secret
  - 本地 kind/k3s 跑通即可，不追求生产集群
  - 验收：`kubectl apply` 后服务可用

### Phase 5：多模型与成本（约 3–5 天）

- [ ] **C1 Token/成本账**
  - 每次调用记录：模型、输入/输出 token、估算费用、延迟
  - 按日/用户/功能聚合；管理后台或 SQL 报表
  - 验收：能回答“这个月解析/复盘/RAG 各花多少钱”

- [ ] **C2 路由与 fallback**
  - 解析用便宜模型；复盘/问答用强模型
  - 超时/429/5xx 切备用模型；记录切换率
  - 验收：主模型故障时功能不中断，成本下降有数据

### Phase 6：产品与作品集（持续）

- [ ] **D1 留存闭环**
  - 每日提醒、周报推送、连续记录天数
  - 记录完成率/7 日留存埋点
  - 验收：能看到留存曲线

- [ ] **D2 移动端发布**
  - APK 自动构建、版本号、崩溃上报（Sentry/Firebase Crashlytics）
  - 应用商店/分发页；隐私政策
  - 验收：可回滚的发布流程

- [ ] **V1 案例页**
  - 一页纸：问题、架构图、Prompt/评测、RAG/Agent 设计、指标、成本、踩坑
  - 3 个可演示场景：记录解析、问记录、Agent 建计划
  - 验收：面试时 10 分钟内能讲完并打开演示

---

## 4. 不要现在做（P2）

- GraphRAG / Neo4j / 本体建模
- LoRA / P-Tuning 微调
- Transformer / Attention 推导、读论文
- Java Spring AI / LangChain4j

面试被问到时如实说“了解原理，项目里没用到”，不要硬吹。

---

## 5. 每项任务的完成定义（DoD）

一项任务只有同时满足以下条件才勾选：

- [ ] 有可运行代码，合并到主分支
- [ ] 有测试（单测/集成/评测），CI 绿
- [ ] 有可量化结果（准确率/时延/成本/覆盖率之一）
- [ ] 有文档：README 或 `docs/` 中的设计/取舍
- [ ] 能在面试中 2 分钟内讲清楚“为什么这么做、不这么做会怎样”

---

## 6. 推荐的第一项

从 **B1 CI** 开始，紧接着 **R1–R3**。

原因：

1. CI 是后面所有评测/重构的安全网。
2. RAG 与现有项目最契合，能同时补 P0 的 RAG、向量库、上下文工程，以及 P1 的评测。
3. Agent 依赖工具契约与评测，放在 RAG 之后更稳。

---

## 7. 进度记录

| 日期 | 任务 ID | 状态 | 产物/链接 |
|---|---|---|---|
| 2026-11-30 | 路线图创建 | DONE | 本文档 |
| 2026-12-03 | C0 上下文承接 | DONE | `m2-v6`、继续入口、78 条评测 |

状态约定：`TODO` / `DOING` / `DONE` / `BLOCKED`。每完成一项，更新本表并在提交信息里带任务 ID（如 `feat(R2): ...`）。
