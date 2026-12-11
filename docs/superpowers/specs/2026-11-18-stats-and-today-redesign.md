# 今日页、统计页与复盘 · 设计文档

- 版本：v1.2（修正 day 精度兜底；复盘闭环）
- 日期：2026-11-18
- 状态：已确认并实现（2026-11-18）
- 关联：`docs/superpowers/specs/2026-11-16-record-myself-requirements-design.md`、`docs/superpowers/plans/2026-11-16-roadmap.md`
- 范围：客户端「今日页」「统计页」「复盘」重做，后端新增只读统计接口与复盘输入增强，提示词升级到 `m2-v4` / `m4-v2`；不做数据库迁移

---

## 0. 摘要

这个 app 不是记账工具，是「观察 → 判断 → 建议 → 修正」的闭环：一句话记下积极和消极的行为，AI 解析成结构化活动，按行为聚合出趋势，再由 AI 基于事实给出正负模式、可执行建议和下期观察点，下一期先对照上期有没有做到。

本次把后半段补齐：

- 今日页从「一张张记录卡」改成**按时间排的行为时间线**；没说时间就按「刚刚完成」记。
- 统计页从「九个区块平铺」改成**以行为为单位**的观察页，支持日 / 周 / 月 / 年，行为详情带时段分布。
- 复盘从「一段 200–400 字文本、只喂前 20 条活动」改成**固定五段的结构化复盘**，输入包含行为聚合、时段分布、最近 30 条活动的上下文和上期复盘原文。

不新增表，不改现有数据模型。

---

## 1. 背景与问题

### 1.1 现状

- 输入链路已经通：`POST /entries` → LLM 解析 → `entries` + `activities` 入库，失败保留原文可重解析。
- 今日页把每条记录渲染成一张卡：`已记录 + 发送时间 + 原文 + 一行 chip`。
- 统计页是一个长列表：汇总句、自律句、无坐标柱图、分类、克制 chips、Top 标签、生成周报按钮。
- 后端有 `day / week / month` 统计，没有年；客户端只做了周。

### 1.2 为什么「乱」

1. **时间用错**：卡片右上角是发送时间，不是活动发生时间；「上午」这个信息在界面上消失。
2. **解析结果被压缩**：标题、时长、效果词挤在一行 chip 里，看不出结构。
3. **没有主线**：统计页九个区块权重相同，没有回答「我这段时间的行为怎么样」。
4. **行为不可追踪**：只有分类合计，没有「跑步」「壶铃」这种行为的跨周期趋势。
5. **复盘不可用**：周报是一段 200–400 字文本，输入只有分类合计 + 按时间正序的前 20 条活动，没有时段/上下文，也没有上期建议对照；写不出「下班后躺床上刷短视频」这种判断。

### 1.3 目标

- 记录：一句话 → 结构化，**没说时间就按「刚刚完成」记**，并显示具体时间。
- 查看：今天按行为时间线看；任意一天可回看。
- 观察：按行为看次数、时长、比上期变化、8 期趋势、时段分布。
- 判断：AI 基于本期事实 + 上期对照，给出正负模式和可执行建议。
- 修正：每期有一个可量化的下期观察点，下期复盘先对照。

---

## 2. 范围

### 2.1 本期做

- 今日页：行为时间线、当日小结、失败/空解析处理、发送后落位与滚动。
- 统计页：日 / 周 / 月 / 年切换、翻页、总览、主卡、行为榜、克制区、行为详情弹层（含时段分布）。
- 复盘：固定五段的结构化复盘、上期对照、可量化下期观察点、按段渲染的复盘弹层。
- 后端：扩展 `GET /stats/day`；新增 `GET /stats/period`（week / month / year）；行为聚合、时段分布与趋势；复盘输入增强。
- 解析：提示词 `m2-v4`，无时间词默认「刚刚」；解析后归一兜底。
- 复盘提示词：`m4-v2`，固定五段输出。
- 客户端数据层、控制器、组件、测试、README 更新。

### 2.2 本期不做

| 不做项 | 说明 |
| --- | --- |
| 复盘历史列表 / 置顶观察点 | 用统计页的周期翻页回看历史复盘；完整版（B）后续再做 |
| 日历热力图 | 方案 C，后续再评估 |
| 编辑原话 / 手动改活动分类 | 下一期；失败记录可重新解析 |
| 行为合并 / 别名归一 | 先用 `behavior_key`；同义拆分是已知风险 |
| 年复盘 | 后端 `summaries.period_type` 只支持 day/week/month |
| 标签 / 分类浏览页 | 行为行带分类色点；分类名在详情弹层显示，不再单独做分类/Top 标签区块 |
| 底部导航改版 | 保留今日页右上角的统计/设置入口 |
| 离线 / 草稿 | 沿用现状，失败提示重试 |

---

## 3. 核心决策

| 编号 | 决策 | 理由 |
| --- | --- | --- |
| D1 | 今日页 = 行为时间线（方案 B） | 直接对应「每天的行为」，新记录落在输入框上方 |
| D2 | 统计页 = 行为优先（方案 B） | 回答「某个行为在变多还是变少」，而不是摊开分类总数 |
| D3 | 没说时间 = 刚刚完成 | 记录是即时的；时间不能留空，也不能只显示「上午」 |
| D4 | 行为按 `behavior_key` 聚合 | 字段已存在；同义拆分问题记入风险 |
| D5 | 日视图按 `occurred_at` 归属 | 「每天的行为」按发生日算；补记不会污染今天 |
| D6 | 复盘改为右上角弹层 | 不再埋在页面底部；年视图不显示 |
| D7 | 日视图复用今日页时间线 | 日视图需要活动明细，`/stats/period` 只做周/月/年 |
| D8 | 复盘固定五段、文本分节、无迁移 | 继续用 `summaries.content`，服务端解析成 `sections` 返回；旧总结按纯文本显示 |
| D9 | 行为聚合带时段分布 | 「下班后/晚上」这类模式需要时段数据；从活动时间直接聚合，不改表 |
| D10 | 复盘输入包含上期复盘原文 | 没有上期对照，就只是周报，不是修正闭环 |

