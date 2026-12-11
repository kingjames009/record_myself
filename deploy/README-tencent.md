# 腾讯云同机部署（record_myself）

目标：在已有的腾讯云轻量服务器（`<SERVER_IP>`，Ubuntu 24.04，2C2G）上，
与 learnstep 并存部署，不改动 learnstep。

```
http://<SERVER_IP>/record/          Flutter Web（/opt/record_myself/record）
http://<SERVER_IP>/record/api/...   -> 127.0.0.1:8000 (record.service)
                                              -> 宿主 PostgreSQL 16 / 数据库 record
```

## 一次性准备

1. 建库建用户（密码写入 `/opt/record_myself/.env`）：

   ```bash
   sudo -u postgres psql -c "CREATE USER record WITH PASSWORD '<强密码>';"
   sudo -u postgres psql -c "CREATE DATABASE record OWNER record;"
   ```

2. 上传代码与依赖清单到 `/opt/record_myself`（app/、alembic/、alembic.ini、requirements.txt），
   创建 venv 并安装（服务器只有 Python 3.12）：

   ```bash
   cd /opt/record_myself
   python3 -m venv venv
   ./venv/bin/pip install -U pip -i https://mirrors.aliyun.com/pypi/simple/
   ./venv/bin/pip install -r requirements.txt -i https://mirrors.aliyun.com/pypi/simple/
   ```

3. 写 `.env`（参考 `backend/.env.example`，另外把 `APP_BASE_URL` 设为
   `http://<SERVER_IP>/record/api`、`TRUSTED_PROXIES=127.0.0.1`）。

4. 迁移：

   ```bash
   cd /opt/record_myself
   ./venv/bin/alembic upgrade head
   ```

5. systemd：

   ```bash
   sudo cp deploy/remote/record.service /etc/systemd/system/record.service
   sudo systemctl daemon-reload
   sudo systemctl enable --now record
   curl -s http://127.0.0.1:8000/healthz
   ```

6. Nginx：`deploy/nginx/record.conf` 是完整 server 块（保留 learnstep 配置，只加
   `/record/` 与 `/record/api/`）。替换前先备份：

   ```bash
   sudo cp /etc/nginx/sites-enabled/learnstep /home/ubuntu/nginx_backups/learnstep.$(date +%F-%H%M%S)
   sudo cp deploy/nginx/record.conf /etc/nginx/sites-enabled/learnstep
   sudo nginx -t && sudo systemctl reload nginx
   ```

7. 放前端：构建时 **API 基础地址填到 `/record` 为止**（客户端会自己拼 `/api/v1`，
   写成 `/record/api` 会变成 `/record/api/api/v1/...` 导致注册 404）：

   ```bash
   cd client
   flutter build web --release \
     --base-href=/record/ \
     --dart-define=API_BASE_URL=http://<SERVER_IP>/record
   scp -r build/web/* ubuntu@<SERVER_IP>:/opt/record_myself/record/
   ```

## 升级

```bash
cd /opt/record_myself
./venv/bin/pip install -r requirements.txt -i https://mirrors.aliyun.com/pypi/simple/
./venv/bin/alembic upgrade head
sudo systemctl restart record
```

前端重新构建上传 `record/` 目录即可（Nginx 无需 reload）。

## 备份（建议加 cron）

```bash
# 每天 03:30
30 3 * * * sudo -u postgres pg_dump record | gzip > /home/ubuntu/backups/record-$(date +\%F).sql.gz
```

## 排障

```bash
journalctl -u record -n 100 --no-pager
curl -s http://127.0.0.1:8000/readyz
curl -sI http://<SERVER_IP>/record/
```
