# Iron Curtain（SCS #23）接入交接 · Godot 4.8 新工程

2026-12-25 · 仓库 `E:\Project_SCS\SCS_IC`（Godot 4.8.stable）

## 1. 这是什么

在既有 SCS 通规集程序（`E:\Project_SCS\SCS`，Godot 4.7.2）基础上，复制引擎到独立新工程
`SCS_IC` 并升级到 **Godot 4.8**，接入《铁幕》专规集，成为可开局的第五本作品。
通规集内核、装配层、其余四作（罗斯托夫/INS/FJ/AFB）原样保留，默认作品仍是 `rostov-41`。

> **2026-12-26 拆分**：本仓已拆成 **只带 Iron Curtain 一本** 的独立程序——四作的
> `scripts/works/*`、`data/works/*`、四作素材（算子/地图/标记/立绘）、四作工具与四作用例全部移出，
> 留在 `E:\Project_SCS\SCS`（四作那个程序）。下面第 1 节「其余四作原样保留 / 默认作品 rostov-41」
> 是拆分前的状态；拆分后 `WorkRegistry.default_id()` 就是 `iron-curtain`，默认剧本 `10.3`。
> 拆分与本轮浮窗收紧的逐项记录见 `docs/待办事项-IC-2026-12-25.md` 末尾「2026-12-26 拆分」。

- 作品 id：`iron-curtain`，数据目录 `data/works/ic/`，作品脚本 `scripts/works/ic/`
- 剧本：10.1–10.8（规则书有正文）；10.9–10.12 仅模块存档、规则书无正文，**未列入** scenarios
- 默认剧本：`10.3`（1962 苏军进攻，直接开战，最易验证）
- 双方：`nato`（北约）/ `wp`（华约）

## 2. 数据来源与隔离

用户正在修改铁幕地图库。本工程从 **冻结快照** 装配，与用户后续修改隔离：

- 快照清单：`_工作文件/ic/快照清单.md`（来源→位置→版本）
- 数据源：`Iron_Curtain/数据库/works-ic`（规则/算子/图表/剧本/增援）+ 地图产物 `_terr/_标定`
- 地图贴图 `assets/map/ic.png`，算子图 `assets/counters/ic/`（1487）+ `markers/`（119）
- 导入器：`tools/import_ic_data.py`（只写本作品目录，打印计数，缺口如实登记；`hexNotInMap` 同时登记初设与胜利点表的缺格）
- 地图库版本：当前快照 **2017 格 / 1756 playable / 113 coastal / 11620 条有向邻接**（2026-12-26 第七批用户补 00 列（B=0 东页边半格）26 格并补 23 个可玩格国别后的状态，逐格哈希见 `_工作文件/ic/src/map/_snapshot.json`）。用户仍在改 live 地图库：`sync_ic_map_snapshot.py --check` 报差异时**不要**在用户改到一半时覆盖快照，等用户改完再 `sync_ic_map_snapshot.py` → `import_ic_data.py` 重导。

## 3. 已实现（可玩）

### 几何（通用 L1 增强，非作品分支）
- `scripts/core/hexgrid.gd` 按 `meta.orientation` 含 "pointy" 切换 pointy-top：
  pixel→cube 距离公式 + 角点 +30°。其余作品（flat-top）不受影响。
- 校验：2017 格、11620 条有向邻接，**邻接距离往返误差 0**。

### 数据包（`data/works/ic/`）
- `map.json`：2017 格（1756 playable / 16 国别齐全），nb 六向邻接 + hexsides 复合 token + 双轴地形（自然+聚落）
- `units.json`：1038 战斗单位（字段规范化：bool/int 去 null，减损面 back_attack/defense/movement）
- 8 本剧本：初设→units、增援→批次、胜利→城市清单/崩溃理由；继承关系（10.2←10.1 等）
- 10 套图表：TEM、双年代 TEC/CRT、道路年份、四轨、核化、化学、空损
- `entry_areas.json`：东缘 A–D 全属 WP；`markers.json`、`rules.json`、`profile.json`、`map_boxes.json`（印面盒/轨：TURN 10 格 / TENSION 0..5 / WEATHER / AIRSUP 5 档）

### 作品层（`scripts/works/ic/`）
- `profile.gd`：侧别/配色、堆叠 2（commando/air 豁免）、双年代 phase_order、
  Run-Up 阶段门控（仅增援+移动）、张力掷骰+张力 5 开战、战争回合 NATO 崩溃检定、
  地形 MP（mech/leg）、道路年份分级（movement_step_cost 精确）、渡口/柏林/禁入国、
  多地形取最高、空移（忽略 EZOC/敌军、1MP/格）、突袭需 exploit、
  1945 简式补给（战斗瞬间 OOS→CRT DRM）、VP（城市分/崩溃理由）、格号归一、回合轨、
  印面盒/轨标记联动（`map_box_marks`：TURN / TENSION / WEATHER / AIRSUP 按 state 落槽，标定见 `data/works/ic/map_boxes.json`）、
  work_state 快照（mode/tension/air_sup/weather/runup_turn/war_turn）
