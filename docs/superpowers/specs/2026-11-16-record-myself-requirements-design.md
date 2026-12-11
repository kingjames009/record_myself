# 一句话日记录 · 需求规格说明

- 文档版本：v0.4（草稿，待评审）
- 日期：2026-11-16
- 状态：待用户确认
- 关联项目：`record_myself`（暂定名，客户端可显示为「记一下」）
- 本版变更：一次输入默认生成一条活动（"为主/偶尔"等主次形式不拆条），新增 `components` / `outcomes` / `intensity` 字段与拆分判定规则

---

## 1. 背景与目标

### 1.1 背景

日常想记录「今天做了什么」，但传统日记/时间管理工具要求用户填表单（选分类、填起止时间、写标签），摩擦太大，坚持不下来。

本工具把输入成本压到最低：**用户随口写一句话**（例："我刚跑步了，感觉很不错"），由后端调用大模型自动理解内容，解析成结构化活动记录并存入 PostgreSQL，之后自动生成日/周/月的统计与总结，帮助用户看清自己的行为模式——做得好的和做得差的都记录下来，不评判，只呈现。

同时，工具要能记录**「没做某事」的克制**（例："今天早上起床没玩手机"）。这类记录不是「没发生」就丢弃，而是作为一次自律行为被统计，并和同一行为的"做了"形成对照，例如"玩手机：这周忍住了 3 次、实际玩了 2 次"。

### 1.2 产品目标

1. **3 秒记录**：打开 App → 输入一句话 → 发送，无需分类、无需选时间。
2. **AI 结构化**：一次输入默认生成 1 条活动（必要时可拆出多条），每条带时间、内容、分类、时长、情绪、倾向，以及"做了 / 没做"与归一化的行为对象。
3. **可统计**：按日/周/月聚合出时间去向、行为分布、情绪趋势、自律与未完成次数，并能对比同一行为的"做了 vs 忍住"。
4. **可解读**：AI 生成结构化复盘（本周变化、一正一负两个模式、一条建议），回答"我这周到底干了什么、状态怎么样、下周该改什么"。

### 1.3 成功标准（可测量）

| 指标 | 目标 | 测量方法 |
| --- | --- | --- |
| 记录延迟 | 从发送到活动出现在时间线，P95 ≤ 8s | 客户端埋点（发送时刻 → 响应时刻） |
| 解析成功率 | ≥ 97% | 服务端统计 `status=parsed / (parsed+failed)`，分母 ≥ 200 条 |
| 分类准确率 | 错误率 < 10% | 每月抽 30 条，人工核对分类与时间，错 ≤ 3 条 |
| 否定识别准确率 | ≥ 90% | 维护 50 条否定测试集（自建），每次改提示词全量回归 |
| 统计一致性 | 日视图数字 = 周/月汇总的对应部分 | 自动化测试：同一数据分别调日/周/月接口比对 |
| 用户留存 | 第 7 天仍有记录行为的用户 ≥ 30% | 服务端按日活跃统计（M4 后观察） |

> 说明：指标在 M4 上线后开始正式统计，开发期用测试数据与人工样本核对。

---

## 2. 目标用户与核心场景

### 2.1 用户

- **多用户产品**：部署在公网服务器，支持注册登录，用户之间数据完全隔离。
- 典型用户：想低成本记录生活、复盘行为模式的人；手机为主。

### 2.2 核心场景

| 编号 | 场景 | 流程 |
| --- | --- | --- |
| S1 | 随手记一笔 | 打开 App → 输入"下午跟客户开了两小时会，有点累" → 发送 → 看到解析出的活动卡片 → 确认 |
| S2 | 补记过去 | 输入"昨天上午去健身房练了腿" → AI 解析出发生时间为昨天上午 → 落入昨天的时间线 |
| S3 | 修正错误 | 发现 AI 把"开会"归到"生活"，点开记录改成"工作"，或直接改原文重新解析 |
| S4 | 每日复盘 | 打开日视图，看当天时间线、分类占比、情绪曲线、日报 |
| S5 | 每周/每月复盘 | 切到周/月视图，看趋势、Top 行为、自律与未完成、AI 周报/月报 |
| S6 | 找回记录 | 在时间线上下滚动/按日期跳转，查看某天的全部原始输入与解析结果 |
| S7 | 记录克制 | 输入"今天早上起床没有玩手机" → AI 识别为"没做"事件：行为对象=玩手机、分类=休息娱乐、倾向=正面 → 计入当日自律次数；周报里显示"玩手机：忍住 1 次" |
| S8 | 忘记密码 | 在登录页点"忘记密码" → 填邮箱 → 收重置邮件 → 点链接设新密码 → 用新密码登录 |
| S9 | 发现重复 | 时间线上两条疑似重复的记录被标出"可能重复" → 用户选择合并，统计立即修正 |

---

## 3. 术语

| 术语 | 含义 |
| --- | --- |
| 条目（Entry） | 用户输入的一条原始语句，保存原文及解析状态 |
| 活动（Activity） | 由一条条目解析出的一条结构化行为记录，是统计的最小单位 |
| 分类（Category） | 活动的固定大类：运动、工作、学习、生活、社交、休息娱乐、健康、其他 |
| 时段（Time of Day） | 模糊时间的粒度：morning / afternoon / evening / night / unknown |
| 倾向（Valence） | AI 对该行为倾向的判断：正面 / 中性 / 负面，用户可修正 |
| 情绪（Mood） | 活动发生时/之后的感受，含分值（-2 ~ +2）与标签（如"很不错""有点累"） |
| 行为对象（Behavior Key） | 归一化后的行为短语，如"玩手机""跑步""健身"；同一行为的不同表述归到同一 key |
| 行为发生（Behavior Kind） | `did`=做了某事；`did_not`=没做/忍住/避免了某事 |
| 自律（Self-control） | `did_not` + 正面倾向 + 满足"抗诱惑/坚持/戒断"语义的活动（判定见 FR-INPUT-13） |
| 未完成（Missed） | `did_not` + 负面倾向，且用户表达该做没做/遗憾/自责 |
| 重复记录 | 同一用户、同一 `behavior_key`、同一天、时段不重叠的两条活动，可能重复计数 |
| 主次形式（Components） | 一条活动内部的多种形式及权重：main / secondary / occasional |
| 事后状态（Outcomes） | 活动结束后用户描述的身心状态（如"神清气爽""头脑清醒"） |
| 强度（Intensity） | 活动的体力/精神投入程度：low / medium / high / unknown |
| 总结（Summary） | 针对某个日/周/月由 AI 生成的结构化文字复盘，带缓存与版本 |

---

## 4. 范围

### 4.1 本期范围（M1–M4）

- 账号：邮箱 + 密码注册、登录、登出、JWT、邮箱验证、忘记密码/重置
- 一句话输入 → AI 解析 → 结构化存储（含"没做/忍住"类否定行为）
- 解析结果展示、编辑、删除、重新解析、重复合并、回收站
- 日视图（时间线 + 分类统计 + 情绪 + 自律 + 日报）
- 周视图、月视图（趋势 + 分类占比 + 情绪 + 自律/未完成 + 行为对比 + AI 周报/月报）
- 结构化 AI 总结（本周 vs 上周、一正一负、一条建议）
- JSON 全量导出（合规与备份需要）
- 服务端部署（Docker Compose：PostgreSQL + API + 反向代理/HTTPS + 监控 + 备份）
- 基础设置（时区、修改密码、邮箱验证状态、退出登录、账号注销）

### 4.2 明确不做（本期，且不承诺时间）

