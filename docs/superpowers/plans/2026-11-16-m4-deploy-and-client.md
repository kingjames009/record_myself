# M4（下）：部署 + 客户端总结/设置 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让服务能一键部署到公网（API 容器 + Caddy 自动 HTTPS + 每日备份），并让客户端能生成/查看周报月报、退出登录。

**Architecture:** `deploy/` 下补齐 Dockerfile、compose 的 `api`/`caddy`/`backup` 服务与备份脚本；迁移仍在发布步骤手动执行（不在容器 entrypoint）。客户端新增 `SummaryRepository` 与设置页，统计页增加"生成周报"卡片。

**Tech Stack:** Docker Compose / Caddy 2 / postgres:16（pg_dump）/ Flutter + Riverpod。

**前置条件：** M1–M4 上半已合并到 master（后端 132 tests、客户端 39 tests 全绿）；本机 Docker 可用（已有 `deploy/bin`? 以仓库实际为准）。

**目录约定：**
```
deploy/Dockerfile.api
deploy/Caddyfile
deploy/docker-compose.yml        # 在现有 db 基础上增加 api/caddy/backup
deploy/backup/backup.sh
deploy/backup/restore.sh
client/lib/data/summary_repository.dart
client/lib/features/settings/settings_page.dart
```

---

### Task 1: API 镜像 + Caddy + compose 编排

**Files:**
- Create: `deploy/Dockerfile.api`
- Create: `deploy/Caddyfile`
- Modify: `deploy/docker-compose.yml`
- Create: `deploy/README.md`
- Modify: `backend/.env.example`

- [ ] **Step 1: 写 Dockerfile 与 Caddyfile**

`deploy/Dockerfile.api`：
```dockerfile
FROM python:3.13-slim

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

COPY backend/pyproject.toml backend/uv.lock ./
RUN uv sync --frozen --no-dev

COPY backend/app ./app
COPY backend/alembic ./alembic
COPY backend/alembic.ini ./

ENV PATH="/app/.venv/bin:$PATH"
EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```
（构建上下文是仓库根目录，见 compose 的 `context: ..` + `dockerfile: deploy/Dockerfile.api`。）

`deploy/Caddyfile`：
```
{$DOMAIN:localhost} {
    encode gzip
    reverse_proxy api:8000
}
```

- [ ] **Step 2: 改 compose**

`deploy/docker-compose.yml` 在保留 `db` 的同时追加：
```yaml
  api:
    build:
      context: ..
      dockerfile: deploy/Dockerfile.api
    env_file:
      - ../backend/.env
    environment:
      DATABASE_URL: postgresql+asyncpg://postgres:postgres@db:5432/record
    depends_on:
      db:
        condition: service_healthy
    expose:
      - "8000"
    restart: unless-stopped

  caddy:
    image: caddy:2
    ports:
      - "80:80"
      - "443:443"
    environment:
      DOMAIN: ${DOMAIN:-localhost}
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - caddy_data:/data
      - caddy_config:/config
    depends_on:
      - api
    restart: unless-stopped

  backup:
    image: postgres:16
    environment:
      PGHOST: db
      PGUSER: postgres
      PGPASSWORD: postgres
      PGDATABASE: record
      BACKUP_INTERVAL_SECONDS: ${BACKUP_INTERVAL_SECONDS:-86400}
      BACKUP_RETENTION_DAYS: ${BACKUP_RETENTION_DAYS:-14}
    volumes:
      - ./backup:/scripts:ro
      - ./backups:/backups
    entrypoint: ["/bin/sh", "/scripts/backup.sh"]
    depends_on:
      db:
        condition: service_healthy
    restart: unless-stopped
```
并在 `volumes:` 下追加 `caddy_data:`、`caddy_config:`。

- [ ] **Step 3: 写部署说明**

`deploy/README.md`：
```markdown
# 部署（M4）

## 首次部署

1. 准备 `backend/.env`（至少 `JWT_SECRET` 32+ 字符；可选 `LLM_API_KEY`、`RESEND_API_KEY`、`DOMAIN`）。
2. 启动数据库并执行迁移：
   ```bash
   docker compose up -d db
   docker compose run --rm api alembic upgrade head
   ```
3. 启动全部服务：
   ```bash
   DOMAIN=your.domain.com docker compose up -d --build
   ```

## 注意

- 迁移只在发布步骤执行，不放进容器 entrypoint（避免多实例竞争）。
- HTTPS 由 Caddy 自动申请证书，需要 80/443 可访问、域名解析到本机。
- 没有域名时 `DOMAIN=localhost` 只提供本地 HTTP。
- 备份写入 `deploy/backups/`，默认每天一次、保留 14 天。
```