> 与口头设计的差异：
>
> 1. 口头版说 `/stats/period` 支持 `type=day`；落地改为**日视图走扩展后的 `/stats/day`**，因为日视图要的是活动级时间线，而周期接口只返回行为聚合。周/月/年仍走 `/stats/period`。
> 2. 行为榜不画行内迷你趋势线，只显示对比箭头；趋势统一在主卡和详情弹层里看，减少行内噪声。
> 3. 复盘从「一段 AI 文本」升级为**固定五段的结构化复盘**，仍然不加表、不加迁移。

---

## 4. 时间与日期规则

### 4.1 两个时间戳

| 字段 | 含义 | 来源 |
| --- | --- | --- |
| `input_at` | 记录时间：按发送的时刻 | 服务端 `now()` |
| `occurred_at` | 发生时间：活动实际发生的时间，带时区 | LLM 解析，缺失时取当前时间 |

两个都存。界面默认显示**发生时间**；`input_at` 只在需要解释「什么时候记的」时以小字出现。

### 4.2 精度与显示

`time_precision` 决定界面显示到哪一档，**不能把内部锚点当真实时间展示**。

| `time_precision` | 含义 | 界面显示 | 说明 |
| --- | --- | --- | --- |
| `minute` | 精确到分钟 | `10:23` | 用户说了钟点，或「刚刚 / 刚才 / N 分钟前」 |
| `hour` | 精确到小时 | `10 点左右` | 用户说「10 点左右」 |
| `period` | 只有时段 | `上午 / 下午 / 晚上 / 夜里` | 内部 `occurred_at` 取时段中点（08:00 / 14:00 / 19:00 / 23:00），仅用于排序 |
| `day` | 只有日期 | `当天`（跨天时 `11/17`） | 内部取当天 12:00 |
| `unknown` | 连时段都没有 | `未注明` | 只作为兜底，正常不会出现 |

`time_of_day` 与 `period` 的对应：`morning=上午`、`afternoon=下午`、`evening=晚上`、`night=夜里`、`exact=按小时归组`、`unknown=未注明`。

### 4.3 默认「刚刚完成」

用户明确要求：**不能只在说了时间时才记录时间；没说时间就是刚刚完成的。**

提示词规则（`m2-v4`）：

- 明确钟点（`10 点`、`10:20`）→ `minute` + `exact`。
- 「10 点左右」→ `hour` + `exact`。
- 相对时间（`刚刚`、`刚才`、`N 分钟前`、`N 小时前`）→ `minute` + `exact`，`occurred_at = 当前时间 - N`。
- 只有时段（早上 / 上午 / 下午 / 晚上 / 夜里）→ `period` + 对应 `time_of_day`，`occurred_at` 取时段中点。
- 只有日期：
  - **行为本身覆盖一整天**（在家待了一天、一整天没出门）→ `day`，`occurred_at` 取当天 12:00。
  - **今天**且没有更细的时间 → 视为刚刚完成：`minute` + `exact` + 当前时间。
  - 昨天 / 前天 / 更早的日期 → `day` + `unknown`，`occurred_at` 取当天 12:00。
- 完全没有时间词 → `minute` + `exact` + 当前时间。
- `occurred_at` 必须带时区偏移。

解析后归一（兜底，防止模型没遵守）：

```
if time_of_day == "unknown" and time_precision != "day" and |occurred_at - now| <= 5 分钟:
    occurred_at = now
    time_precision = "minute"
    time_of_day = "exact"
```

这条兜底只处理「明显是刚刚、但模型没标」的情况，不猜测更早的时间；`day` 精度（整天记录）不参与。

### 4.4 日期归属与补记

- 活动按 `occurred_at` 在用户时区下的**自然日**归属；日视图显示该日的活动。
- 记录今天、但说的是昨天 → 活动落在昨天；今天的时间线不会出现它。
- 发送后如果新建条目的活动都不在今天：SnackBar 提示「已记到 11/17」，并提供「查看」跳到统计页日视图。
- 解析失败 / 解析成功但没有活动（如计划句）的条目，按 `input_at` 归到记录当天，显示在「未解析 / 没识别出行为」行。
- 一条记录的多条活动可能跨天：每个活动出现在各自那天的日视图；同一条记录的原话在该日的**最后一条活动**下方显示一次。

### 4.5 时长显示

- 1–59 分钟：`N 分钟`
- 60 分钟且整点：`H 小时`
- 其他：`H 小时 M 分钟`（行内可简写 `H 小时 M 分`）
- 未知：不显示
- `did_not`：不显示时长，显示「忍住」+ 倾向（`自律` / `未完成`）

---

## 5. 今日页

### 5.1 结构

```
┌ 今天                              [统计] [设置] ┐
│ 3 次 · 1 次忍住 · 160 分钟 · 情绪 0              │
│                                                  │
│ 上午                                             │
│  ● 没玩手机                            忍住      │
│    休息娱乐 · 自律 · 记录于 09:12                │
│  ● 跑步                                30 分钟   │
│    运动 · 感觉很不错 · 记录于 10:23              │
│    原话：今天上午跑了半个小时，感觉很不错        │
│  ● 10:24 壶铃                          10 分钟   │
│    运动                                          │
│    原话：做了十分钟的壶铃锻炼                    │
│                                                  │
│ 下午                                             │
│  ● 14:05 工作                          2 小时    │
│    工作 · 有点累                                 │
│    原话：下午跟客户开了两小时会，有点累          │
│                                                  │
│ ┌────────────────────────────┐  [发送]          │
│ │ 说一句今天做了什么…         │                  │
│ └────────────────────────────┘                  │
└──────────────────────────────────────────────────┘
```

### 5.2 时间线