| 不做项 | 理由 / 说明 |
| --- | --- |
| 全文搜索 | 已确认本期不做；全量导出的 JSON 可离线搜。后续若做，用 `pg_trgm` 或 `ILIKE` |
| 快捷记录入口（桌面小组件、快捷指令、分享扩展） | 本期记录流程只在 App 内；因此"3 秒记录"不含"从桌面打开 App"的时间，作为已知体验缺口记录 |
| 语音输入、拍照/图片附件 | — |
| 离线记录与冲突合并 | 弱网直接失败提示重试，草稿保留在输入框 |
| 定时提醒/推送、连续打卡等激励 | 已知留存风险，见第 11 节；M5 再评估 |
| 社交分享、好友、排行榜 | — |
| 多语言 | 仅中文界面；解析支持中英混输但不保证准确 |
| 第三方登录、手机号验证码 | — |
| 目标/习惯管理（"每周运动 3 次"的达成度） | 不做目标体系；自律与未完成仅按单条记录统计 |
| 自定义分类 | 固定 8 类，用户可改归属不可新增 |

> 边界原则：先把「一句话 → 结构化 → 统计可信」这条主链路做扎实，其它一律后置。

---

## 5. 功能需求

需求编号规则：`FR-<模块>-<序号>`，每条附验收标准。

### 5.1 账号与认证（FR-AUTH）

| 编号 | 需求 | 验收标准 |
| --- | --- | --- |
| FR-AUTH-1 | 邮箱 + 密码注册 | 邮箱格式校验、密码 ≥ 8 位；注册成功即返回登录态；重复邮箱返回 409 且提示明确；注册后发送验证邮件 |
| FR-AUTH-2 | 登录 | 正确凭据返回 access + refresh token；错误凭据统一返回"邮箱或密码错误"，不泄露账号是否存在 |
| FR-AUTH-3 | 自动续期 | access token 过期后，客户端用 refresh token 静默换取新 token，用户无感；refresh token 轮换，旧的立即作废 |
| FR-AUTH-4 | 登出 | 服务端作废 refresh token，客户端清除本地凭据 |
| FR-AUTH-5 | 数据隔离 | 任何接口都不能读到、改到其他用户的数据；跨用户访问返回 404（不泄露存在性） |
| FR-AUTH-6 | 限流 | 登录每 IP 5 次/分钟；注册每 IP 3 次/天；普通接口每用户 60 次/分钟；超限返回 429 且带 `Retry-After` |
| FR-AUTH-7 | 注销账号 | 二次确认并输入密码；删除账号及其全部条目、活动、总结、令牌；操作不可恢复 |
| FR-AUTH-8 | 邮箱验证 | 注册后 24 小时内可点邮件链接验证；未验证可登录但 API 对写操作限制为每天 5 条；验证后可重发（每 10 分钟 1 次） |
| FR-AUTH-9 | 忘记密码 | 输入邮箱 → 恒返回 202（不泄露是否存在）→ 若存在则发重置邮件（1 小时有效、一次性）→ 重置成功后作废该用户全部 refresh token，强制重新登录 |
| FR-AUTH-10 | 令牌与会话安全 | refresh token 存哈希；检测到已作废 token 被重放时，作废该用户该设备族的全部 token；数据库泄露也不可直接使用令牌 |

### 5.2 一句话输入与 AI 解析（FR-INPUT）

| 编号 | 需求 | 验收标准 |
| --- | --- | --- |
| FR-INPUT-1 | 输入框 | 多行文本，支持 1–500 字；空内容不可发送；发送按钮提交，输入过程不丢失草稿 |
| FR-INPUT-2 | 一键记录 | 发送后立即展示"解析中"，无需用户选择分类/时间 |
| FR-INPUT-3 | 一次输入 = 一个条目，默认一条活动 | 每次输入视为一次记录（日视图一张卡片）；默认只生成 1 条活动，"以散步为主、偶尔跑几步"这类主次形式不拆条，记入 `components`；仅当满足 FR-INPUT-20 的拆分条件时才生成多条活动 |
| FR-INPUT-4 | 相对时间理解 | 能理解"昨天/前天/上周三/上午/刚才/两小时前"等；结合用户时区；时间缺失时按 5.5.1 的时间锚点规则处理（无任何时间词取输入时刻；只有日期取当天 12:00） |
| FR-INPUT-5 | 结构化输出 | 每条活动包含：发生时间、时段、标题（≤ 40 字）、分类、标签、细节、时长（可空）、情绪（分值 + 标签）、倾向、行为发生（did / did_not）、行为对象（behavior_key）、是否琐事（is_trivial）、主次形式（components）、事后状态（outcomes）、强度（intensity）；字段约束由后端校验，非法数据不得入库 |
| FR-INPUT-6 | 原文保留 | 每条条目完整保留用户原句；活动与条目关联，可反查原句 |
| FR-INPUT-7 | 失败降级 | LLM 超时（> 20s）、报错、返回非法 JSON 时：条目以 `failed` 状态保存原文，UI 明确提示并提供"重试解析"；不得静默丢弃用户输入 |
| FR-INPUT-8 | 空活动 | 语句与行为无关（如"今天天气不错"）时允许 0 条活动，UI 说明"未识别到具体活动"，原文仍保留 |
| FR-INPUT-9 | 幂等 | 同一客户端重复提交（网络重试）不产生重复条目；客户端每次提交带唯一 request_id；重复提交返回 200 + 已存在的条目（不是 409、不重复扣费） |
| FR-INPUT-10 | 否定与"没做"识别 | 能正确解析"没玩手机 / 没去健身 / 忍住没点外卖 / 没熬夜 / 戒了烟"等否定表述，必须输出 `did_not`；严禁把"没玩手机"解析成"玩了手机"；"没跑步"与"跑步"是两条不同的记录 |
| FR-INPUT-11 | 行为对象归一化 | 每条活动给出 behavior_key（≤ 20 字）；同一行为的不同说法归到同一 key（"刷手机/玩手机/看短视频"→"玩手机"；"去健身房练腿/撸铁"→"健身"），保证"做了 vs 忍住"能按同一行为对比 |
| FR-INPUT-12 | 否定事件的倾向 | `did_not` 的 valence 不能一律记正面：忍住且用户满意 → positive；想做/该做却没做、表达遗憾或自责 → negative；中性陈述 → neutral |
| FR-INPUT-13 | 自律判定阈值 | 只有满足"抗诱惑/坚持/戒断"语义（忍住、坚持、没有像平时那样、戒了、没碰）且用户表达认可时，才计入自律；纯事实陈述（"今天没出门"）、本来就不做的事、与用户无关的否定（"今天没下雨"）记为中性，不进入自律率分子 |
| FR-INPUT-14 | 计划与事实区分 | "明天要跑步""周末打算去爬山"是计划而非已发生，本期不生成活动（原文保留，UI 提示"这是计划，完成后再记"）；不得把计划记成 `did` 并计入统计 |
| FR-INPUT-15 | 语言与符号 | 支持中英混输（如"跑了个 run"），不保证准确；纯英文按同规则解析；emoji 与颜文字忽略不影响结果；超长（> 500 字）由客户端拦截 |
| FR-INPUT-16 | 细节不得编造 | `detail` 只能重组原文信息，不得新增事实；原文没说的时长、距离、次数一律填 NULL（"两小时"可换算为 120 分钟，"早上"不可换算为具体分钟）；估算信息不得写入 `detail` |
| FR-INPUT-17 | 时段粒度 | 只有模糊时段时（早上/下午/晚上/夜里），`time_of_day` 取对应值，`occurred_at` 取时段中点（morning 08:00、afternoon 14:00、evening 19:00、night 23:00），`time_precision=period`，UI 只显示时段不显示分钟；有明确时间时 `time_of_day=exact`、`time_precision=minute`；只有日期（"今天/昨天"）时 `time_of_day=unknown`、`time_precision=day`、`occurred_at` 取当天 12:00 |
| FR-INPUT-18 | 提示词版本 | 每次解析记录使用的提示词版本号（`prompt_version`）与模型名，用于质量追踪与批量重跑 |
| FR-INPUT-19 | 琐事记录阈值 | 起床/洗漱/吃饭/通勤这类日常，仅在带信息量时记为活动（如"7 点起床""没吃早饭"）；"起床了"这类无信息量陈述不单独生成活动；AI 判定的琐事活动标记 `is_trivial=true`，用户可手动补记与修改该标记 |
| FR-INPUT-20 | 拆分例外条件 | 只有同时满足"不同行为 + 可分开计量"才拆多条：①不同分类的独立行为（"上午开会两小时，下午跑步 5 公里" → 2 条）；②`did` 与 `did_not` 混在一句（"起床没玩手机" → 2 条：起床 + 没玩手机）；③明确分段且各有自己时长（"先散步 30 分钟，又慢跑 10 分钟" → 2 条）。其余情况一律 1 条，拆条不得重复计量同一段时间 |
| FR-INPUT-21 | 主次形式（components） | "以…为主 / 偶尔 / 顺便 / 中间"是同一活动内部的形式与主次，记入 `components`（`{label, role}`，role ∈ main / secondary / occasional），**不拆条**；≤ 5 项、每项 ≤ 10 字；原文没给各形式时长时不得填分钟数 |
| FR-INPUT-22 | 事后状态（outcomes） | "回来之后/感觉/整个人"描述的是活动结束后的身心状态，记入 `outcomes`（≤ 3 个、每个 ≤ 10 字，只能来自原文），不另生成活动；`mood_label` 取其中一个作为主标签用于展示 |
| FR-INPUT-23 | 强度（intensity） | 按主形式判断强度：散步/拉伸/家务 = low；慢跑/球类/骑行 = medium；力量训练/高强度间歇/长距离跑 = high；判断不了 = unknown；混合形式取主形式的强度 |