`backend/.env.example` 追加：
```
DOMAIN=localhost
BACKUP_INTERVAL_SECONDS=86400
BACKUP_RETENTION_DAYS=14
```

- [ ] **Step 4: 验证 compose 语法与镜像构建**

```
cd deploy
docker compose config -q
docker compose build api
```
Expected: `config -q` 无输出退出 0；`build` 成功。若本机拉取 `ghcr.io/astral-sh/uv` 或 `python:3.13-slim` 超时，记录错误并改用 `docker build --network=host` 重试一次；仍失败则报告 BLOCKED 并附完整错误（不要跳过）。

> 本机 80/443 已被其他容器占用，**不要**执行 `docker compose up caddy`；本步骤只验证配置与镜像构建。

- [ ] **Step 5: 提交**

```bash
git add deploy/Dockerfile.api deploy/Caddyfile deploy/docker-compose.yml deploy/README.md backend/.env.example
git commit -m "feat(deploy): add api image, caddy and compose services"
```

---

### Task 2: 备份与恢复脚本

**Files:**
- Create: `deploy/backup/backup.sh`
- Create: `deploy/backup/restore.sh`
- Modify: `deploy/README.md`

- [ ] **Step 1: 写脚本**

`deploy/backup/backup.sh`：
```sh
#!/bin/sh
set -eu

INTERVAL=${BACKUP_INTERVAL_SECONDS:-86400}
RETENTION_DAYS=${BACKUP_RETENTION_DAYS:-14}
mkdir -p /backups

while true; do
  file="/backups/record-$(date +%Y%m%d-%H%M%S).sql.gz"
  echo "[backup] dumping to $file"
  pg_dump -h "$PGHOST" -U "$PGUSER" -d "$PGDATABASE" | gzip > "$file"
  find /backups -name 'record-*.sql.gz' -mtime +"$RETENTION_DAYS" -delete
  sleep "$INTERVAL"
done
```

`deploy/backup/restore.sh`：
```sh
#!/bin/sh
set -eu

if [ $# -ne 1 ]; then
  echo "usage: restore.sh <dump.sql.gz>" >&2
  exit 1
fi

gunzip -c "$1" | psql -h "$PGHOST" -U "$PGUSER" -d "$PGDATABASE"
```

- [ ] **Step 2: 本机验证"备份 → 恢复到临时库"**

> Windows 上不要用主机管道重定向二进制（PowerShell `>` 会写 UTF-16），改在数据库容器内部完成：

```
cd deploy
docker compose up -d db
docker compose exec -T db sh -c 'pg_dump -U postgres -d record | gzip > /tmp/record-test.sql.gz'
docker compose exec -T db createdb -U postgres record_restore_test
docker compose exec -T db sh -c 'gunzip -c /tmp/record-test.sql.gz | psql -U postgres -d record_restore_test'
docker compose exec -T db psql -U postgres -d record_restore_test -c "\dt"
docker compose exec -T db dropdb -U postgres record_restore_test
docker compose exec -T db rm -f /tmp/record-test.sql.gz
```
Expected: 恢复后 `\dt` 能看到 users/entries/activities/summaries 等表；最后清理临时库与临时文件。

- [ ] **Step 3: 文档**

`deploy/README.md` 增加「备份与恢复」：
- 备份在 `deploy/backups/`，默认每天 03:00 左右（容器启动后每 24h）、保留 14 天；
- 恢复命令：
  ```bash
  gunzip -c backups/record-20260101-030000.sql.gz | docker compose exec -T db psql -U postgres -d record
  ```
- 每月至少做一次恢复演练（恢复到临时库并核对行数）。

- [ ] **Step 4: 提交**

```bash
git add deploy/backup deploy/README.md
git commit -m "feat(deploy): add backup and restore scripts"
```

---

### Task 3: 客户端总结卡片