- 分组：`上午 / 下午 / 晚上 / 夜里 / 未注明`，按此顺序。
- 组内按 `occurred_at` 升序；同一时间按 `input_at`、活动 id 升序。
- 精确到分钟的活动在标题前显示 `HH:mm`；时段精度的活动不显示假的具体时间，由分组表达。
- 有 `period` / `day` 精度时，meta 行补「记录于 HH:mm」；`minute` 精度且时间一致时不重复。
- 每条活动一行：分类色点 + 标题 + 右侧时长/「忍住」；第二行是 `分类 · 效果词`。
- 效果词最多显示 2 个，多出的显示 `+N`。
- 原话：挂在同一条记录**最后一条活动**下方，最多 2 行，超出省略；不再占卡片主位。
- `did_not` 行：右侧「忍住」，第二行 `分类 · 自律/未完成`；没有时长。
- 失败 / 空解析：不画实心点，显示「未解析」或「没识别出行为」+ 原话 +「重新解析」按钮。

### 5.3 当日小结

- 一行：`N 次 · M 次忍住 · X 分钟 · 情绪 Y`（0/空省略；情绪保留一位小数）。
- 数据来自 `GET /stats/day`；`N=did_count`、`M=did_not_count`、`X=total_duration_minutes`、`Y=mood_average`。
- `M=0` 时省略「M 次忍住」；`Y=null` 时省略情绪。
- 位置：AppBar 下方，不占卡片，12px 文字。

### 5.4 交互

- 进入页面：加载今日数据，滚到时间线**底部**（最新）。
- 发送：复用现有 `request_id` 幂等；成功后重新加载日视图并滚到底。
- 发送后：
  - 解析失败 → SnackBar「已保存，解析失败，可在时间线重试」。
  - 活动都在别的日期 → SnackBar「已记到 11/17」+「查看」。
  - 只有部分活动不在今天 → SnackBar 提示非今天的日期（多个取最早），活动仍按各自日期归属。
  - 正常 → 新活动出现在对应时段；若时段在上午而当前在下午，滚动到该活动位置。
- 下拉刷新：重新加载。
- 「重新解析」：调 `POST /entries/{id}/reparse`，成功后重新加载；按钮进入 loading、禁止重复点击。
- 输入框：最多 500 字（后端限制），超出禁用发送并提示；发送中禁用。

### 5.5 状态

| 状态 | 表现 |
| --- | --- |
| 加载 | 3 行骨架（灰条），保留小结骨架 |
| 空 | 「今天还没有记录，说一句吧」 |
| 错误 | 错误文案 +「重试」 |
| 只有待解析 | 时间线显示待解析行 + 空态提示 |
| 401 | 交给 `ApiClient` 刷新；刷新失败显示错误，不跳转（沿用现状） |

---

## 6. 统计页

### 6.1 结构

```
统计                                         [✨]
┌ 日 │ 周 │ 月 │ 年 ┐
‹   11/16 – 11/22   ›        回到本周
12 次 · 340 分钟 · 自律 3 · 情绪 0.8
┌ 最值得关注 ──────────────────────┐
│ 跑步                  ↑ 比上期多 1 次 │
│ 3 次 · 90 分钟                      │
│ [8 期柱状图]                        │
└────────────────────────────────────┘
行为榜                              按次数
工作            5 次 · 180 分钟          →
跑步            3 次 · 90 分钟           ↑1
学习            2 次 · 40 分钟           ↓1
散步            2 次 · 30 分钟           新
克制 5 次 · 自律率 60%
玩手机          做了 2 · 忍住 3          ↑1
```

- `日` 页签 = 第 5 节的时间线（去掉输入框），带日期翻页与「回到今天」。
- `周 / 月 / 年` 页签 = 上面结构。
- 右上角 ✨：日/周/月打开复盘弹层；年隐藏。

### 6.2 周期切换与翻页

- 页签：`日 / 周 / 月 / 年`，默认 `周`。
- 区间行：`‹ 标签 ›`，标签由查询锚点归一化后格式化（周取周一，月/年取首日；加载后与 API 的 `start/end` 一致）：
  - 日：`11/18 周三`
  - 周：`11/16 – 11/22`
  - 月：`2026 年 11 月`
  - 年：`2026 年`
- 翻页步长：日 ±1 天、周 ±7 天、月 ±1 月、年 ±1 年。
- 「下一期」在已到当前期时禁用（客户端按设备本地日期计算，与今日页一致）。
- 不在当前期时显示「回到今天/本周/本月/今年」，点击把 anchor 设为今天。
- 切换页签保留 anchor；服务端负责归一（周→周一、月→月首、年→年首）。

### 6.3 总览

- 一行：`N 次 · X 分钟 · 自律 Y · 情绪 Z`。
- 每个数字后带对比：`↑3` / `↓2` / `→` / `—`。
- 对比来自 `previous`；`mood_average` 为空时显示 `—`。
- `N = did_count`；克制次数在「克制」区标题里。

### 6.4 主卡「最值得关注」

从 `behaviors` 里选一个「做了」的行为：

1. 候选：`did_count >= 2`。
2. 分数：`|did_count - previous_did_count|`。
3. 排序：分数降序 → 正变化优先 → `did_count` 降序 → `behavior_key`。
4. 最高分为 0：退回 `did_count` 最多（同时长降序）。
5. 没有候选：不显示主卡，显示「本期没有『做了』的记录」。

主卡内容：行为名、`N 次 · X 分钟`、`↑ 比上期多 N 次` / `↓` / `→`、8 期柱状图（年视图 5 期）。

### 6.5 行为榜

- 每行：行为名 + `N 次 · X 分钟` + 对比箭头。
- 排序：`did_count + did_not_count` 降序 → 时长降序 → 行为名。
- 只有 `did_not` 的行为：`忍住 N 次`，右侧显示对比。
- 点击行 → 行为详情弹层。
- 不显示行内迷你趋势线（只在主卡和详情里画图），避免行内噪声。

### 6.6 克制区