### 5.3 解析结果展示与修正（FR-EDIT）

| 编号 | 需求 | 验收标准 |
| --- | --- | --- |
| FR-EDIT-1 | 结果卡片 | 发送成功后展示解析出的活动卡片（时间/时段、标题、分类、标签、情绪），可折叠查看原文 |
| FR-EDIT-2 | 改分类/时间/字段 | 点开活动可编辑分类、标题、发生时间、时段、时长、标签、情绪、倾向、主次形式、事后状态、强度；保存即刻生效并影响统计 |
| FR-EDIT-3 | 改原文重解析 | 可编辑条目原文并"重新解析"；确认后 AI 生成的活动被替换；**手动创建（`source=manual`）的活动不被替换**；替换前列出将被删除的活动数量供确认 |
| FR-EDIT-4 | 删除 | 可删除单条活动；删除条目则级联删除其活动；删除进入回收站（7 天），可恢复 |
| FR-EDIT-5 | 手动补记 | 允许手动新增一条活动（不经过 AI），用于 AI 未识别的补充；手动活动可填时长，`did_not` 活动禁填时长 |
| FR-EDIT-6 | 操作可追溯 | 活动记录 `source`（ai / manual）、`prompt_version`、`version`、`updated_at`；编辑后重新统计立即一致 |
| FR-EDIT-7 | 并发编辑 | 编辑时带 `If-Match: <version>`；版本不一致返回 409 并附当前数据，避免"后写覆盖先写" |
| FR-EDIT-8 | 回收站 | 删除的条目与活动保留 7 天；期间可恢复（恢复到原位置）；7 天后定时任务物理删除；回收站不计入任何统计 |
| FR-EDIT-9 | 重复合并 | 同一天同一 `behavior_key` 且时间不重叠的两条活动标记"可能重复"；用户可合并为一条（保留较早时间或用户选择的时间，时长取较大值），被合并项进回收站 |
| FR-EDIT-10 | 时长输入约束 | `did_not` 活动的时长输入框禁用；`duration_minutes` 限 1–1440；`time_of_day` 非 exact 时，时间编辑器只允许选时段 |

### 5.4 日视图（FR-DAY）

| 编号 | 需求 | 验收标准 |
| --- | --- | --- |
| FR-DAY-1 | 时间线 | 按发生时间倒序展示当天全部活动，显示时间/时段、标题、分类色点、情绪；点击进入详情 |
| FR-DAY-2 | 原始输入折叠 | 时间线可按"原始句子"分组查看，展开显示该句解析出的活动 |
| FR-DAY-3 | 分类统计 | 当天各分类的活动次数与总时长（仅 `did`；有时长的求和，无时长的不计入时长、单独显示次数；`did_not` 不计入分类） |
| FR-DAY-4 | 情绪趋势 | 当天各活动的情绪分值按时间排列成曲线/点图；无情绪数据时显示空态 |
| FR-DAY-5 | 日报 | 当天 ≥ 2 条活动时可生成 AI 日报（按需，见 5.6） |
| FR-DAY-6 | 空态 | 当天无记录时展示引导文案与输入框，而非空白页 |
| FR-DAY-7 | "没做"事件展示 | 时间线上 `did_not` 活动以区别样式展示（灰色/虚线卡片 + "忍住"或"未做"角标），不参与时长统计，但仍可点开编辑 |
| FR-DAY-8 | 当日自律 | 日视图显示当天自律次数与未完成次数（如"自律 1 次：没玩手机"），点击跳到对应记录 |
| FR-DAY-9 | 时段展示 | 非 exact 的活动只显示"早上/下午/晚上/夜里"，不显示具体分钟；排序按 `occurred_at` |
| FR-DAY-10 | 疑似重复提示 | 当天存在疑似重复时，时间线顶部出现轻提示"发现 1 组可能重复的记录"，点开可合并 |
| FR-DAY-11 | 琐事折叠 | 当天 `is_trivial=true` 的活动（起床/洗漱/吃饭/通勤）默认折叠为"N 条日常"，可展开；折叠只影响展示，不影响统计与排序 |

### 5.5 周视图与月视图（FR-STATS）

| 编号 | 需求 | 验收标准 |
| --- | --- | --- |
| FR-STATS-1 | 周期切换 | 周视图默认本周（周一为起始，按用户时区），月视图默认本月；可左右切换上一周期 |
| FR-STATS-2 | 按天趋势 | 周视图显示每天的活动次数与分类构成（堆叠柱，仅 `did`）；月视图显示每天的活跃度（有记录的天数占比，仅 `did`）；`did_not` 以独立标记（如空心点）叠加显示 |
| FR-STATS-3 | 分类占比 | 周期内各分类的次数与时长占比（环形/条形图）；口径只统计 `did`，`did_not` 不计入分类占比 |
| FR-STATS-4 | 情绪趋势 | 周期内按天平均情绪分值折线；标注最好/最差的一天 |
| FR-STATS-5 | Top 行为 | 周期内出现次数最多的标签与标题 Top 5（仅 `did`）；标签按归一化后统计（复用 behavior_key 的归一化表） |
| FR-STATS-6 | 倾向对比 | 周期内正面/中性/负面活动的数量与占比（`did` 与 `did_not` 都计入） |
| FR-STATS-7 | AI 周报/月报 | 基于统计与原文生成文字总结，按周期缓存（结构见 5.6） |
| FR-STATS-8 | 一致口径 | 日视图数字与周/月视图汇总必须一致（同一时区、同一数据源、同一公式） |
| FR-STATS-9 | 自律与未完成统计 | 周期内 `did_not` 活动单独统计：自律次数（did_not + 正面 + 满足判定）与未完成次数（did_not + 负面），给出按天分布与自律率 |
| FR-STATS-10 | 同行为对比 | 按 behavior_key 聚合，并列展示"做了 N 次 / 忍住 M 次"（如"玩手机：实际 2 次、忍住 3 次"），点击可下钻到具体记录；不做净额相减 |
| FR-STATS-11 | 环比 | 周报/月报数据中提供与上一周期的对比（活动数、分类时长、自律次数、情绪均值），AI 总结必须引用该对比 |
| FR-STATS-12 | 形式与强度分布 | 按 `components` 统计周期内各形式出现次数（如散步 3 次、跑步 2 次，不重复计时长）；按 `intensity` 统计强度分布；可选"运动量" = Σ(时长 × 强度系数) |
| FR-STATS-13 | 状态词频 | 周期内 `outcomes` 的词频 Top 5，供 AI 总结的"状态"段落引用 |