**Files:**
- Create: `client/lib/data/summary_models.dart`
- Create: `client/lib/data/summary_repository.dart`
- Modify: `client/lib/state/providers.dart`
- Modify: `client/lib/features/stats/stats_page.dart`
- Create: `client/test/summary_repository_test.dart`
- Modify: `client/test/stats_page_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/summary_repository_test.dart`：
```dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/api_client.dart';
import 'package:record_myself/data/summary_repository.dart';
import 'package:record_myself/data/token_store.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async => handler(options);
  @override
  void close({bool force = false}) {}
}

void main() {
  test('generates weekly summary', () async {
    final store = InMemoryTokenStore();
    final client = ApiClient(baseUrl: 'http://test', store: store);
    Map<String, dynamic>? body;
    client.dio.httpClientAdapter = _FakeAdapter((options) {
      body = options.data as Map<String, dynamic>;
      return ResponseBody.fromString(
        jsonEncode({
          'period_type': 'week',
          'period_start': '2026-11-16',
          'content': '本周运动 2 次，情绪偏正面。',
          'model': 'deepseek-chat',
          'generated_at': '2026-11-16T12:00:00+00:00',
          'stale': false,
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    });
    final repo = HttpSummaryRepository(client);

    final summary = await repo.generateWeek(DateTime(2026, 11, 16));
    expect(summary.content, contains('运动'));
    expect(body?['period_type'], 'week');
    expect(body?['period_start'], '2026-11-16');
  });
}
```

`client/test/stats_page_test.dart` 追加（fake 需实现新增依赖，见实现）：
```dart
  testWidgets('generates summary from stats page', (tester) async {
    final fake = _FakeStatsRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          statsRepositoryProvider.overrideWithValue(fake),
          summaryRepositoryProvider.overrideWithValue(_FakeSummaryRepository()),
        ],
        child: const MaterialApp(home: StatsPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('generateSummaryButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining('本周运动'), findsOneWidget);
  });
```
`_FakeSummaryRepository` 返回固定 `Summary(content: '本周运动 2 次…')`。

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/summary_repository_test.dart
```
Expected: FAIL。

- [ ] **Step 3: 写实现**

`client/lib/data/summary_models.dart`：
```dart
class Summary {
  const Summary({
    required this.periodType,
    required this.periodStart,
    required this.content,
    required this.model,
    required this.generatedAt,
    required this.stale,
  });

  final String periodType;
  final DateTime periodStart;
  final String content;
  final String model;
  final DateTime generatedAt;
  final bool stale;

  factory Summary.fromJson(Map<String, dynamic> json) => Summary(
        periodType: json['period_type'] as String,
        periodStart: DateTime.parse(json['period_start'] as String),
        content: json['content'] as String,
        model: json['model'] as String,
        generatedAt: DateTime.parse(json['generated_at'] as String),
        stale: json['stale'] as bool? ?? false,
      );
}
```

`client/lib/data/summary_repository.dart`：
```dart
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'summary_models.dart';

abstract class SummaryRepository {
  Future<Summary> generateWeek(DateTime weekStart);
  Future<Summary> generateMonth(String month);
}

class HttpSummaryRepository implements SummaryRepository {
  HttpSummaryRepository(this._api);

  final ApiClient _api;

  @override
  Future<Summary> generateWeek(DateTime weekStart) => _generate({
        'period_type': 'week',
        'period_start': DateFormat('yyyy-MM-dd').format(weekStart),
      });

  @override
  Future<Summary> generateMonth(String month) => _generate({
        'period_type': 'month',
        'period_start': '$month-01',
      });

  Future<Summary> _generate(Map<String, dynamic> body) async {
    final json = await _api.post('/api/v1/summaries/generate', data: body);
    return Summary.fromJson(json);
  }
}
```

`providers.dart` 追加：
```dart
final summaryRepositoryProvider = Provider<SummaryRepository>((ref) {
  return HttpSummaryRepository(ref.watch(apiClientProvider));
});
```

`stats_page.dart`：
- 顶部 import summary_models、summary_repository、state/providers（已有）。
- 页面改为 `ConsumerStatefulWidget`（保存 `Summary? _summary`、`bool _generating`），或继续 ConsumerWidget 用一个 `summaryProvider`。为简单用 StatefulWidget：
  - 在 data 列表中加入：
```dart
            FilledButton.icon(
              key: const Key('generateSummaryButton'),
              onPressed: _generating ? null : () => _generateSummary(value.weekStart),
              icon: const Icon(Icons.auto_awesome),
              label: Text(_generating ? '生成中…' : '生成周报'),
            ),
            if (_error != null) Text(_error!),
            if (_summary != null) Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(_summary!.content))),