- 只显示 `did_not_count > 0` 的行为。
- 行：`玩手机  做了 2 · 忍住 3`，右侧对比。
- 标题：`克制 N 次 · 自律率 R%`；`R = self_control / (self_control + missed)`，没有样本时显示 `—`。
- 点击行同样打开详情。

### 6.7 行为详情弹层

- 标题：行为名 + 分类标签。
- 本期：`N 次 · X 分钟`，对比上期。
- 图表：8 期（年 5 期）柱状图，当前期高亮，首尾标日期。
- 拆分：`做了 N 次 · 忍住 M 次`；`M=0` 时省略。
- **时段分布**：上午 / 下午 / 晚上 / 夜里 四根小柱，按该行为的出现次数（`did + did_not`）计数；占比最高的那根高亮。全为 0 时隐藏。
- 上次：`上次 11/18 10:23`（`last_occurred_at`）。
- 关闭按钮；无编辑动作（本期不做）。

### 6.8 复盘弹层

- 入口：右上角 ✨；日/周/月可用，年隐藏。
- 标题：`本周复盘` / `本月复盘` / `11/18 复盘`。
- 打开即调用 `POST /summaries/generate`（`force=false`，有缓存直接返回）。
- 内容固定五段，按 `sections` 渲染：
  1. `【上期对照】`：上期复盘的建议/观察点；本期数据是否改善；没有上期复盘时写「上期没有复盘，本期建立基线」。
  2. `【本期事实】`：时间去向、次数、时长、情绪；引用具体日期和时段。
  3. `【正负模式】`：一个正面模式 + 一个负面模式，必须引用具体记录。
  4. `【建议】`：1–3 条，每条写清「触发场景 / 动作 / 怎么衡量」。
  5. `【下期观察】`：一个可量化的观察点，例如「21 点后刷短视频 ≤ 3 次」。
- 建议必须具体、小步、可执行；禁止「少玩手机」这类泛泛而谈；不诊断、不说教、不贴人格标签。
- 每条建议的「动作」必须是 **10 分钟内能启动的第一步**；至少一条是 **「如果…就…」**（例如：如果练习卡住超过 5 分钟，就写下具体卡点、站起来喝水，回来只做 10 分钟）。
- 如果本期同时出现「该做/想做」和「替代性的逃避行为」（如练英语 vs 刷短视频），【正负模式】要指出这个替代关系和触发场景（时间/难度/情绪）。
- 全文 300–600 字。
- 状态：
  - 生成中：`正在复盘…`
  - 成功：五段正文 + `生成于 11/18 10:30` +「重新生成」（`force=true`）
  - 分段解析失败（旧总结或缺标题）：按 `content` 纯文本显示，不报错
  - 422 `INSUFFICIENT_DATA`：`本期活动少于 2 条，先多记几条`
  - 502 `SUMMARY_FAILED`：`生成失败，稍后重试`
  - `stale=true`：显示「活动有更新，建议重新生成」
- 切换周期时关闭弹层。

### 6.9 状态

| 状态 | 表现 |
| --- | --- |
| 加载 | 骨架：总览一行 + 主卡 + 4 行行为 |
| 空 | `这段时间还没有记录` +「去记一笔」（跳今日页） |
| 错误 | 错误文案 +「重试」 |
| 日视图空 | `这一天没有记录` |
| 年视图 | 不显示 ✨；其余一致 |
| 复盘无分节 | 按纯文本显示 |

---

## 7. 后端接口

### 7.1 `GET /api/v1/stats/day`（扩展）

保留现有字段，`timeline` 增加活动级信息，新增 `pending_entries`。

```json
{
  "date": "2026-11-18",
  "did_count": 3,
  "did_not_count": 1,
  "total_duration_minutes": 160,
  "self_control_count": 1,
  "missed_count": 0,
  "self_control_rate": 1.0,
  "mood_average": 0.0,
  "categories": [{"category": "运动", "count": 2, "duration_minutes": 40}],
  "timeline": [
    {
      "id": "3f9c2a1b-7d4e-4c8a-9b6f-1e2d3c4b5a69",
      "entry_id": "a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d",
      "occurred_at": "2026-11-18T10:24:00+08:00",
      "time_precision": "minute",
      "time_of_day": "exact",
      "title": "壶铃",
      "behavior_kind": "did",
      "category": "运动",
      "duration_minutes": 10,
      "outcomes": [],
      "valence": null,
      "mood_score": null,
      "raw_text": "做了十分钟的壶铃锻炼",
      "input_at": "2026-11-18T10:24:30+08:00"
    }
  ],
  "pending_entries": [
    {
      "id": "b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e",
      "raw_text": "明天打算去跑步",
      "input_at": "2026-11-18T21:10:00+08:00",
      "status": "parsed"
    }
  ]
}
```

- `timeline`：`occurred_at` 落在该日（用户时区）的活动，排除软删除的条目/活动；`raw_text`、`input_at` 来自所属条目，多活动条目会重复，客户端按 `entry_id` 去重。
- `pending_entries`：`input_at` 落在该日、且 `status=failed` 或（`status=parsed` 且没有任何**未删除**活动）的条目；按 `input_at` 升序，不设上限。`parsing` 状态不入列，等请求结束后自然出现。
- `categories` 保留（兼容旧客户端），新客户端不展示。

### 7.2 `GET /api/v1/stats/period`

```
GET /api/v1/stats/period?type=week&anchor=2026-11-18
```

- `type`：`week | month | year`（日视图不走这里）。
- `anchor`：区间内任意一天；服务端归一。
- 返回：