#### 5.5.1 统计口径定义（所有视图共用）

- **周期边界**：按用户时区计算。日 = 当天 00:00–24:00；周 = 周一 00:00 起 7 天；月 = 1 号 00:00 起至次月 1 号。
- **时间归属**：按 `occurred_at` 换算到用户时区后归入周期；跨天记录归入其发生时间所在的那一天（"昨晚 23:30"归入昨天）。
- **时间锚点**：`occurred_at` 是排序与归属锚点，不代表精确发生时刻。明确时间 → 精确到分钟；只有时段 → 取时段中点；只有日期 → 当天 12:00；完全无时间词 → 取输入时刻。UI 根据 `time_of_day` 决定显示"14:30 / 下午 / 今天 / 记录时间"。
- **活跃度**：周期内存在 ≥ 1 条 `did` 的日期数 / 周期天数（月视图另显示活动总数）。
- **分类次数/时长**：仅 `did`；时长 = Σ`duration_minutes`（空值不计）；`is_concurrent=true` 的活动在"实际占用时长"中按时间区间合并计算，在"分类时长"中仍按各自时长计入（两者都展示，口径标注清楚）。
- **情绪均值**：只对 `mood_score` 非空的活动取算术平均（按活动加权，不按天平均）；当天无情绪数据时显示"—"，不参与周/月均值。
- **自律率**：自律次数 ÷（自律次数 + 未完成次数）；分母为 0 时显示"—"；不把中性 `did_not` 放进分母。
- **倾向分布**：`did` + `did_not` 全计入。
- **同行为对比**：按 `behavior_key` 分组，`did` 与 `did_not` 次数并列，不做净额。
- **重复处理**：默认不去重（重复记录照常计入），但 UI 提示疑似重复，用户合并后以合并结果为准；回收站中的数据不计入。
- **活动数 vs 条目数**：统计一律用活动数（活动是统计最小单位）；一次输入通常 1 条，满足拆分条件时 N 条，拆条条件已排除重复计量。
- **components**：不参与活动次数与时长（避免同一段时间重复计）；只用于"运动形式分布"（如散步 3 次、跑步 2 次）。
- **intensity**：用于"运动强度分布"；如需"运动量"用 `时长 × 强度系数`（low 1.0 / medium 1.5 / high 2.0，仅运动类）。
- **outcomes**：只用于状态词频与 AI 总结引用，不计入情绪均值（情绪趋势仍只看 `mood_score`）。
- **一致性**：日/周/月接口共用同一个 SQL 聚合层，禁止各视图各写一套公式。

### 5.6 AI 总结（FR-SUM）

| 编号 | 需求 | 验收标准 |
| --- | --- | --- |
| FR-SUM-1 | 按需生成 | 用户点击"生成日报/周报/月报"时调用；生成中显示进度，完成后展示 |
| FR-SUM-2 | 缓存 | 同一用户 + 周期 + 周期起始日只保留一份最新总结；再次进入直接读缓存，不重复计费 |
| FR-SUM-3 | 结构化内容 | 固定四段：① 本期概况（活动数/自律/未完成/情绪均值）；② 与上期对比（3 个数字的变化）；③ 一正一负两个值得注意的模式（必须引用具体记录，注明日期）；④ 一条下周可执行的建议。全文 200–400 字，避免评价性说教 |
| FR-SUM-4 | 数据不足 | 周期内活动数 < 2 时提示"数据太少，先多记几句吧"，不调用大模型（与 FR-DAY-5 一致） |
| FR-SUM-5 | 可追溯 | 总结记录所用模型、提示词版本、生成时间、输入/输出 token 数；数据更新后读取时返回 `stale=true` 并提示"数据已更新，可重新生成" |
| FR-SUM-6 | 快速重生成 | 强制重生成（`force=true`）覆盖旧总结，仍受每周期每天 10 次的限制，防止刷接口烧钱 |

### 5.7 设置（FR-SET）

| 编号 | 需求 | 验收标准 |
| --- | --- | --- |
| FR-SET-1 | 时区 | 默认跟随设备，可手动指定；修改后立即按新时区重新计算"今天"与统计 |
| FR-SET-2 | 修改密码 | 需验证旧密码；成功后作废其他设备 refresh token（当前设备保留登录） |
| FR-SET-3 | 服务地址 | 客户端可配置后端地址（便于自托管/换域名），保存前做连通性检查 |
| FR-SET-4 | 关于 | 显示版本号、隐私说明（数据仅用于本人统计、不对外展示；AI 解析由第三方模型服务完成） |
| FR-SET-5 | 数据导出 | 可导出当前账号全部数据为 JSON（条目、活动、总结、账号基本信息），文件直接在设备生成/下载；导出不经过 AI，不产生费用 |
| FR-SET-6 | 账号安全 | 显示邮箱验证状态与最后登录时间；未验证时可重发验证邮件；可查看并退出其他设备 |
| FR-SET-7 | 回收站入口 | 设置页提供回收站入口，显示剩余保留天数，可恢复或立即清空 |

### 5.8 客户端界面（FR-UI）

- 页面：登录/注册、忘记密码、今日（默认首页，含底部常驻输入框）、日详情、周视图、月视图、设置、账号安全、活动编辑、回收站。
- 视觉：深色/浅色跟随系统；分类用固定色板区分；`did_not` 用灰色/虚线样式；中文文案。
- 卡片：一次输入一张卡片，主标题是活动标题，副标题显示"散步为主 · 偶尔跑步"与状态标签（如"神清气爽"）；多个活动时卡片内分组展示。
- 交互：下拉刷新；提交后乐观展示"解析中"占位卡片；失败时原文留在输入框可重发；所有耗时操作有 loading 与失败重试。
- 状态：每个页面必须有空态、加载态、错误态（无网络/服务异常/token 失效）三种明确设计。
- 客户端不直连大模型，不持有模型密钥；所有 AI 调用必须经后端。
- 无障碍：支持系统字体缩放，关键按钮有语义标签，图表有文字替代摘要。

---

## 6. 数据模型（初稿）

> PostgreSQL 16，所有时间字段使用 `timestamptz`；服务端以 UTC 存储，按用户时区换算展示与统计。枚举字段用 CHECK 约束，不引入 PG enum 类型（便于迁移）。

### 6.1 users

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | uuid PK | |
| email | citext UNIQUE NOT NULL | 登录名，统一小写 |
| password_hash | text NOT NULL | Argon2id |
| email_verified_at | timestamptz NULL | 未验证为 NULL |
| timezone | text NOT NULL DEFAULT 'Asia/Shanghai' | IANA 时区 |
| last_login_at | timestamptz NULL | |
| created_at / updated_at | timestamptz | |

### 6.2 email_verification_tokens

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | uuid PK | |
| user_id | uuid FK → users ON DELETE CASCADE | |
| token_hash | text NOT NULL | 仅存哈希 |
| expires_at | timestamptz NOT NULL | 24 小时 |
| used_at | timestamptz NULL | |
| created_at | timestamptz | |

### 6.3 password_reset_tokens

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | uuid PK | |
| user_id | uuid FK → users ON DELETE CASCADE | |
| token_hash | text NOT NULL | 仅存哈希 |
| expires_at | timestamptz NOT NULL | 1 小时 |
| used_at | timestamptz NULL | |
| created_at | timestamptz | |

### 6.4 refresh_tokens

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | uuid PK | |
| user_id | uuid FK → users ON DELETE CASCADE | |
| family_id | uuid NOT NULL | 同一设备族的令牌链，用于重放检测 |
| token_hash | text NOT NULL | 仅存哈希 |
| expires_at | timestamptz NOT NULL | 30 天 |
| revoked_at | timestamptz NULL | |
| revoked_reason | text NULL | `rotated` / `replay` / `logout` / `password_reset` |
| created_at | timestamptz | |

