# 部署（M4）

compose 里有四个服务：`db`（Postgres 16）、`api`（FastAPI / uvicorn）、
`caddy`（HTTPS + 反代 `api:8000`）、`backup`（定时 `pg_dump`）。

## 前置

- Docker Engine + Compose v2（`docker compose version`）。
- `backend/.env`（从 `.env.example` 复制）：至少 `JWT_SECRET`（≥32 字符，否则 API 启动失败）；
  需要条目解析/周报就填 `LLM_API_KEY`；需要验证/重置邮件就填
  `RESEND_API_KEY` / `MAIL_FROM` / `APP_BASE_URL`。
  `api` 通过 `env_file: ../backend/.env` 读取（声明为 `required: false`，文件不存在时
  `docker compose config` 仍能通过，但 api 因缺 `JWT_SECRET` 起不来），改完 `.env` 要
  `docker compose up -d api` 重启才生效。
- compose 变量（shell 前缀或 `deploy/.env`）：`DOMAIN`（默认 `localhost`）、
  `BACKUP_INTERVAL_SECONDS`（默认 86400）、`BACKUP_RETENTION_DAYS`（默认 14）。
- 端口：80/443 给 caddy；db 的 5432 只绑定在 `127.0.0.1:5434`（本地开发/测试库直连用）。
  **生产部署建议删掉这条 db 端口映射**，只有本地开发才需要直连数据库。
- `backend/.env` 和 `deploy/backups/` 都在 `.gitignore` 里，不要提交。

## 构建

```bash
cd deploy
docker compose build api               # 只重建 api；只改 compose/Caddyfile 不用 build
docker compose build --no-cache api    # 排查依赖或缓存问题时
```

- 镜像由 `deploy/Dockerfile.api` 构建：python:3.13-slim + uv，`uv sync --frozen --no-dev`，
  只拷 `backend/app`、`backend/alembic`、`backend/alembic.ini`。
- **源码是 COPY 进镜像的，没有 bind mount**：改了 `backend/app` 代码、迁移，或
  `backend/pyproject.toml` / `uv.lock` 之后都必须重新 build；`uv.lock` 没跟着更新时
  `--frozen` 会让 build 直接失败。
- 构建上下文是仓库根（`context: ..`），所以在 `deploy/` 下执行即可。

## 启动

```bash
cd deploy
DOMAIN=your.domain.com docker compose up -d --build
docker compose ps
docker compose logs -f api caddy
```

- 数据库没在跑时 `api` 会等 `db` 的 healthcheck（`depends_on: db: service_healthy`）。
  空数据卷首次初始化会建 `record` 和测试库 `record_test`（`initdb/01-test-db.sql`，
  只在空卷上执行一次；卷已存在时不会重跑）。
- 健康检查：`curl -fsS http://localhost/healthz`（经 caddy；`DOMAIN=localhost` 时走 HTTP），
  或 `curl -fsS https://$DOMAIN/healthz`。
- 只暴露 caddy 的 80/443；`api` 只在 compose 网络内 `expose: 8000`，
  不要给它加 `ports:`，否则会绕过 TLS 直接暴露 API。
- `api` 只信任 Docker 网桥网段转发的 `X-Forwarded-For`（compose 里 `TRUSTED_PROXIES: 172.16.0.0/12`，
  支持 CIDR），限流才按真实客户端 IP 计数；换网络方案时同步改这个值。

## 迁移

**迁移在发布步骤执行，不进 entrypoint**（`Dockerfile.api` 的 CMD 只有 uvicorn，
`docker compose up` 不会自动迁移），避免多实例/重启时每个容器抢着跑同一个迁移：

```bash
cd deploy
docker compose up -d db
docker compose run --rm api alembic upgrade head
```

- 当前版本：`docker compose run --rm api alembic current`；历史：`... alembic history`。
- 迁移失败就中止发布，不要用旧 schema 启动新代码。
- 一次发布只跑一次迁移（多个 api 副本时也不要让每个副本都执行）。

## 备份与恢复

- 备份由 `backup` 服务（`deploy/backup/backup.sh`）自动执行，写入 `deploy/backups/`（宿主机路径）：
  容器启动后立刻备份一次，之后每 24 小时一次，即约每天 03:00（`BACKUP_INTERVAL_SECONDS` 可调）。
  想立即补一次备份就 `docker compose restart backup`。