```json
{
  "type": "week",
  "anchor": "2026-11-18",
  "start": "2026-11-16",
  "end": "2026-11-22",
  "previous_start": "2026-11-09",
  "previous_end": "2026-11-15",
  "summary": {
    "did_count": 12,
    "did_not_count": 5,
    "total_duration_minutes": 340,
    "self_control_count": 3,
    "missed_count": 2,
    "self_control_rate": 0.6,
    "mood_average": 0.8
  },
  "previous": {
    "did_count": 9,
    "did_not_count": 4,
    "total_duration_minutes": 280,
    "self_control_count": 2,
    "missed_count": 2,
    "self_control_rate": 0.5,
    "mood_average": 0.5
  },
  "behaviors": [
    {
      "behavior_key": "跑步",
      "category": "运动",
      "did_count": 3,
      "did_not_count": 0,
      "duration_minutes": 90,
      "previous_did_count": 2,
      "previous_did_not_count": 0,
      "previous_duration_minutes": 60,
      "last_occurred_at": "2026-11-18T10:23:00+08:00",
      "by_time_of_day": {
        "morning": {"did_count": 2, "did_not_count": 0, "duration_minutes": 60},
        "afternoon": {"did_count": 0, "did_not_count": 0, "duration_minutes": 0},
        "evening": {"did_count": 1, "did_not_count": 0, "duration_minutes": 30},
        "night": {"did_count": 0, "did_not_count": 0, "duration_minutes": 0},
        "unknown": {"did_count": 0, "did_not_count": 0, "duration_minutes": 0}
      },
      "trend": [
        {"period_start": "2026-09-28", "did_count": 2, "did_not_count": 0, "duration_minutes": 60}
      ]
    }
  ]
}
```

- `end` / `previous_end` 为闭区间日期（查询内部用 UTC 开区间）。
- `trend` 固定长度：week 8 周、month 8 月、year 5 年；包含当前期，缺失期补 0。上面示例只列了第一项，实际按时间升序返回 N 项，最后一项是当前期。
- `by_time_of_day`：按上午 / 下午 / 晚上 / 夜里 / 未注明统计该行为的次数与时长；时段优先用 `time_of_day`，`exact` 按用户时区的本地小时归组（05–11 上午、12–17 下午、18–22 晚上、23–04 夜里）。
- `behaviors` 只含本期出现过的行为；按 6.5 排序；上限 100（安全阀）。
- 错误：`type` 非法或 `anchor` 非法 → 422 `VALIDATION_ERROR`；未登录 401。

### 7.3 复盘接口（扩展）

`POST /api/v1/summaries/generate` 与 `GET /api/v1/summaries` 响应增加 `sections`，不新增数据库字段：

```json
{
  "period_type": "week",
  "period_start": "2026-11-16",
  "content": "【上期对照】…【本期事实】…",
  "sections": [
    {"title": "上期对照", "body": "上期没有复盘，本期建立基线。"},
    {"title": "本期事实", "body": "晚上刷短视频 5 次，共 6 小时…"},
    {"title": "正负模式", "body": "正面：…\n负面：…"},
    {"title": "建议", "body": "1. 触发场景：下班回家后；动作：把手机放客厅充电；怎么衡量：21 点后不碰手机。"},
    {"title": "下期观察", "body": "21 点后刷短视频 ≤ 3 次。"}
  ],
  "model": "deepseek-chat",
  "generated_at": "2026-11-18T10:30:00+08:00",
  "stale": false
}
```

- `sections` 由服务端从 `content` 解析（按行首 `【标题】` 分节），**不落库**；旧总结没有标题时返回空数组，客户端按 `content` 纯文本显示。
- `content` 仍保存全文，兼容旧客户端和导出。
- 复盘输入在现有基础上增加：
  - 本期/上期数字（与现在一致）；
  - 行为聚合（最多 20 个，含 `by_time_of_day`）；
  - 最近 30 条活动（按时间**倒序**，含本地时间、时长、效果词、`detail`、标签），替换现在「按时间正序的前 20 条」；
  - 上期同周期复盘原文（最多 800 字；没有则不提供）。
- 回复格式仍为 `{"content": "..."}`，`content` 必须包含五段标题；服务端只校验非空和最小长度，分节失败由客户端降级为纯文本。

### 7.4 兼容性

- `/stats/day|week|month` 旧接口保留，旧测试继续跑。
- 新客户端不再调用 `/stats/week`、`/stats/month`。
- 无数据库迁移。

---

## 8. 聚合口径

### 8.1 行为分组

- 键：`behavior_key` 去首尾空白；为空时退回 `title`。
- 同一键的不同大小写/空格合并；不做同义合并。
- 分类：本期该行为出现次数最多的分类；并列取字典序最小。
- 只统计 `did` 的时长；`did_not` 不参与时长。
- 软删除的条目/活动不计入。

### 8.2 时段分布

- 每个行为额外聚合 `by_time_of_day`：上午 / 下午 / 晚上 / 夜里 / 未注明，各记 `did_count`、`did_not_count`、`duration_minutes`。
- 时段判定：
  - `time_of_day` 是 `morning/afternoon/evening/night` → 直接用。
  - `time_of_day` 是 `exact` → 按用户时区本地小时归组：05–11 上午、12–17 下午、18–22 晚上、23–04 夜里。
  - `time_of_day` 是 `unknown` 或 `time_precision=day` → 未注明。
- 这个分布同时给复盘输入用（「下班后 / 晚上」这类模式靠它）。

### 8.3 趋势

按用户时区把活动归到周期桶：

- week：周一为一周起点。
- month：自然月。
- year：自然年。
- 每个行为的 `trend` 是最近 N 期的 `did_count / did_not_count / duration_minutes`，最后一期是当前期。
- 一次查询覆盖「趋势窗口 + 本期 + 上期」，在 Python 里聚合；查询只取需要的列，避免 N+1。

### 8.4 性能

- 目标：单用户 1 年约 3650 条活动，`/stats/period` P95 ≤ 500ms。
- 年视图趋势窗口 5 年，数据量约 1.8 万条，可接受；超过时再考虑 SQL 聚合或缓存。

---

## 9. 提示词变更：解析 `m2-v4` / 复盘 `m4-v2`

### 9.1 规则

`backend/app/services/prompt.py` 的规则 4 改为：