### 6.5 entries（原始输入）

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | uuid PK | |
| user_id | uuid FK → users ON DELETE CASCADE | |
| raw_text | text NOT NULL | 用户原句，1–500 字 |
| request_id | text | 客户端幂等键，`(user_id, request_id)` 唯一 |
| input_at | timestamptz NOT NULL | 服务端接收时刻（不用设备时间，防篡改） |
| client_tz | text | 输入时的设备时区 |
| status | text NOT NULL CHECK | `parsing` / `parsed` / `failed` |
| error_message | text NULL | 失败原因，≤ 200 字且不含原文片段 |
| llm_model | text NULL | 解析所用模型 |
| prompt_version | text NULL | 解析所用提示词版本 |
| parsed_at | timestamptz NULL | |
| deleted_at | timestamptz NULL | 软删除（回收站） |
| created_at / updated_at | timestamptz | |

### 6.6 activities（统计最小单位）

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | uuid PK | |
| entry_id | uuid FK → entries ON DELETE CASCADE | |
| user_id | uuid FK → users ON DELETE CASCADE | 冗余，便于按用户查询与隔离 |
| occurred_at | timestamptz NOT NULL | 发生时间（时段取中点） |
| time_precision | text NOT NULL CHECK | `minute` / `hour` / `period` / `day` |
| time_of_day | text NOT NULL CHECK | `exact` / `morning` / `afternoon` / `evening` / `night` / `unknown` |
| title | text NOT NULL | ≤ 40 字，保留语气（"没玩手机"不写成"玩手机"） |
| behavior_kind | text NOT NULL DEFAULT 'did' CHECK | `did` / `did_not` |
| behavior_key | text NULL | 归一化行为对象（≤ 20 字） |
| category | text NOT NULL CHECK | 8 类之一 |
| tags | text[] NOT NULL DEFAULT '{}' | 自由标签，≤ 5 个，每个 ≤ 12 字 |
| detail | text NULL | 只能来自原文的信息（≤ 200 字） |
| duration_minutes | int NULL | 1–1440；未知为 NULL |
| is_concurrent | boolean NOT NULL DEFAULT false | 是否与其他活动同时发生（如边听播客边跑步） |
| is_trivial | boolean NOT NULL DEFAULT false | 是否日常琐事（起床/洗漱/吃饭/通勤）；日视图默认折叠，统计照常计入 |
| components | jsonb NOT NULL DEFAULT '[]' | 活动内部形式与主次：`[{label, role}]`，role ∈ main / secondary / occasional；≤ 5 项 |
| outcomes | text[] NOT NULL DEFAULT '{}' | 活动后的身心状态（≤ 3 个、每个 ≤ 10 字），只能来自原文 |
| intensity | text NOT NULL DEFAULT 'unknown' CHECK | `low` / `medium` / `high` / `unknown` |
| mood_score | smallint NULL CHECK | -2 ~ +2 |
| mood_label | text NULL | 如"很不错""有点累" |
| valence | text NULL CHECK | `positive` / `neutral` / `negative` |
| source | text NOT NULL CHECK | `ai` / `manual` |
| prompt_version | text NULL | AI 解析版本 |
| version | int NOT NULL DEFAULT 1 | 乐观锁版本号 |
| deleted_at | timestamptz NULL | 软删除 |
| created_at / updated_at | timestamptz | |

分类字典（固定 8 类，AI 只允许选其一，用户可改）：`运动`、`工作`、`学习`、`生活`、`社交`、`休息娱乐`、`健康`、`其他`。每个分类需要一句定义给提示词（如"健康"=就医、作息、身体不适、戒断；"运动"=主动锻炼、体育）。

约束与口径：

- `behavior_kind = 'did_not'` 时 `duration_minutes` 必须为 NULL（触发器或应用层校验）。
- `duration_minutes IS NOT NULL` 只有在原文明确给出时长或可换算时才允许（"两小时"→120；"上午"→NULL）。
- 统计口径：分类次数/时长只统计 `did`；`did_not` 单独进入"自律 / 未完成"与"同行为对比"。
- 同一用户同一 behavior_key 的不同表述会归并（"刷手机""玩手机"），归并结果在 UI 可查看与修正。
- 冗余 `user_id` 用组合外键保证一致：`entries` 上加 `UNIQUE (id, user_id)`，`activities` 外键引用 `(entry_id, user_id)`，数据库层杜绝跨用户串数据。
- 软删除：`deleted_at IS NOT NULL` 的记录不参与任何统计与列表查询（统一过滤条件）。

### 6.7 summaries

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | uuid PK | |
| user_id | uuid FK → users ON DELETE CASCADE | |
| period_type | text NOT NULL CHECK | `day` / `week` / `month` |
| period_start | date NOT NULL | 日=当天；周=周一；月=1 号 |
| content | text NOT NULL | 结构化四段，200–400 字 |
| model | text NOT NULL | |
| prompt_version | text NOT NULL | |
| input_tokens / output_tokens | int NULL | 成本可观测 |
| source_updated_at | timestamptz | 生成时该周期活动的最新更新时间，用于判断 stale |
| generated_at | timestamptz NOT NULL | |
| UNIQUE | (user_id, period_type, period_start) | |

### 6.8 索引

- `activities (user_id, occurred_at DESC) WHERE deleted_at IS NULL`
- `activities (user_id, behavior_key, occurred_at DESC) WHERE deleted_at IS NULL`（做了 vs 忍住对比）
- `entries (user_id, input_at DESC) WHERE deleted_at IS NULL`
- `entries (user_id, request_id)` 唯一
- `refresh_tokens (user_id)`、`refresh_tokens (token_hash)`
- `summaries` 由 UNIQUE 约束覆盖

---

## 7. 接口契约（草案）

统一前缀 `/api/v1`，JSON，Bearer access token；时间统一 ISO 8601 带偏移。

### 7.1 端点

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | `/auth/register` | `{email, password, timezone}` → `{user, access_token, refresh_token}` |
| POST | `/auth/login` | `{email, password}` → `{user, access_token, refresh_token}` |
| POST | `/auth/refresh` | `{refresh_token}` → 新 token 对（旧 token 立即作废） |
| POST | `/auth/logout` | 作废 refresh token |
| POST | `/auth/verify-email` | `{token}` → 202 |
| POST | `/auth/resend-verification` | 已登录调用；限 10 分钟 1 次 |
| POST | `/auth/forgot-password` | `{email}` → 恒 202 |
| POST | `/auth/reset-password` | `{token, new_password}` → 202；作废该用户全部 refresh token |
| GET | `/me` | 当前用户资料 |
| PATCH | `/me` | 改时区 / 改密码（带旧密码） |
| DELETE | `/me` | 注销账号（级联删除） |
| GET | `/export` | 返回 JSON 全量导出（`Content-Disposition: attachment`） |
| GET | `/sessions` | 登录设备列表（设备名、最后活跃、创建时间） |
| DELETE | `/sessions/{id}` | 退出指定设备（作废该 `family_id` 下全部 refresh token） |
| GET | `/trash` | 回收站列表（条目与活动，含剩余保留天数） |
| DELETE | `/trash/{entry_id}` | 立即物理删除某条（不可恢复） |
| POST | `/entries` | `{text, request_id, timezone?}` → `{entry, activities[]}`；同步解析，最长 20s；重复 request_id 返回 200 + 已有数据 |
| GET | `/entries?date=YYYY-MM-DD&limit=20&cursor=` | 某天条目（含活动），默认 20 条、上限 100 |
| GET | `/entries/{id}` | 条目详情 |
| PATCH | `/entries/{id}` | 改原文；原文变化触发重新解析（保留 manual 活动，见 FR-EDIT-3） |
| POST | `/entries/{id}/reparse` | 重新解析；`?confirm=true` 才真正替换 |
| DELETE | `/entries/{id}` | 软删除条目及活动（进回收站） |
| POST | `/entries/{id}/restore` | 从回收站恢复 |
| POST | `/activities` | 手动新增活动 |
| PATCH | `/activities/{id}` | 编辑活动字段，需 `If-Match: <version>` |
| DELETE | `/activities/{id}` | 软删除活动 |
| POST | `/activities/{id}/restore` | 恢复活动 |
| POST | `/activities/merge` | `{primary_id, merge_ids[]}` 合并疑似重复 |
| GET | `/stats/day?date=` | 日统计：时间线（含 did_not 与时段）、分类次数/时长（仅 did）、情绪序列、自律/未完成 |
| GET | `/stats/week?week_start=` | 周统计：按天趋势、分类占比、情绪趋势、Top 标签、倾向、自律/未完成、行为对比、环比 |
| GET | `/stats/month?month=YYYY-MM` | 月统计（同周粒度） |
| GET | `/summaries?period_type=&period_start=` | 读取缓存；`stale` 标记 |
| POST | `/summaries/generate` | `{period_type, period_start, force?}` → 生成/重生成 |
| GET | `/healthz` | 存活检查（不查 DB） |
| GET | `/readyz` | 就绪检查（查 DB） |

