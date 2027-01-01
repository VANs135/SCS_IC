# 铁幕（SCS_IC）联机大规模对局性能优化方案

状态：执行中（2027-01-01）

本方案与 `E:/Project_SCS/SCS/docs/SCS联机-大规模对局性能优化方案.md` 同口径，针对铁幕独立仓库同步实施；承压剧本为 `iron-curtain` 任意剧本（10.1–10.8），默认取大剧本 10.1 与单位较多的剧本组合。

## 目标与不变量

- 规模假设：单回合上千步，整局十几回合、累计数万到十万步；4V4、PVE、网页中继、桌面直连全覆盖。
- 单步额外开销与总步数无关，禁止 O(步数²)。
- 撤销栈、回执、战报、命令日志、离线队列全部有界。
- 规则步进留在裁判；视图、校验、落盘、广播、UI 刷新按批/帧合并。
- 决策/战斗/待选/空袭/增援/阶段/终局/撤销/重同步边界立即 flush。
- 新能力通过 HELLO 能力位协商，旧客户端保持单步全量兼容。

## 现状瓶颈

1. `MatchSession._handle_command/_handle_answer` 每步 `snapshot()` 深拷贝全状态、每步 `_persist()` 写完整局面。
2. `NetMatchStore.append_commit` 每步追加完整 snapshot（约 30KB+）。
3. `_committed_for_seats` 每步为每席构造完整视图；`_view_base` / `_view_base_with_suits` 遍历全单位。
4. 客机 `ViewMirror.apply` 全量搬运、`app` 每次变化整轮 `_refresh()`。
5. `GameState.undo_stack` 每步保存完整 `_capture_state()`（有上限但较重）。
6. 网页房主 `store=null`，刷新/关页即失局；`relay_lobby.mjs` 大厅账本纯内存。
7. 部分规则/专规热路径可能存在每步全图扫描，需 profile 实测。

## 总体架构

事件日志 + 滚动检查点 + 批量视图投影：

- 权威侧：当前状态 + 紧凑命令日志 + 有界撤销/回执 + 滚动检查点；
- 传输侧：批量事务执行 + 批次级 delta 视图补丁；
- 客户端：只维护当前状态投影，增量应用 + UI 节流；
- 恢复侧：最近检查点 + 有限尾部重放；重连只发最新视图。

## 分阶段实施

### 阶段 0：基线与压力用例
- 新建铁幕大剧本压力用例，默认载入 `iron-curtain` 10.1（15 回合、全图大战），可切换任意 10.x。
- 记录单步耗时、snapshot/view 大小、committed 字节、落盘量、客机 apply 时间。
- profile 规则与专规热点，确认 snapshot 不含无界历史。

### 阶段 1：裁判批处理与历史分离
- `execute_batch`：批内逐条规则执行/回执，批边界统一投影/落盘/广播；批级回滚。
- `batchCommit` 能力位与区间 seq；决策边界截断 flush。
- 撤销紧凑化评估、战报/历史字段有界确认。
- `pump_ai_batch(budget_ms)` + `DirectHost._pump_ai` 时间预算批处理。
- 按 profile 优化铁幕规则热点（补给、空袭、Run-Up、空军等）。

### 阶段 2：持久化与恢复
- `NetMatchStore` 检查点 + 紧凑命令日志，滚动检查点与旧日志裁剪。
- `restore_from_snapshot` 共用恢复链路；网页 `/relay/hoststate` 存最新检查点 + 有限尾部。
- 离线席位 `needs_resync` 不堆积历史；中继队列/账本设上限。

### 阶段 3：视图增量与网络合并
- `deltaView` + 每席基线 + `viewPatch`（fields/deletedFields/units/removedUnits）。
- 补丁异常/基线不连续/撤回/补同步自动回退全量。
- `ViewMirror.apply_delta`；客机节流刷新 10–15Hz，关键边界立即刷新；发送端合并未发批次。

### 阶段 4：网页大厅与中继账本统一持久化
- `relay_lobby.mjs` `snapshot()/restore()`；`relay_server.mjs` 合并 `relayRooms + lobby` 单一原子账本。
- 启动一致性对账、席位离线重置、单实例约束、共享黄金用例。

### 阶段 5A：网页房主刷新原房恢复
- localStorage 保存房主身份 + `/relay/hoststate` 检查点 + 原房原 key 接管 + 客机续局重连。

### 阶段 5B/5C（后续）
- 中继协调 `hostEpoch` 裁判接管；Godot headless 裁判服务。

## 验收指标

- 单回合 1000 步：committed 条数几十条级别，单批主机投影/补丁/校验 10–15ms 内。
- 15 回合长局：内存/日志/账本有界，客机刷新与帧耗时有界。
- 长局后重连、崩溃恢复、掉线队列、批边界 flush、旧客户端兼容、全量联机回归通过。
- Node 单实例重启等待室/房间可恢复；网页房主刷新可回原房原席。