> 时间：明确钟点（10 点、10:20）→ `minute` + `exact`；「10 点左右」→ `hour` + `exact`；相对时间（刚刚、刚才、N 分钟前、N 小时前）→ `minute` + `exact`，`occurred_at` 取当前时间减 N；只有时段（早上/上午/下午/晚上/夜里）→ `period` 且 `occurred_at` 取时段中点（08:00/14:00/19:00/23:00），`time_of_day` 对应；只有日期时，行为覆盖一整天（在家待了一天/一整天没出门）→ `day` 取当天 12:00，今天且没有更细时间 → 视为刚刚完成（`minute` + `exact` + 当前时间），昨天/更早 → `day` 且取当天 12:00；完全没有时间词 → 视为刚刚完成（`minute` + `exact` + 当前时间）。`occurred_at` 必须带时区偏移。

`PROMPT_VERSION` 从 `m2-v3` 升到 `m2-v4`。

### 9.2 解析后归一

`app/services/parser.py` 在 schema 校验通过后：

```
if time_of_day == "unknown" and time_precision != "day" and abs(occurred_at - now) <= 5min:
    occurred_at = now
    time_precision = "minute"
    time_of_day = "exact"
```

`day` 精度（「在家待了一天」）不走这条兜底，否则 12:00 的整天记录会被改成 12:02。

### 9.3 解析评估

- 现有 50 条评估只校验行为类型和关键词，不受精度影响；改完重跑，目标 ≥90%（当前 100%）。
- 额外用真实 LLM 手工验证 3 条：
  - `做了十分钟的壶铃锻炼` → minute / 当前时间 / 10 分钟
  - `刚才跑了二十分钟` → minute / 当前时间附近 / 20 分钟
  - `今天上午跑了半小时` → period / morning / 30 分钟

### 9.4 复盘提示词 `m4-v2`

`SUMMARY_PROMPT_VERSION` 从 `m4-v1` 升到 `m4-v2`。system prompt 改为：

```
你是中文行为复盘助手。基于用户一个周期的活动数据，输出一段带固定分节的复盘，只输出 json：{"content":"..."}。
content 必须按以下五节输出，每节以【标题】开头：
【上期对照】上期复盘的建议/观察点；本期数据是否改善；没有上期复盘就写“上期没有复盘，本期建立基线”。
【本期事实】时间去向、次数、时长、情绪；引用具体日期和时段。
【正负模式】正面：…；负面：…；各引用具体记录。如果出现「该做/想做」被「刷手机/刷视频」替代的情况，明确指出替代关系和触发场景。
【建议】1. 触发场景：…；动作：…（10 分钟内能启动）；怎么衡量：…（1–3 条）。至少一条用「如果…就…」：如果卡住/想逃避，就…
【下期观察】一个可量化的观察点。
要求：只基于提供的数据，不编造；不诊断、不说教、不贴人格标签；建议避免“少玩手机”这类泛泛而谈；如果出现“太难/不想做/卡住”等描述，指出难度触发点，并给 10 分钟内能启动的最小动作；全文 300–600 字。
```

### 9.5 复盘输入与分节

- 输入 = 本期/上期数字 + 行为聚合（含 `by_time_of_day`，最多 20 个）+ 最近 30 条活动（倒序，含本地时间/时长/效果/`detail`/标签）+ 上期同周期复盘原文（最多 800 字）。
- 上期复盘查找：按 `period_type` + 上期归一后的 `period_start` 查 `summaries`；没有则传「无」。
- 输出解析：`split_sections(content)` 按行首 `【...】` 分节，返回 `[{title, body}]`；没有标题返回 `[]`。API 直接返回 `sections`，不落库。
- 内容校验：非空、长度 ≥ 80；不强制五段齐全（避免因格式问题 502），由客户端降级为纯文本。

### 9.6 复盘评估

- 用真实 LLM 跑一条「下班后躺床上刷短视频」的周数据，检查：
  - 五段齐全；
  - `【本期事实】` 引用了晚上/时长/次数；
  - `【建议】` 1–3 条，每条有触发场景/动作/衡量；
  - `【下期观察】` 可量化；
  - 没有诊断/人格标签。
- 下一周改进后再跑，检查 `【上期对照】` 是否引用了上一条观察点。
- 单测（FakeLlm）：payload 包含行为聚合、时段分布、最近 30 条倒序、上期复盘；`split_sections` 解析；旧总结返回空 `sections`。

---

## 10. 客户端架构

### 10.1 模型（`lib/data/`）

- `DayView`：`date`、`didCount`、`didNotCount`、`totalDurationMinutes`、`selfControlCount`、`missedCount`、`selfControlRate`、`moodAverage`、`timeline`、`pendingEntries`。
- `TimelineActivity`：`id`、`entryId`、`occurredAt`、`timePrecision`、`timeOfDay`、`title`、`behaviorKind`、`category`、`durationMinutes`、`outcomes`、`valence`、`moodScore`、`rawText`、`inputAt`。
- `PendingEntry`：`id`、`rawText`、`inputAt`、`status`。
- `PeriodStats`：`type`、`start`、`end`、`previousStart`、`summary`、`previous`、`behaviors`。
- `PeriodSummary`：`didCount`、`didNotCount`、`totalDurationMinutes`、`selfControlCount`、`missedCount`、`selfControlRate`、`moodAverage`。
- `BehaviorStat`：`behaviorKey`、`category`、`didCount`、`didNotCount`、`durationMinutes`、`previousDidCount`、`previousDidNotCount`、`previousDurationMinutes`、`lastOccurredAt`、`byTimeOfDay`、`trend`。
- `TimeOfDayBreakdown`：`morning` / `afternoon` / `evening` / `night` / `unknown`，每项含 `didCount`、`didNotCount`、`durationMinutes`。
- `TrendPoint`：`periodStart`、`didCount`、`didNotCount`、`durationMinutes`。
- `Summary`：在现有字段上增加 `sections: List<SummarySection>`；`SummarySection`：`title`、`body`。
- 删除旧的 `WeekStats` / `DayBucket` / `BehaviorComparison` / `TagCount` / `DayStats`（如无其他引用），测试同步更新。