### 7.2 通用约定

- **错误格式**：`{code, message, details?}`；`code` 为稳定字符串（见 7.3）。
- **状态码**：创建成功 201，幂等重放返回 200，删除成功 204。
- **幂等**：写接口支持 `Idempotency-Key` / `request_id`；重复提交返回原结果 200。
- **并发**：`PATCH` 类接口要求 `If-Match`，版本不匹配返回 409 + 当前实体。
- **分页**：`limit` 默认 20、上限 100；cursor 为不透明字符串（发生时间 + id）。
- **时间**：请求与响应均为 ISO 8601 带偏移；`occurred_at` 只在有明确时间时精确到分钟。
- **长请求**：解析接口超时 20s，客户端超时 25s；客户端超时不自动重试，提示用户点"重试"（避免重复计费）。

### 7.3 错误码

| HTTP | code | 场景 |
| --- | --- | --- |
| 400 | `VALIDATION_ERROR` | 参数非法（字段级 `details`） |
| 401 | `UNAUTHORIZED` / `TOKEN_EXPIRED` | 未登录 / access 过期 |
| 429 | `RATE_LIMITED` / `DAILY_QUOTA_EXCEEDED` / `EMAIL_UNVERIFIED_QUOTA` | 触发限流 / 每日额度 / 未验证邮箱的低额度 |
| 404 | `NOT_FOUND` | 资源不存在或不属于当前用户 |
| 409 | `VERSION_CONFLICT` / `EMAIL_TAKEN` | 并发写冲突 / 邮箱已注册 |
| 410 | `GONE` | 资源已被物理删除 |
| 422 | `PROMPT_REFUSED` | 模型拒绝处理（极少，文案提示改写） |
| 429 | `RATE_LIMITED` / `DAILY_QUOTA_EXCEEDED` | 触发限流或每日额度 |
| 503 | `LLM_UNAVAILABLE` | 模型服务不可用（条目仍以 failed 落库） |
| 500 | `INTERNAL` | 未知错误（日志带 request_id） |

### 7.4 LLM 调用约定

- OpenAI 兼容协议（`LLM_BASE_URL` / `LLM_API_KEY` / `LLM_MODEL`），默认 DeepSeek。
- 必须返回严格 JSON（`response_format=json_object` 或等价能力），后端 Pydantic 校验。
- 校验失败时带校验错误重试 1 次（成本按 1.3 倍估算）；仍失败 → 条目 `failed`，返回 `{entry:{status:"failed"}, activities:[]}`（HTTP 200，不丢数据）。
- **提示词必须包含的否定规则**：
  1. 先定位否定词作用在哪个行为上，再输出 `did_not`；否定不能吞掉行为对象。
  2. "没玩手机"必须输出 `title="没玩手机"`、`behavior_key="玩手机"`、`did_not`；**禁止**输出 `title="玩手机"`、`did="did"`。
  3. "没去健身但出去走了走" → 两条活动：`没去健身`（did_not，负面）与 `散步`（did，正面）。
  4. 忍住且满意 → positive；该做没做、表达遗憾/自责 → negative；只是陈述事实 → neutral。
  5. 同一行为的 did 与 did_not 必须共用同一个 `behavior_key`。
  6. 计划语句（"明天/打算/准备"）不生成活动。
  7. `detail` 与 `duration_minutes` 不得出现原文没有的信息。
  8. 每个提示词版本给 3 个正例 + 3 个反例（尤其是"没玩手机"与"没下雨"的区别）。
  9. **默认只输出 1 条活动**；"以…为主/偶尔/顺便/中间"是主次形式 → 写进 `components`，禁止拆条（拆条会重复计时）。
  10. 只有满足 FR-INPUT-20 的情形才拆条：不同分类的独立行为、`did` 与 `did_not` 混合、明确分段且各有自己的时长。
  11. `components` / `outcomes` 不得编造原文没有的内容；原文未给某个形式的分钟数就留空。
  12. "回来之后/感觉/整个人"是活动后的状态 → `outcomes`，不是新活动。
- 提示词版本号随发布写入 `prompt_version`，历史数据可追溯；改提示词必须跑 50 条回归测试集。

---

## 8. 非功能需求

| 类别 | 要求 |
| --- | --- |
| 性能 | 解析接口 P95 ≤ 8s（模型正常），超时 20s；非 AI 接口 P95 ≤ 300ms；统计接口 P95 ≤ 500ms（10 万活动量级） |
| 容量 | 目标 100 注册用户、20 并发、每天 500 条输入；长期目标单用户 10 年数据（约 3.6 万活动）仍可流畅聚合 |
| 成本 | 单条约 ¥0.0014（重试按 1.3 倍估算）；每用户每天上限 50 条输入、20 次生成总结；100 活跃用户日成本约 ¥1.4–2，月约 ¥42–60 |
| 限流 | 登录 5/min/IP；注册 3/天/IP；解析 50/天/用户；总结 20/天/用户；普通接口 60/min/用户 |
| 安全 | 全站 HTTPS；Argon2id；JWT（access 15min / refresh 30d，轮换 + 重放检测）；所有查询强制 `user_id` 过滤，关键表可加 RLS 兜底；登录、注册、找回密码均限流 |
| 邮件 | 验证邮件与重置邮件通过 Resend 发送（API key 走环境变量）；封装 `Mailer` 接口，可替换为其他 SMTP；发送失败重试 2 次并记录；不打印 token 到日志；域名 SPF/DKIM 在 Resend 控制台配置 |
| 隐私 | 日记内容属敏感数据；不用于训练、不对外展示；日志不落原文（错误信息截断且脱敏）；提供导出、注销删除；隐私说明写明"解析由第三方模型服务完成" |
| 合规 | 若面向国内用户：提供隐私政策、数据导出（本期做）、账号注销（本期做）、第三方处理告知；不收集手机号与位置 |
| 可靠性 | LLM 失败不丢数据（failed 可重试）；数据库每日备份（pg_dump，保留 14 天）；每周做一次恢复演练（恢复到临时库并校验行数）；`/healthz`、`/readyz` |
| 可观测 | 结构化日志带 `request_id`；指标：请求量/延迟/错误率/LLM 失败率/429 数量/邮件失败数；异常阈值告警（如 15 分钟内 LLM 失败 > 20%） |
| 可运维 | Docker Compose 一键启动；配置走环境变量（`.env.example` 全量说明）；Alembic 迁移在发布步骤执行（不在容器启动时自动跑，避免多实例竞争）；升级回滚步骤写入部署文档 |
| 兼容 | Android 8.0+ / iOS 14+；后端 Python 3.13 |
| 可测试 | 解析、统计口径、鉴权、数据隔离、回收站、并发冲突必须有自动化测试；LLM 与 SMTP 在测试中用假实现；统计口径用固定数据集做快照测试 |