- 默认保留 14 天（`BACKUP_RETENTION_DAYS` 可调），过期文件自动删除。文件名形如 `record-20260101-030000.sql.gz`。
  dump 带 `--clean --if-exists`（可直接覆盖恢复到已有库）；先写 `*.part` 再做 `gzip -t` 校验，
  通过后才 `mv` 成正式文件；`pg_dump` 或 gzip 校验失败会删掉半成品并跳过本轮，不会留下坏备份。
- 恢复会**先 DROP 再重建**表、**失败即停**（`psql -v ON_ERROR_STOP=1`，中途报错不会继续写半截数据），
  **恢复前先停 api**（`docker compose stop api`）避免并发读写，恢复完再 `docker compose start api`
  让连接池重连。恢复（把某次备份覆盖写回 `record` 库，在 `deploy/` 下执行）：
  ```bash
  gunzip -c backups/record-20260101-030000.sql.gz | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d record
  ```
  Windows PowerShell 下主机管道可能改写编码/换行，建议改用下面的写法：先 `docker compose cp` 把备份拷进 db 容器，再在容器内解压导入：
  ```bash
  docker compose cp backups/record-20260101-030000.sql.gz db:/tmp/restore.sql.gz
  docker compose exec -T db sh -c 'gunzip -c /tmp/restore.sql.gz | psql -v ON_ERROR_STOP=1 -U postgres -d record'
  docker compose exec -T db rm -f /tmp/restore.sql.gz
  ```
  `backup/restore.sh` 是上面这条 `gunzip | psql` 的封装（会检查文件存在、带 `ON_ERROR_STOP`），可在备份容器里执行：
  ```bash
  docker compose run --rm --entrypoint sh backup /scripts/restore.sh /backups/record-20260101-030000.sql.gz
  ```
- 恢复演练（每月至少一次：恢复到临时库并核对行数，然后清理）：
  ```bash
  docker compose cp backups/record-20260101-030000.sql.gz db:/tmp/record-test.sql.gz
  docker compose exec -T db createdb -U postgres record_restore_test
  docker compose exec -T db sh -c 'gunzip -c /tmp/record-test.sql.gz | psql -U postgres -d record_restore_test'
  docker compose exec -T db psql -U postgres -d record_restore_test -c '\dt'
  # 核对行数：users / entries / activities / summaries
  docker compose exec -T db dropdb -U postgres record_restore_test
  docker compose exec -T db rm -f /tmp/record-test.sql.gz
  ```

## HTTPS

- `Caddyfile` 用 `{$DOMAIN}` 建站点，gzip + `reverse_proxy api:8000`，自动申请并续期
  Let's Encrypt 证书。
- 前置条件：域名 A/AAAA 指向本机、80/443 从公网可达（ACME 验证需要）、防火墙/安全组放行。
- 证书存在 `caddy_data` 卷里；`docker compose down` 不会删卷，但 **`docker compose down -v`
  会连同 `pgdata` 一起删**，生产环境不要用。
- `DOMAIN=localhost` 只用于本机调试（本地 HTTP，没有公网证书）。
- 换域名：改 `DOMAIN` 后 `docker compose up -d caddy`，Caddy 会为新域名单独签证书。

## 升级与回滚

升级顺序：**先备份 → 再迁移 → 最后切容器**：

```bash
git fetch --tags && git checkout <new-tag>
cd deploy
docker compose restart backup               # 立即补一次备份
docker compose build api                    # 新代码进镜像
docker compose run --rm api alembic upgrade head
docker compose up -d api caddy              # 用新镜像重建 api
curl -fsS https://$DOMAIN/healthz
```

回滚：

- **代码回滚**：`git checkout <old-tag>` → `docker compose build api` →
  `docker compose up -d api`。本地镜像会被新 build 覆盖（没有镜像仓库兜底），所以回滚必须重新 build 旧代码。
- **迁移回滚**：`docker compose run --rm api alembic downgrade -1` 一次退一个 revision；
  downgrade 会丢该 revision 新加的表/列数据，先确认已备份。
- **数据库兜底**：不可逆迁移或数据写坏时，按「备份与恢复」把发布前的备份导回 `record`，
  再启动旧代码；恢复后 `docker compose restart api` 让连接池重连。
- 回滚旧代码前确认它能跑在新 schema 上（新增列一般兼容，删列/改类型不兼容），
  否则先迁移回退或恢复数据库。
- 回滚后同样要验证 `/healthz` 和 `docker compose logs api`。