### 10.2 仓库

- `StatsRepository.day(DateTime date) -> DayView`
- `StatsRepository.period(PeriodType type, DateTime anchor) -> PeriodStats`
- `EntriesRepository.reparse(String entryId) -> Entry`
- `SummaryRepository.generate({required String periodType, required DateTime periodStart, bool force = false}) -> Summary`
- 旧 `week` / `month` / `generateWeek` / `generateMonth` 移除。

### 10.3 控制器 / Provider

- `dayViewProvider = AsyncNotifierProvider.family<DayViewController, DayView, DateTime>`：
  - key 归一为 `DateTime(y, m, d)`。
  - `build()` 拉取该日 DayView。
  - `send(text, requestId)`：创建条目 → 重新加载 → 返回 `Entry`（供发送后提示）。
  - `reparse(entryId)`：调接口 → 重新加载。
- 今日页 watch `dayViewProvider(今天)`；统计页日页签 watch `dayViewProvider(anchor)`。
- `periodQueryProvider`（页签 + anchor）与 `periodStatsProvider`（FutureProvider.autoDispose）驱动周/月/年。
- 统计页的页签状态：`StatsTab { day, week, month, year }`；`day` 走 `dayViewProvider`，其余走 `periodStatsProvider`。
- 行为详情弹层、复盘弹层的状态放在页面本地（`StatefulWidget`），不引入全局状态。

### 10.4 组件

- 今日页：`DayView`（可复用）、`DaySummaryStrip`、`TimelineGroup`、`ActivityRow`、`PendingRow`、`Composer`（保留）。
- 统计页：`StatsTabBar`、`PeriodNavigator`、`SummaryStrip`、`HeroBehaviorCard`、`BehaviorRow`、`SelfControlSection`、`BehaviorDetailSheet`、`ReviewSheet`。
- 复盘：`ReviewSheet` 按 `sections` 渲染 `【标题】` + 正文；`sections` 为空时把 `content` 当纯文本；「建议」段保留编号，不额外套卡片。
- 图表：主卡 / 详情 / 时段分布用 `fl_chart` 的 `BarChart`；不引入新依赖。
- 原话展开：最多 2 行，超出省略；不做点击展开（后续可加详情）。

### 10.5 导航

- 保留今日页右上角的统计/设置入口。
- 统计页支持查询参数：`/stats?tab=day&date=2026-11-17`，用于「已记到 11/17」的跳转。
- 补记提示的「查看」→ `/stats?tab=day&date=<目标日期>`。

---

## 11. 视觉规范

### 11.1 层级

- 今日页不做卡片，靠时间轴、留白和字号分层；只有输入框是容器。
- 统计页只有「最值得关注」是卡片；其余是行。
- 区块标题 11px / 600 / 字距 0.04em / 次级色；不再加「眉毛」式英文标签。

### 11.2 颜色

主色沿用 `#2E7D6F`；分类只用 6px 小色点，不大面积上色。

| 分类 | 色值 |
| --- | --- |
| 运动 | `#2E7D6F` |
| 工作 | `#5B7C99` |
| 学习 | `#7A6BA8` |
| 生活 | `#B08A4F` |
| 社交 | `#C26B8A` |
| 休息娱乐 | `#D9862F` |
| 健康 | `#A45C5C` |
| 其他 | `#8A958F` |

上升用主色、下降用 `#C9483B`、无变化用次级色。`did_not` 用「忍住」文字标签 + 空心点，不靠颜色单独区分。

### 11.3 字体与数字

- 沿用 Material 默认中文字体；不引入 Web 字体。
- 数字统一 `FontFeature.tabularFigures()`，统计数字右对齐。
- 字号：活动标题 15/600、meta 12/400、区块标题 11/600、统计大数字 22/600、行内数字 13/600。

### 11.4 间距

- 页面左右 16；分组间距 12；行内 6；时间轴竖线 1px，距左 8。
- 不堆阴影；卡片圆角 12，行分隔用 1px `#EDF2EF` 或留白。

---

## 12. 异常与边界

| 场景 | 处理 |
| --- | --- |
| 无网络 / 超时 | 页面错误态 + 重试；输入框保留原文 |
| 401 且刷新失败 | 显示错误；token 已被 `ApiClient` 清除，重新打开应用会回到登录页（沿用现状） |
| 解析失败 | 条目 `status=failed`，待解析行 + 重新解析 |
| 解析成功但 0 活动 | 待解析行显示「没识别出行为」，可重新解析 |
| 多活动 / 跨时段 | 按活动拆到各自时段；原话只在最后一条活动下出现 |
| 跨天补记 | 归属 `occurred_at` 那天；发送后提示目标日期 |
| 未来周期 | 下一期按钮禁用；接口允许返回空 |
| 单条 500 字上限 | 客户端限制并提示 |
| 同一 `request_id` 重发 | 沿用现有幂等逻辑，返回已有条目 |
| 行为同义拆分 | 已知风险；先按 `behavior_key`，后续做合并 |
| 跨过午夜 | 页面打开期间不自动换日（沿用现状）；下拉刷新后按新日期请求 |

---

## 13. 测试与验收

### 13.1 后端

- `tests/test_stats_period.py`：
  - week/month/year 的归一、区间、上期；
  - 行为聚合：did / did_not / 时长 / 上期 / 趋势长度 / `by_time_of_day`；
  - 空周期、未来周期；
  - 跨时区边界（23:30 归当天）；
  - 跨用户隔离；
  - 与 `/stats/day`、`/stats/week` 的合计一致。
- `tests/test_stats_day_view.py`：
  - timeline 字段、raw_text、input_at；
  - pending_entries（failed / 0 活动 / 软删除排除）；
  - 补记归到 occurred_at 那天；
  - 多活动条目按 entry_id 去重（客户端逻辑在 widget 测试覆盖）。