---

## 9. 技术方案（概要）

- **后端**：Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Alembic + Pydantic v2 + PostgreSQL 16；LLM 通过 OpenAI 兼容 SDK 调用，配置化切换供应商/模型；邮件用 Resend（封装 `Mailer` 接口，可替换为自建 SMTP）。
- **客户端**：Flutter（Android/iOS）+ Riverpod（状态）+ dio（网络）+ go_router（路由）+ fl_chart（图表）+ flutter_secure_storage（凭据存储）。
- **部署**：Docker Compose 四服务——`db`（PostgreSQL + 卷）、`api`（uvicorn）、`caddy`（自动 HTTPS 反代）、`backup`（定时 pg_dump）；监控用外部 Uptime 探活 + 日志告警。
- **目录（规划）**：`backend/`（app、alembic、tests）、`client/`（Flutter 工程）、`deploy/`（compose、Caddyfile、备份脚本）、`docs/`。

---

## 10. 里程碑与验收

| 里程碑 | 内容 | 完成标准 |
| --- | --- | --- |
| M1 骨架 | 仓库结构、后端鉴权（注册/登录/刷新/登出）、entries/activities 表与迁移、Docker Compose、Flutter 登录 + 今日时间线 + 输入框（占位解析返回空活动） | 手机端能注册登录、输入文字并在时间线看到条目；`docker compose up` 可用；无验证邮件也能进主界面 |
| M2 AI 解析 | 真实 LLM 解析、默认单条/必要时拆分、主次形式与事后状态、强度、时间/时段理解、否定识别、行为归一化、自律判定、计划语句过滤、失败降级与重试、提示词版本、编辑/删除/重解析冲突处理 | 10 条真实语句解析成功 ≥ 9 条；"锻炼 30 分钟，散步为主偶尔跑"产出 1 条活动 + 2 个 components；"上午开会两小时，下午跑步"产出 2 条；50 条否定测试集准确率 ≥ 90%；"明天要跑步"不生成活动；失败不丢数据；改分类后统计即时正确 |
| M3 统计视图 | 日/周/月统计接口（统一聚合层）+ 图表 + 周期切换 + 自律/未完成 + 行为对比 + 形式/强度分布 + 状态词频 + 环比 + 回收站 + 重复合并 | 日视图数字与周/月汇总一致；`did_not` 不进分类占比；`components` 不重复计时长；跨时区边界（23:30 记录）归属正确；同一数据集日/周/月接口断言一致 |
| M4 总结与上线 | 结构化 AI 日报/周报/月报 + 缓存/过期 + 邮箱验证 + 忘记密码 + JSON 导出 + 监控告警 + 备份与恢复演练 + HTTPS 部署 + 隐私说明 | 公网可访问；重置密码走通全流程；导出 JSON 可被独立脚本读回；断网恢复后总结不重复计费；恢复演练成功 |

> M5（不承诺时间）：全文搜索、桌面小组件/快捷指令、提醒推送、语音输入、离线草稿。

---

## 11. 风险与对策

| 风险 | 影响 | 对策 |
| --- | --- | --- |
| LLM 解析不准（分类/时间错） | 统计失真 | 结果可见可改；提示词给分类定义与示例；失败可重解析；保留原文可回溯 |
| 否定被解析反（"没玩手机"→"玩了手机"） | 自律统计方向全错，比不统计更糟 | 提示词写死否定规则与反例；50 条否定测试集回归；UI 给 did_not 专属标记 |
| 自律注水（日常"没做"被算成自律） | 自律率失去意义 | FR-INPUT-13 判定阈值 + 中性不计入分母；周报展示"中性 did_not"数量供核对 |
| 重复记录 | 次数与自律翻倍 | 疑似重复提示 + 手动合并；统计口径明确"不自动去重"；文档写清 |
| 模糊时间假精度 | 情绪曲线虚构 | 引入 time_of_day，UI 只显示时段；时长未知一律 NULL |
| 公网多用户被滥用 | 成本/安全 | 注册开关、邮箱验证、登录限流、每用户每日额度、异常用量告警 |
| 成本不可控 | 费用 | 每日额度、总结缓存与每日次数限制、输入长度上限、模型可切换 |
| 忘记密码/重置邮件进垃圾箱 | 用户被锁死 | 使用信誉良好的 SMTP、SPF/DKIM、提供重发；文档记录人工兜底（后台重置） |
| 时区/边界（跨天记录） | 统计归属错 | 所有统计以用户时区计算；测试覆盖 23:30/00:30 场景 |
| 提示词迭代导致历史数据不一致 | 统计漂移 | prompt_version 记录 + 回归测试集 + 可选批量重跑脚本 |
| 无提醒导致记录中断 | 留存差 | 本期接受；"3 秒记录"不含打开 App 成本；M5 评估提醒/小组件 |
| 隐私泄露 | 高 | HTTPS、最小日志、导出/删除、隔离测试、第三方处理告知 |
| 合规风险（国内） | 下架/处罚 | 隐私政策、导出、注销、最小收集；不收集位置与手机号 |

---

## 12. 决策记录（已确认 / 待确认）

> ✅ = 已确认并写入文档；⬜ = 仍待你拍板。

**已确认**

1. ✅ 多用户 + 公网部署，邮箱 + 密码登录（不做第三方/手机号验证码）。
2. ✅ 大模型可切换，默认 DeepSeek（`LLM_BASE_URL` / `LLM_MODEL`）。
3. ✅ 输入 1–500 字，一句话可拆多条活动，原文永久保留。
4. ✅ 分类固定 8 类，用户可改归属不可新增。
5. ✅ 用 `valence` 表达"好/坏"，不让 AI 写评价。
6. ✅ 统计含：时间线、分类、情绪、自律/未完成、同行为对比、结构化 AI 总结。
7. ✅ "没做"统计口径：自律次数 + 同行为"做了 vs 忍住"对比；`did_not` 不进分类占比。
8. ✅ 自律需满足"抗诱惑/坚持/戒断"语义，纯事实不计入（FR-INPUT-13）。
9. ✅ 重复记录不自动去重，提示 + 手动合并（FR-EDIT-9）。
10. ✅ 模糊时间用 `time_of_day`，`occurred_at` 取时段中点（FR-INPUT-17）。
11. ✅ 忘记密码走邮件重置；邮箱验证；JSON 导出（合规）。
12. ✅ 本期不做搜索（已确认），后置到 M5。
13. ✅ 快捷入口后置 M5，文档承认"3 秒记录"不含从桌面打开 App 的时间。
14. ✅ 琐事粒度：有信息量才记（如"7 点起床"），`is_trivial` 标记 + 日视图折叠（FR-INPUT-19、FR-DAY-11）。
15. ✅ 邮件服务商用 Resend（`Mailer` 可替换）。
16. ✅ 提醒功能本期不做，M5 再评估（已写入风险表）。
17. ✅ 一次输入 = 一个条目（一张卡片），默认 1 条活动；仅 FR-INPUT-20 的三种情形才拆条。
18. ✅ 主次形式 / 事后状态 / 强度分别用 `components` / `outcomes` / `intensity` 记录，不拆条、不重复计时。

**待确认**

- 当前无未决项。M5 范围（搜索、快捷入口、提醒、语音、离线草稿）在 M4 上线后另行评审。

---

## 附录 A：解析输出示例（供提示词与测试使用）

> 示例省略了默认值字段（`is_concurrent=false`、`source=ai` 等），只展示需要 AI 判断的字段。

### 示例 1：做了两件事 + 情绪

输入："今天下午跟客户开了两小时会，有点累，晚上还是坚持跑步 5 公里，感觉不错"