```
  - `_generateSummary` 调 `ref.read(summaryRepositoryProvider).generateWeek(weekStart)`，失败显示错误（`ApiException.message`）。

- [ ] **Step 4: 测试**

```
cd client
flutter test test/summary_repository_test.dart
flutter test
flutter analyze
```
Expected: 1 + 追加后 41 passed；analyze 无 issue。

- [ ] **Step 5: 提交**

```bash
git add client/lib client/test
git commit -m "feat(client): generate and show weekly summary"
```

---

### Task 4: 设置页（退出登录 + 导出入口）

**Files:**
- Create: `client/lib/features/settings/settings_page.dart`
- Modify: `client/lib/app.dart`
- Modify: `client/lib/features/today/today_page.dart`
- Create: `client/test/settings_page_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/settings_page_test.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/auth_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/features/settings/settings_page.dart';
import 'package:record_myself/state/providers.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository();

  var loggedOut = false;

  @override
  Future<User> login(String email, String password) async => throw UnimplementedError();

  @override
  Future<User> register(String email, String password, String timezone) async => throw UnimplementedError();

  @override
  Future<void> logout() async {
    loggedOut = true;
  }
}

void main() {
  testWidgets('logout calls repository and navigates back', (tester) async {
    var wentLogin = false;
    final fake = _FakeAuthRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(fake)],
        child: MaterialApp(
          home: SettingsPage(onLoggedOut: () => wentLogin = true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logoutButton')));
    await tester.pumpAndSettle();

    expect(fake.loggedOut, isTrue);
    expect(wentLogin, isTrue);
  });
}
```

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/settings_page_test.dart
```
Expected: FAIL。

- [ ] **Step 3: 写实现**

`client/lib/features/settings/settings_page.dart`：
```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../state/providers.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, required this.onLoggedOut});

  final VoidCallback onLoggedOut;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _busy = false;

  Future<void> _logout() async {
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).logout();
      widget.onLoggedOut();
    } catch (error) {
      final message = error is ApiException ? error.message : '退出失败，请重试';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('记一下'),
            subtitle: Text('一句话记录，自动整理成日/周/月统计'),
          ),
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('隐私'),
            subtitle: Text('数据只用于你自己的统计；解析由第三方模型服务完成'),
          ),
          ListTile(
            key: const Key('logoutButton'),
            leading: const Icon(Icons.logout),
            title: const Text('退出登录'),
            onTap: _busy ? null : _logout,
          ),
        ],
      ),
    );
  }
}
```

`app.dart` 增加 `/settings` 路由：
```dart
        GoRoute(
          path: '/settings',
          builder: (context, state) => SettingsPage(onLoggedOut: () => context.go('/login')),
        ),
```
`today_page.dart` 的 AppBar 加一个设置入口（`actions` 里再加 IconButton 跳 `/settings`，import go_router 已有）。

- [ ] **Step 4: 测试**

```
cd client
flutter test test/settings_page_test.dart
flutter test
flutter analyze
```
Expected: 1 + 全量 42 passed；analyze 无 issue。

- [ ] **Step 5: 提交**

```bash
git add client/lib client/test
git commit -m "feat(client): add settings page with logout"
```

---

### Task 5: 文档 + 全量验证

**Files:**
- Modify: `deploy/README.md`
- Modify: `client/README.md`

- [ ] **Step 1: 文档**

`client/README.md` 增加：统计页"生成周报"按钮、设置页（退出登录）。
`deploy/README.md` 补充：构建/启动/迁移/备份恢复/HTTPS/升级回滚。

- [ ] **Step 2: 全量验证**

```
cd backend
uv run pytest -q          # 期望 132 passed
cd ../client
flutter analyze           # 无 issue
flutter test              # 期望 42 passed
cd ../deploy
docker compose config -q  # 无输出
```

- [ ] **Step 3: 提交**

```bash
git add deploy/README.md client/README.md
git commit -m "docs: document deployment and client settings"
```

---

## 验收清单（M4 下半）

- [ ] `docker compose config -q` 通过；`api` 镜像可构建
- [ ] compose 有 db/api/caddy/backup 四个服务，Caddy 反代 api:8000
- [ ] 备份脚本可产出 gz 文件，并成功恢复到临时库
- [ ] 客户端统计页可生成并展示周报，失败有提示
- [ ] 设置页可退出登录并回到登录页
- [ ] 后端 132 tests、客户端 42 tests 全绿