- `tests/test_summaries_review.py`：
  - payload 含行为聚合、`by_time_of_day`、最近 30 条（倒序）、上期复盘原文；
  - 最近活动取的是最后 30 条，不是前 20 条；
  - 上期复盘按同 `period_type` + 上一期 `period_start` 查找；没有时传「无」；
  - `split_sections` 解析五段；无标题返回空数组；
  - 旧总结（m4-v1）返回空 `sections`、`content` 不变；
  - 缓存 / `force` / `stale` 行为不变。
- `tests/test_parser_time_default.py`：
  - `unknown` + 现在 → minute/exact；
  - `unknown` + 较早时间 → 不变。
- `tests/test_prompt.py`：版本与规则文本更新。
- 现有测试全部通过；`uv run pytest -q`。

### 13.2 客户端

- 模型解析：`DayView`、`PeriodStats`、`BehaviorStat`（含 `byTimeOfDay`）、`TrendPoint`、`Summary`（含 `sections`）。
- `DayViewController`：send 后重新加载、reparse、幂等 request_id。
- 今日页 widget：分组、时间标签（minute/hour/period/day）、did_not、效果词截断、待解析、空/错/加载。
- 统计页 widget：页签切换、翻页/禁用、主卡选择（变化最大 / 退回首行）、行为榜、克制区、详情弹层（含时段分布）、空/错。
- 复盘 widget：五段渲染、`sections` 为空时纯文本、重新生成、422/502/stale。
- 仓库测试更新：`stats_repository`、`entries_repository`、`summary_repository`。
- `flutter analyze` 无告警；`flutter test` 全绿。

### 13.3 手工验收

1. 10:23 输入「做了十分钟的壶铃锻炼」→ 今日页显示 `10:23 壶铃 10 分钟`；周统计 `壶铃 1 次 10 分钟`。
2. 14:00 输入「今天上午跑了半小时，感觉很不错」→ 今日页归到上午，显示 30 分钟 + 感觉很不错，不显示 14:00 作为发生时间。
3. 今天输入「昨天跑了半小时」→ 今天的今日页不出现该活动，SnackBar「已记到 11/17」，跳转后日视图可见。
4. 输入「早上没玩手机，忍住了」→ `did_not`、忍住、自律、无时长。
5. 周/月/年切换、翻页、回到本周；空数据空态。
6. 复盘：造一周「下班后躺床上刷短视频」的数据，生成周复盘，确认：
   - 五段齐全；
   - `【本期事实】` 写出晚上次数/时长；
   - `【建议】` 1–3 条且有触发场景/动作/衡量，动作能 10 分钟内启动，至少一条是「如果…就…」；
   - `【下期观察】` 可量化。
7. 下一周减少刷短视频后重新生成，`【上期对照】` 引用上一条观察点并说明变化。
8. 复盘缓存、重新生成、422、502。
9. 刷新页面 token 不丢（Web 登录态沿用）。

---

## 14. 发布与回滚

- 无数据库迁移；`alembic` 不变。
- 发布顺序：后端（新接口 + day 扩展 + 解析/复盘提示词）→ 客户端。
- 旧接口保留；`/summaries` 响应只增加 `sections` 字段，旧客户端忽略即可。
- 回滚：客户端回退即可；后端改动是增量，旧客户端仍可用旧接口。
- 部署：重建 API 镜像（源码 COPY，无 bind mount）；客户端重新构建 Web/App。

---

## 15. 风险与后续

| 风险 | 影响 | 对策 |
| --- | --- | --- |
| 提示词 m2-v4 影响解析准确率 | 否定/拆分回归 | 重跑 50 条评估 + 手工 3 条时间样例 |
| 复盘建议泛泛而谈/编造 | 用户不信任 | 输入给足事实与上下文；提示词强制引用日期/时段、建议带触发/动作/衡量；人工验收 |
| 复盘分节格式不稳定 | UI 显示乱 | 服务端 `split_sections`；失败降级为纯文本 |
| 复盘成本变高 | 费用/延迟 | 输入上限（20 行为 + 30 活动 + 800 字上期）；缓存；限流沿用 10/min |
| `behavior_key` 同义拆分 | 跑步/晨跑分成两条 | 先接受；后续做别名合并/手动合并 |
| 补记提示依赖 SnackBar | 用户可能错过 | 统计页日视图可回看；后续加「最近补记」入口 |
| 年视图 5 年趋势性能 | 慢查询 | 只取必要列；超阈值再加 SQL 聚合 |
| 今日页仍按设备本地日期 | 跨时区偏差 | 与现有 `users.timezone` 保持一致；后续可读用户时区 |
| 旧统计组件删除 | 测试改动大 | 同步更新测试；保留旧接口 |

后续可做：复盘历史列表 + 置顶观察点、日历热力图、编辑原话/活动、行为别名合并、年复盘、标签浏览、搜索、桌面小组件。

---

## 附录 A：今日页时间线伪代码

```
groups = [morning, afternoon, evening, night, unknown]
for entry in entries_recorded_this_day:
  if entry.failed or entry.activities.empty:
    add pending row to group(input_at)
for activity in activities_of_this_day:
    group = group_of(activity)
    add activity row to group
for group in groups:
    render header
    render rows sorted by occurred_at
    render raw_text once per entry (last activity in the day)
```

## 附录 B：主卡选择伪代码

```
candidates = behaviors.where(b => b.didCount >= 2)
best = candidates
  .sortedByDescending(b => |b.didCount - b.previousDidCount|)
  .thenByDescending(b => b.didCount - b.previousDidCount > 0)
  .thenByDescending(b => b.didCount)
  .thenBy(b => b.behaviorKey)
  .firstOrNull
if candidates.isEmpty:
  best = null
elif score(best) == 0:
  best = candidates.maxBy(b => (b.didCount, b.durationMinutes))
```

> 不退回 `did=1` 的行为；没有 `did>=2` 候选时主卡显示空态「本期没有「做了」的记录」。