```json
{
  "activities": [
    {
      "occurred_at": "2026-11-16T14:00:00+08:00",
      "time_precision": "period",
      "time_of_day": "afternoon",
      "title": "跟客户开会",
      "behavior_kind": "did",
      "behavior_key": "开会",
      "category": "工作",
      "tags": ["会议", "客户"],
      "detail": "与客户沟通两小时",
      "duration_minutes": 120,
      "mood_score": -1,
      "mood_label": "有点累",
      "valence": "neutral"
    },
    {
      "occurred_at": "2026-11-16T19:00:00+08:00",
      "time_precision": "period",
      "time_of_day": "evening",
      "title": "跑步 5 公里",
      "behavior_kind": "did",
      "behavior_key": "跑步",
      "category": "运动",
      "tags": ["跑步", "5公里"],
      "detail": "晚上坚持跑步",
      "duration_minutes": null,
      "mood_score": 1,
      "mood_label": "感觉不错",
      "valence": "positive"
    }
  ]
}
```

> 注意：原文只说了"5 公里"没说跑了多久，所以 `duration_minutes = null`（距离不是时长，不能换算）。

### 示例 2：否定 / 克制（did_not）

输入："今天早上起床没有玩手机，直接去洗漱了，感觉挺自律的"

```json
{
  "activities": [
    {
      "occurred_at": "2026-11-16T08:00:00+08:00",
      "time_precision": "period",
      "time_of_day": "morning",
      "title": "起床",
      "behavior_kind": "did",
      "behavior_key": "起床",
      "is_trivial": true,
      "category": "生活",
      "tags": ["早起"],
      "detail": "早上起床",
      "duration_minutes": null,
      "mood_score": null,
      "mood_label": null,
      "valence": "neutral"
    },
    {
      "occurred_at": "2026-11-16T08:00:00+08:00",
      "time_precision": "period",
      "time_of_day": "morning",
      "title": "没玩手机",
      "behavior_kind": "did_not",
      "behavior_key": "玩手机",
      "category": "休息娱乐",
      "tags": ["自律", "戒手机"],
      "detail": "起床后直接洗漱，没有刷手机",
      "duration_minutes": null,
      "mood_score": 1,
      "mood_label": "挺自律的",
      "valence": "positive"
    }
  ]
}
```

统计结果：1 条 did + 1 条 did_not；日视图显示"自律 1 次：没玩手机"；周视图"玩手机：忍住 1 次"；分类占比只把"起床"计入生活类次数。

### 示例 3：反向情况（该做没做）

输入："今天没去健身，窝着看了一天剧"

```json
{
  "activities": [
    {
      "occurred_at": "2026-11-16T12:00:00+08:00",
      "time_precision": "day",
      "time_of_day": "unknown",
      "title": "没去健身",
      "behavior_kind": "did_not",
      "behavior_key": "健身",
      "category": "运动",
      "tags": ["未完成"],
      "detail": "今天没去健身",
      "duration_minutes": null,
      "mood_score": null,
      "mood_label": null,
      "valence": "negative"
    },
    {
      "occurred_at": "2026-11-16T12:00:00+08:00",
      "time_precision": "day",
      "time_of_day": "unknown",
      "title": "看剧",
      "behavior_kind": "did",
      "behavior_key": "看剧",
      "category": "休息娱乐",
      "tags": ["刷剧"],
      "detail": "在家看了一天剧",
      "duration_minutes": 480,
      "mood_score": null,
      "mood_label": null,
      "valence": "negative"
    }
  ]
}
```

> `看剧` 的 480 分钟是"一天"的估算，属于灰色地带：本期规则是"只有原文明确给出时长或可直接换算才填"。这里"一天"可换算为约 8 小时，因此填入；若 AI 无法确定则填 NULL，宁缺勿造。

### 示例 4：计划语句（不生成活动）

输入："明天要去跑步，争取早起"

```json
{ "activities": [] }
```

UI 提示："这是计划，等完成了再记一次"；原文保留，不进入统计。

### 示例 5：否定但不是自律（中性）

输入："今天没出门，在家待了一天"

```json
{
  "activities": [
    {
      "occurred_at": "2026-11-16T12:00:00+08:00",
      "time_precision": "day",
      "time_of_day": "unknown",
      "title": "没出门",
      "behavior_kind": "did_not",
      "behavior_key": "出门",
      "category": "生活",
      "tags": [],
      "detail": "在家待了一天",
      "duration_minutes": null,
      "mood_score": null,
      "mood_label": null,
      "valence": "neutral"
    }
  ]
}
```

> 这是纯事实陈述，不满足"抗诱惑/坚持/戒断"，因此 `valence=neutral`，不计入自律次数，也不进自律率分母。

### 示例 6：一次运动，含主次形式（不拆条）

输入："刚锻炼了30分钟，主要以散步为主，偶尔跑了几步，回来之后感觉神清气爽，头脑清醒"

```json
{
  "activities": [
    {
      "occurred_at": "2026-11-16T11:40:00+08:00",
      "time_precision": "minute",
      "time_of_day": "exact",
      "title": "散步 30 分钟",
      "behavior_kind": "did",
      "behavior_key": "散步",
      "category": "运动",
      "tags": ["锻炼", "慢跑"],
      "detail": "以散步为主，偶尔跑几步；回来后神清气爽、头脑清醒",
      "duration_minutes": 30,
      "intensity": "low",
      "components": [
        { "label": "散步", "role": "main" },
        { "label": "跑步", "role": "occasional" }
      ],
      "outcomes": ["神清气爽", "头脑清醒"],
      "mood_score": 2,
      "mood_label": "神清气爽",
      "valence": "positive"
    }
  ]
}
```

> `occurred_at` = 输入时刻 − 30 分钟（"刚…了 30 分钟"表示刚刚结束，开始时间倒推）。统计结果：运动 1 次 / 30 分钟（不重复计）；形式分布"散步 1 次（主要）、跑步 1 次（偶尔）"；强度低 1 次；状态词频"神清气爽""头脑清醒"各 1；情绪 +2。
>
> 对照：若输入是"先散步 30 分钟，又慢跑 10 分钟"，则拆成 2 条活动，各自带自己的时长（30 与 10），因为两段可以分开计量。

## 附录 B：用户故事（节选）

- 作为用户，我输入"昨晚熬夜刷手机到两点，很后悔"，希望系统记下一条发生在昨晚的"休息娱乐"活动，倾向为负面，情绪为负面，并在我看周报时提醒我熬夜次数。
- 作为用户，我输入"今早起床没玩手机"，希望它被记为一次"忍住"的正面事件，而不是一条"玩手机"的记录；周报里能看到"玩手机：这周忍住 3 次、实际 2 次"。
- 作为用户，我输入"刚锻炼了30分钟，散步为主偶尔跑几步，回来神清气爽"，希望它是一张卡片、一次运动，而不是拆成"散步"+"跑步"两条把 30 分钟算成 60。
- 作为用户，我输入"上午开会两小时，下午跑步"，希望它是两张卡片（两条活动），因为这是两件可分开计量的事。
- 作为用户，我输入"没去健身"，希望它被记为"未完成"而不是"健身 1 次"。
- 作为用户，我输入"今天没出门"，希望它不被算成自律，而是普通的中性记录。
- 作为用户，我输入"明天要去跑步"，希望系统不要把它记成今天已经跑过了。
- 作为用户，我早上说"没玩手机"、晚上又说"今天都没玩手机"，希望系统提示我可能重复，而不是把自律算成两次。
- 作为用户，我在弱网下发送失败，希望原文还在输入框里可以重发，而不是消失。
- 作为用户，我改了一条活动的分类，希望日/周/月统计立刻变化，不需要等缓存刷新。
- 作为用户，我忘了密码，希望点"忘记密码"能收到邮件并重设，而不是找开发者手动改库。
- 作为用户，我误删了一天的记录，希望在 7 天内能从回收站找回来。
