# 铁幕（SCS_IC）联机大规模对局性能优化 TODO

对应方案：[SCS联机-大规模对局性能优化方案.md](SCS联机-大规模对局性能优化方案.md)

## 阶段 0：基线测量与压力用例
- [ ] 新建铁幕大剧本压力用例，默认加载 `iron-curtain` 10.1，支持切换任意 10.x
- [ ] 统计单步耗时、snapshot/view 大小、committed 字节、落盘量、客机 apply 耗时
- [ ] 模拟单回合 1000 步与 15 回合长局（含 AI 连续行动）
- [ ] profile 铁幕规则与专规热点并登记
- [ ] 确认 `snapshot()` / `_capture_state()` 不含 undo_stack 与无界历史

## 阶段 1：裁判批处理与历史分离
- [ ] `MatchSession.execute_batch(seat, commands[])`：批内逐条规则执行/回执，批边界统一投影/落盘/广播
- [ ] 批级回滚（批开始一次快照），失败不留半修改
- [ ] 协议能力位 `batchCommit` + 批 `committed` 的 `seqFrom/seqTo/baseSeq`
- [ ] `ClientSession` 接受连续序号区间；决策/战斗/待选/阶段边界强制 flush
- [ ] 撤销栈保持上限并评估紧凑逆操作；历史字段确认有界
- [ ] `MatchSession.pump_ai_batch(budget_ms)` 与 `DirectHost._pump_ai` 时间预算批处理
- [ ] 按 profile 结果优化铁幕规则热点

## 阶段 2：持久化与恢复改造
- [x] `NetMatchStore` 检查点 + 紧凑命令日志，滚动检查点保留 1–2 份并裁剪旧日志
- [x] `restore_from_snapshot` 共用恢复入口（本地 `resume` 与网页房主检查点共用）；空快照/内容清单不一致明确拒绝
- [ ] 状态哈希校验与有限尾部重放校验
- [x] 网页房主检查点异步上报 `/relay/hoststate`（压缩快照文本上限 2MB，节流 2s 仅变化时上报，失败退避不阻塞消息）
- [x] 网页房主刷新原房恢复（阶段 5A）：localStorage 身份保存/清理、启动自动取回检查点续开、在线客席自动补 welcome 重绑
- [x] 离线席位 `needs_resync`，重连发最新 welcome；中继队列/账本设上限

## 阶段 3：视图增量与网络合并
- [x] HELLO `deltaView`；每席 `last_sent_seq/last_sent_view`
- [x] `viewPatch` 生成与异常回退全量
- [x] `ClientSession` 补丁应用 + `view_stamp` 校验；`ViewMirror.apply_delta()`
- [ ] 发送端合并未发批次；决策/战斗/阶段/终局立即 flush
- [x] 客机 UI 节流刷新 10–15Hz，本席操作与边界立即刷新

## 阶段 4：网页大厅与中继账本统一持久化
- [x] `relay_lobby.mjs` 增加 `snapshot()/restore(data)`
- [x] `relay_server.mjs` 合并 `relayRooms + lobby` 单一原子账本
- [x] 启动一致性对账与席位离线重置；单实例约束；共享黄金用例

## 阶段 5A：网页房主刷新原房恢复
- [x] localStorage 保存房主身份并正常结束清理
- [x] 抽取 `restore_from_snapshot`
- [x] 刷新后原房原 key 接管中继房，客机续局重连验证

## 阶段 5B/5C：后续规划
- [ ] 中继协调 `hostEpoch` 裁判接管
- [ ] Godot headless 裁判服务

## 验收
- [ ] 单回合 1000 步：committed 条数几十条级别
- [ ] 15 回合长局：内存/日志/账本有界，客机帧耗时稳定
- [ ] 长局重连、崩溃恢复、掉线队列、批边界 flush、旧客户端兼容通过
- [ ] 全量既有联机回归通过

## 本轮已落地（2027-01-01）
- [x] `tests/test_net_stress_large.gd`：支持 `iron-curtain` 任意 10.x（默认 10.1），测单步耗时、消息字节、落盘字节、snapshot/view 大小
- [x] 增量视图补丁：HELLO `deltaView`、每席基线、`viewPatch`、超大/撤回/错基线自动回退全量；`tests/test_net_delta_view.gd` 19/0
- [x] 客机补丁浅拷贝应用 + `view_stamp` 校验 + 变化累计；`ViewMirror.apply_delta()`；app 接入
- [x] `MatchSession.pump_ai_batch()` + `DirectHost._pump_ai` 时间预算批处理
- [x] `NetMatchStore` 紧凑增量补丁日志（兼容旧格式）+ 持久日志句柄 + 数字归一回读
- [x] 网页大厅+中继合并单一原子账本 `scs-ic-relay-rooms.json`、`snapshot()/restore()`、Node `tests/test_web_lobby_persist.mjs` 21/0
- [x] 局部回归：`test_ic_net` 79/0、`test_net_overlay` 0 fails、`test_board_touch` 0、`test_net_direct_autoreconnect` 24/0、`test_net_phase_lock` 0、`test_net_repeated_reject_pending` 0、`test_ic_net_pve_combat_loss_cap` 3/0、`test_ic_pve_resume` 9/0、`test_net_backup_restore`、`test_web_lobby_persist` 21/0；10.1 100 步压测 5.20ms/步、日志 431B/步、平均消息 522 字符