- `rules.gd`：条款/图表加载、张力轨、空优轨、道路年份、崩溃理由（地理）、
  1945 OOS DRM、**1962 三段骰 CRT 结算**（逐堆攻方损/逐单位守方损/单次撤退骰）
- `tables.gd`：TEM/TEC/CRT 双年代取表器（年代分界数据驱动 eraSplit）

### 通用 L1 钩子（沿用既有 has_method 模式，无作品分支）
- `roll_combat`：新增 `roll_combat_work` 作品级结算入口（空返=回退通规 CRT）
- `_combat_strengths`：新增 `combat_roll_modifier_at(state,target,ids,overrun)` 优先变体
  （FJ 的三参 `combat_roll_modifier` 不受影响）
- 1962 强制逐单位损失经 `protected_from_combat_loss`（仅战斗损失，撤退折损走独立队列不受影响）

## 4. 验证

- 装配测试 `test_work_modules`：**PASS fails=0**（五作）
- IC 专项 `tests/test_ic_work.gd`：**40 项全过 fails=0**
- 加载冒烟（8 本逐本载入+推进阶段）：**fails=0**
- 门禁：层界 **通过**、系列溯源 **通过**、母版纪律 **IC 零新增违规**
- 算子整包 `pack_iron-curtain.res`：1553 张全覆盖，`test_counter_pack` **fails=0**
- 全量非 AI 回归（`_工作文件/run_all_no_ai.ps1`，Godot 4.8，302 个测试文件）：
  截至交接已完成 173 项，**除下列 3 项外全绿**；完整运行后台继续，汇总见 `_工作文件/r99_all_tests.log` 的 TOTAL 行。
  大量联机跨进程测试（net_accept/net_board/net_ins 等）通过，证明通用 L1 改动未破坏联机同步。

### 既有问题（源仓库同样存在，非本次引入）
- `test_barrage_system`：8 FAILURES（FakeState 缺 can_barrage；已用源仓库 4.7.2 复跑确认同样 8 FAILURES）
- `test_home_menu`：1 FAIL（pve AI 档位 got=4 want=3，源仓库联机/AI 改造中的失配；作品计数检查通过）
- `test_counter_pack`：回归早期 IC 整包未烘时红 2 项；**烘焙 pack_iron-curtain.res 后复跑 fails=0**（已修）
- 母版纪律门禁：18 条违规全在 ins/rostov/afb（源仓库既有字面量），IC 脚本零违规

## 5. 已知缺口（数据已入库，专用执行器/窗口后续接）

- **空战**：任务盒（Superiority/Strike）翻面选定、潜在损失掷骰与恢复自动结算（airWar/air_loss 数据已入）
- **核化/化学打击**：声明阶段、打击表结算、永久/逐回合标记（nuclear/chemical 数据已入）
- **两栖/空降登陆**：Special Assets Box 出发、地形/天气/空优门控（landings 数据已入）
- **Run-Up 逐堆续掷骰**：每堆移动后掷 1 骰、掷 1 结束阶段的 UI 自动化（当前阶段门控+张力轨已接）
- **1945 战争增援精确时序**：Run-Up 长度可变，战争增援按名义 5+回合排程（开战实际回合偏移待接）
- **分类入场选择**：NATO 按 POMCUS/Port/本国城市等类别选入场格（当前用 OOA 印面 location）
- **地图缺口**：用户已补齐 B=35（第三批）与 B=0/00 列（第七批），8 本剧本 `hexNotInMap` 均 `[]`、`MAP_GAPS` `[]`（30.0 Wrocław 落位，10.6/10.8 Wrocław 1 VP 恢复；8 大城误判/沿海 Ocean 误判如仍有由用户地图库自行继续修）
- **崩溃理由战略项**：核化/化学释放不对称、北方海路威胁（依赖特种弹药执行器）；地理项（鲁尔三城/莱茵河西）已接

## 6. 运行

```powershell
cd E:\Project_SCS\SCS_IC
& 'E:\godot\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe' --path .
# 主菜单选 Iron Curtain → 剧本 10.3 开局
```

重烘整包（改算子图后）：
```powershell
& 'E:\godot\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe' --headless --path . --script res://tools/bake_counter_pack.gd
```

## 7. 纪律

- 一个值只有一个来源；作品印值住 data/works/ic 或作品脚本；年代分界 eraSplit 住数据
- L2 无剧本号/年份字面量（母版纪律 IC 零违规）；L1 钩子通用无作品分支
- `_工作文件/`（快照/探针/回归日志）不提交；只提交主要程序与正式数据
- 未经授意不跑 ai-selfplay、不推送远端