### 第二批已落地（2027-01-01）
- [x] `NetMatchStore` 滚动检查点裁剪：写新检查点时只裁掉上一代检查点（`.prev`）已覆盖的日志，保留最近一段供回放；首代检查点区间不动，裁剪失败不影响检查点有效性；`tests/test_net_store_trim.gd` 19/0
- [x] 离线席位 `needs_resync`：掉线超宽限后清增量基线、不再生成/下发该席 committed；重连 welcome 清标记重建基线；`DirectHost` 巡检见中继席位回线后主动补 resync welcome；`tests/test_net_offline_resync.gd` 17/0
- [x] 中继队列上限：除条数上限 5000 外增加每方向 2MB 字符上限 `MAX_QUEUE_CHARS`，超限丢最旧保留最新；载入统一扣减/恢复记账；`tests/test_web_relay_queue_limit.mjs` 13/0
- [x] 既有联机回归与压测：离线/检查点/中继队列/增量视图/直连重连/阶段锁定/网页中继内存裁判等用例通过

### 第三批已落地（2027-01-01）
- [x] `MatchSession.restore_from_snapshot(snap, store, matchId)`：`resume` 改为复用；空快照/作品内容清单不一致明确拒绝；`tests/test_net_hoststate_resume.gd` 27/0
- [x] 中继 `/relay/hoststate`：`POST` 仅房主 key 可写、rev 递增、超 2MB 返回 413 且不覆盖旧检查点，支持 `{gzip}` 请求体；`GET` 读回 `{rev,savedAt,state}`；检查点随统一账本落盘/恢复；房主 leave 后检查点与客席队列保留，原房原 key 可重新接管；`tests/test_web_relay_hoststate.mjs` 28/0
- [x] `DirectHost` 中继房主节流 2s 异步上报压缩检查点（`build_host_state/encode_host_state/decode_host_state`，仅在 seq/游标变化时上报，失败退避不阻塞消息，超限不重试直到变化）；`start_relay` 支持 `continuation` 沿用原房间/原 key/原游标
- [x] `DirectMatch.resume_relay_host(host_doc, tree, origin)`：用检查点恢复会话并以原身份续开中继房主
- [x] 回归：`test_web_relay_queue_limit` 13/0、`test_web_lobby_persist` 21/0、`test_net_web_inmemory` 21/0、`test_net_offline_resync` 17/0、`test_net_store_trim` 19/0、`test_net_delta_view` 19/0、`test_ic_net` 79/0、`test_ic_pve_resume` 通过

### 第四批已落地（2027-01-01）
- [x] 网页房主刷新原房恢复（阶段 5A）：`DirectMatch.save_web_host_identity/load_web_host_identity/clear_web_host_identity`（localStorage 保存房间/双 key/matchId/席位，`_close_direct` 正常结束清理）；`DirectMatch.RelayHostResume` 异步 GET `/relay/hoststate`；`home` 启动自动恢复并切回网页联机页，失效码清理本地身份
- [x] `/relay/hoststate` GET 响应附带各客席在线快照 `peers/peerOnline`；续开房主据此在 `start_relay` 补建已认证伪连接并补发全量 welcome，客机无需先吃一次 NOT_JOINED
- [x] 集成回归 `tests/test_net_web_host_resume.gd` 28/0（本地 8787 中继）：刷新前客机指令同步 → 检查点上报 → 取回续开 → 原房/原 key/原序号恢复 → 客机自动拿回 welcome、光标及续局凭证重入均通；`tests/test_web_relay_hoststate.mjs` 32/0

### 第五批已落地（2027-01-01）
- [x] 客机 UI `_refresh()` 节流：`_process` 帧循环中的网络局面变化按 `NET_UI_REFRESH_MS = 80ms`（约 12.5Hz）合并，挂起后补刷一次；本席操作回执、补同步 welcome、待选/插入/炮击边界、拒绝回执、终局与 `_net_reset_view_cache` 仍立即刷新；手动 `_net_poll()`（非 `_process` 路径）保持立即刷新兼容既有调用；`tests/test_net_ui_refresh_throttle.gd` 12/0
- [x] 回归：`test_net_phase_lock`、`test_net_repeated_reject_pending`、`test_ic_net_undo`、`test_net_overlay`、`test_ic_airwar_ui` 187/0 均通过

### 待继续（下一批）
- [ ] `T_COMMAND_BATCH` 玩家批量事务与区间 seq
- [ ] 中继协调 `hostEpoch` 裁判接管（5B）
- [ ] 发送端未发批次合并（中继 outbox 已按条数/字符双上限合批，直连/网页待统一核对）
- [ ] 15 回合 / 5 万步长局压测与铁幕规则热点 profile
