# Iron Curtain（SCS #23）接入交接 · Godot 4.8 独立工程

2026-12-26 · 仓库 `E:\Project_SCS\SCS_IC`（Godot 4.8.stable）

## 1. 这是什么

`SCS_IC` 是**纯《Iron Curtain（铁幕）》一本**的独立程序：SCS 1.8 通规内核 + IC 作品层 + IC 数据包。
原四作（Autumn for Barbarossa / Fallschirmjäger / It Never Snows / Rostov '41）及其素材、工具、测试
留在 `E:\Project_SCS\SCS`（Godot 4.7.2），本仓不再包含。

- 作品 id：`iron-curtain`，数据目录 `data/works/ic/`，作品脚本 `scripts/works/ic/`
- 默认作品：`iron-curtain`；默认剧本：`10.3`
- 双方：`nato`（北约）/ `wp`（华约）
- 剧本：10.1–10.8（规则书有正文）；10.9–10.12 仅模块存档、规则书无正文，未列入 scenarios
- 全部剧本按 6.0 / 1.2a 从 Run-Up 开局（紧张度 0），到 6.3 开战再进入战争回合

## 2. 数据来源与隔离

用户继续在外部维护 IC live 地图/数据库；本工程只读工程内**冻结快照**，不读也不写 live：

- live 地图库（只读源）：`E:\Project_SCS\Iron_Curtain\图片素材\map\_数据库\{_terr,_标定}`
- live 作品库（只读源）：`E:\Project_SCS\Iron_Curtain\数据库\works-ic`
- 工程快照：`_工作文件/ic/src/map`、`_工作文件/ic/src/works-ic`（清单 `_工作文件/ic/快照清单.md`）
- 引擎数据包：`data/works/ic/`（由 `tools/import_ic_data.py` 生成）
- 地图贴图 `assets/map/ic.png`，算子 `assets/counters/ic/`（+ `pack_iron-curtain.res`）、标记 `assets/markers/`

当前地图快照（`syncedAt=2026-12-27T00:50:12`）：2017 格 / 1825 playable / 125 coastal（可玩格）/
`country` 16 种；8 本剧本 `hexNotInMap=[]`。可玩格缺 `country` 已清零（1825/1825），118 个聚落格
`city_name` 全为真实市名；8.2 河西已按连续 `major_river` 干流割线判定（146 格西岸集合）；
8.2a 的 Hamburg 取地图港标 `46.20`（原文误印 `48.20`，已核实为规则书排印笔误而非 OCR）；
细化清单见《地图数据库侧说明与待修正-2026-12-26》。

刷新链路：

```powershell
cd E:\Project_SCS\SCS_IC
py -3 tools/sync_ic_map_snapshot.py --check   # 只读比对 live 与快照
py -3 tools/sync_ic_map_snapshot.py           # live → 快照（不写 live）
py -3 tools/import_ic_data.py                 # 快照 → data/works/ic（同时重导 works-ic）
```

导入器现状（批次 22 收口）：`work.json` 的 `series/seriesVersion/rulesVersion/dataVersion/status/
dataAudit/rulesAudit/notes` 直接读自 `works-ic/work.json`；剧本透传 `alternateSetup/
alternateSetupNote/errataApplied/errataAppliedViaInherit/victoryNote/firstSideNote/notes`；
`work.modules` 含 `landings/munitions/runup` 路径；`hexNotInMap` 同时登记初设与胜利点缺格。

## 3. 已实现（可玩）

### 通规内核与界面（`scripts/core` / `ui` / `ai` / `net` / `app.gd`）
- 流程/堆叠/ZOC/移动/战斗/撤退/推进/进击/补给/VP/回合轨/增援窗/撤销与存档快照。
- 两段/通用界面：主菜单、设置、盘面、操作手册、参谋本地对话与立绘、盒轨标记（`map_box_marks` 按
  state 落 TURN / TENSION / WEATHER / AIRSUP 四轨）、五扇 IC 浮窗（`airbox/spec/land/ic_opt/runup`，按内容收紧；
  Run-Up 窗宽 288，Run-Up 移动阶段选堆叠时堆叠窗自动让位到其下方/右侧，不再被整块盖住）。
- 盘面即时提示通道：`GameState.push_notice(text, title)` → `notice_event(text, title)` → `app.gd::_on_notice`
  逐条弹顶部 toast（`_notice_queue` 排队，前一条到点后弹下一条）；与 `state.notice`（一次性拦截原因、
  联机错误 detail）分开，不进日志、不参与规则。作品层只管在掷骰处调用。
- 主菜单纯 IC 化（北约/华约卡、PVE 选边、版本行 Godot 4.8）。

### IC 作品层（`scripts/works/ic/`）
- `profile.gd`：侧别/配色、堆叠 2（commando/air 豁免）、Run-Up 阶段门控、紧张度掷骰+6.3 开战、
  顶栏时间/天气芯片 3.2（Run-Up「Run-Up N · 紧张度 N · 天气 晴朗」/ 战争回合「战争回合 N/10 · 天气 浓雾/晴朗」，
  悬停与点开列出 3.2 效果）、专规掷骰盘面提示（3.2 天气骰 / 6.1 紧张度骰 / 6.3 开战 / 8.2 崩溃检定 / 7.5d 入核化格），
  战争回合 NATO 崩溃检定 8.1、地形 MP/道路年份/渡口/柏林/禁入国、多地形取最高、空移、
  1945 简式补给 DRM、VP（城市分/崩溃理由）、增援入口 5.3/9.1/POMCUS/2.3b 选项、map_box_marks、
  work_state 快照、AI 判胜 `ai_victory` / 简报 `ai_brief`。
- `rules.gd`：条款/图表加载、紧张度轨、空优轨、道路年份、8.2 崩溃五理由（含 8.2a 海道、8.3 核袭占格）、
  1945 OOS DRM、1962 三段骰 CRT 结算、`west_of_rhine_hex_set`（从 `33.31` 沿连续 `major_river`
  干流做割线，西侧五种国别可玩格 BFS = 146 格；割线/种子缺失或割线没封住（摸到东岸锚点 `33.31`）时返回空集，不再退回 `B>=30` 近似）。
- `tables.gd`：TEM/TEC/CRT 双年代取表器（`eraSplit` 数据驱动）。
- `airwar.gd`：7.3 空战四步 + 7.4 地面打击（五盒名册、热座保密指派、空优/潜在损失/损失结算/Recovery/增援）。
- `munitions.gd`：7.5 核化/化学释放、打击、标记、7.5d 进场检定与回合末移除 Chem。
- `landings.gd`：7.6 / 2.3b Special Assets Box 空降/两栖登陆、5.1a 堆叠口径、空优门控。
- `runup.gd`：6.0–6.3 逐堆移动+续掷骰 6.0f（结果弹盘面提示）、整备 6.2a、6.0c 铁幕限制、6.1 紧张度轨、6.3 开战。

### IC 数据（`data/works/ic/`）
- `map.json` / `units.json`（1038 战斗单位）/ 8 本 `scenario_10_*.json` / 10 套图表 /
  `rules.json` / `profile.json` / `tracks.json` / `roads.json` / `nuclear.json` / `chemical.json` /
  `air_loss.json` / `entry_areas.json` / `markers.json` / `map_boxes.json` / `pomcus.json`。
- 当前重导版本：`dataVersion=2026-12-26a`、`status=four-layers-ready`、`dataAudit.round=3`。

## 4. 验证

```powershell
$godot = 'E:\godot\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe'
& $godot --headless --path E:\Project_SCS\SCS_IC --script res://tests/test_ic_full_game.gd
```

- `test_ic_full_game`（批次 23 新增）：8 本剧本 × 2 种子共 16 局，从 Run-Up → 开战 → 10 战争回合 → `game_over` 全流程断言，`pass=304 fails=0`。
- 定向回归（批次 28 后）：`test_ic_work` 67、`test_ic_entry` 151、`test_ic_landings` 108、`test_ic_citypoints` 83、
  `test_ic_special_munitions` 284、`test_ic_runup` 220、`test_ic_ai_victory` 301、`test_ic_map_tracks` 114、
  `test_ic_map_col0` 86、`test_ic_mapmove` 78、`test_ic_home_side` 53、`test_ic_supply_rhine` 32、
  `test_ic_reinf_window` 122、`test_ic_alt_setup` 133、`test_ic_options_ui` 70 全 PASS。
- 全量无 AI：`_工作文件\run_all_no_ai.ps1`（跳过 `test_ai`，不跑 `ai-selfplay`）；批次 28 后
  `_工作文件/r99_all_tests.log` 的 TOTAL 行为 `PASS=2885 FAIL=0 ERR=0`（46 支；`test_ic_ai_airwar`
  自身汇总 `passes=36` 不计入 `PASS ` 行统计；UI 测试自身 `pass=` 汇总同理）。
- 门禁：`tools/check-layer-edges.ps1`、`tools/check-series-provenance.ps1`、`tools/check-master-discipline.ps1` 均通过（exit 0）。
- 解析探针：`_工作文件/parse_all.gd`（`PARSE total=120 bad=0`）。
- 无头冒烟：`& $godot --headless --path E:\Project_SCS\SCS_IC --quit-after 60`（exit 0，无脚本错误）。

## 5. 仍未决 / 已知边界

- **地图侧**：批次 26 国界对账后 `country_assign.json → meta.review` 为 `conflicts_pairs=0 / gaps_pairs=0`
  （口径：陆地异国须有 national/iron_curtain/loc_1945 或 sea_line 覆盖，海格跳过）；Elbe-Seitenkanal
  9 条边为 L3 常量（同步测试已进 `test_ic_mapmove`）。可玩格国别、聚落地名、8.2a 港口格（Hamburg 46.20）
  均已核对；live 地图库仍由你维护，程序只读冻结快照。
- **联机**：IC 联机入口已开放（`net_caps.gd::scenario_gate` 对 `iron-curtain` 返回可用）。
  专规动作统一走裁判命令 `ic_action`（白名单 `protocol.gd::IC_ACTION_OPS`）：
  空战 `air_assign/air_confirm/air_superiority/air_potential/air_losses` 与地面打击
  `air_strike_start/air_strike_hex/air_strike_second/air_strike_finish/air_strike_cancel`，
  特种弹药 `spec_release/spec_strike/spec_finish`，登陆 `landing_do`，
  Run-Up `runup_roll/runup_end/runup_assemble`，选项 `opt_pomcus/opt_alt/opt_special`。
  裁判按 `GameState` 与席位校验；空战指派/确认允许非行动方同时下达（7.3b），
  其余按阶段归属方校验。`MatchSession._view_work` 下发 profile `workState`
  （`view_mirror.gd` 经 `restore_work_state` 恢复），并用 `icAirSealed` 对 7.3b
  保密名册按席位裁剪：双方确认前对手飞机盒位抹回 Available、界面显示封存。
  最近一笔专规动作结果随视图 `lastIc` 下发，发令席弹与单机同口径提示/结果卡。
  联机 PVE 的 AI 专规阶段由裁判 `_pump_ic_ai_beat` 代打（空战指派/确认/掷骰、
  特种弹药收尾、登陆、地面打击、Run-Up 续掷骰）。
- **数据/规则**：`rules.json` S3 勘误已改标 L3 作品/剧本 10.5 与 10.6（`affected_clause_ids`
  `IC-10.5` / `IC-10.6`，1983 取 IC5660 4-4-8，原文 5-5-9 仅留 `raw`）；10.5/10.6 `alternateSetup`
  已改 4-4-8，引擎已消费：作品选项窗新增“勘误 S3 备选初设：开/关”按钮（仅 Run-Up 第 1 回合、紧张度 0、
  开局行动前可切换；开＝在 27.28 追加 IC5660 并保留正式初设 IC5722；PVE 下该阵营为 AI 时隐藏）。
  开备选初设后，IC5660 已在图上，到 1983 OOA 战争第 4 回合“4 US Inf Div”批（回合 12）时该批只列其余 3 枚，
  增援窗不显示/不接受 IC5660、自动或手动入场都不会覆盖/传送 27.28 的它；关备选初设时该批仍为完整 4 枚。
  AI 保守策略不主动释放核/化武、不改 9.1/2.3b 选项。
- **口径已定（批次 29，用户裁定 + 原文核对）**：
  - 9.1 POMCUS 指定格被敌进入致 `_entry_last_ok` 失败时，回退到任意可用 POMCUS 格（`_entry_category_hexes`）——保持现状，用户裁定按此。
  - 8.3 核袭占格计入 8.2 全部理由：被 NATO 核袭过的格一律算 WP 占领，8.2 第 5 条“莱茵河以西 ≥3 格”也计这些格（`_west_of_rhine_hexes(state, mun)` 在 WP 非空移进击单位格之外并入 NATO 核袭格；WP 自袭格仍按 8.3a 须有幸存 WP 单位）。
  - 3.1a + TEC Key[1] 原文 “…across hexside this or other terrain features”：全部攻方各自跨到某一种格边战斗地形即生效，所跨类型可不同（`profile.gd::hexside_combat_terrains` 返回去重集合，7.2b 仍只下移一次，3.1c 任一为 No Retreat 即不退）；只要有一个攻方没跨格边地形则整体不生效；Air Mobile 参战一律抵消。
- **发行**：`export_presets.cfg` 已收为纯 IC Windows 预设（输出 `_工作文件/发布/SCS-IC-PC.exe`）。
  批次 34 已装好 Godot 4.8 Windows 导出模板（`%APPDATA%\Godot\export_templates\4.8.stable\`，只取
  `windows_{debug,release}_x86_64{,_console}.exe` + `version.txt`，脚本 `E:\godot\_install_tmp\fetch_tpl.py`）；
  批次 39 首次导出；批次 40 联机开放后重新导出（158,518,448 字节 ≈ 151.18 MiB，2026-12-27 17:28）。包内含 `data/works/ic/*.json`、
  算子图与 `assets/fx/{aircraft/ic,audio,landing,nuke}` 特效素材（导出日志 `_工作文件/t39_export.log`
  可见对应 `.png.import` / `.ctex` 与 `ic_air_art.gd`），不含 `tests/` / `docs/` / `tools/` / `_工作文件/`；
  导出钩子自动摘掉 `_mcp_game_helper` 自动加载（导出后 `project.godot` 未被改动）。
  验收（证据在 `_工作文件/`）：隔离目录（拷贝到 `_工作文件/t39_isolated/`）无头冒烟
  `--headless --quit-after 60` exit 0 无 ERROR（`t39_exe_smoke*.log`）；真窗口用 `PrintWindow` 抓图
  `t39_exe_win_main.png` / `t39_exe_win_board.png` 走通 主菜单 → 单人游戏 → 铁幕作品（8 个剧本 · 2017 格）
  → 选择剧本（10.1）→ 我执北约 → 盘面 / Run-Up 第 1/15 回合、天气晴朗、紧张度 0 / 第 1 回合北约增援窗
  （36.35 两枚单位）/ 参谋立绘渲染正常。退出时的 `WARNING: 1 ObjectDB instance was leaked at exit`（`RefCounted`）
  在编辑器同参数对照（`--headless --quit-after 30`，`t34_edit30_err.txt`）同样出现，属 `--quit-after`
  提前退出路径的既有残留，非导出特有。
- 参谋只走本地（军情/拟案/托管在本机计算，不联网）。

## 6. 运行与重烘

```powershell
& 'E:\godot\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe' --path E:\Project_SCS\SCS_IC
```

重烘整包（改算子图后）：

```powershell
& 'E:\godot\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe' --headless --path E:\Project_SCS\SCS_IC --script res://tools/bake_counter_pack.gd
```

## 7. 剧本选择页与胜利条件窗

剧本页按四作同款模式呈现：**中文标题主名 + 英文原名小字副名**（列表行与简报面板一致，英文过长按栏宽截断、悬停显示全称）。

- 数据链：源库 `_工作文件/ic/src/works-ic/scenarios/scenario_10.<n>.json` 的 `title_zh` / `background_zh`
  → `tools/import_ic_data.py`（`nameZh` / `background`）→ `data/works/ic/scenario_10_<n>.json`
  → `WorkCatalog.scenario()` 透传 `background` → `home.gd` 简报左下「战场背景」块。
  以后重跑「快照刷新 → import_ic_data.py → 重导」不会丢中文名与背景。
- 8 本正式剧本的中文标题：10.1 柏林城里的热闹时光 / 10.2 别把我圈起来 / 10.3 假如我有一把锤子 /
  10.4 波西米亚狂想曲 / 10.5 虎之眼 / 10.6 这是个错误 / 10.7 人人都想统治世界 / 10.8 火不是我们点的。
  `background_zh` 是规则书 10.x 剧本引言的中文意译（只写背景，不搬规则条款）。
- 简报面板左列改为紧凑三行（开局兵力 / 增援 / 空中），下方整块留给「战场背景」：
  标题 10.5pt 琥珀、正文 10pt 自动换行放进 `ScrollContainer`（`vertical_scroll_mode = SHOW_NEVER`，不画滚动条、
  仍可用滚轮上下翻读全文）；VP 合计移到右列标题右端。
- 右列「胜利条件」：有 VP 地点表的剧本（10.1/10.2/10.6/10.8）仍走 VP 地点表；
  没有 VP 地点表的 8.0 主胜利条件剧本（10.3/10.4/10.5/10.7，`victory.type = victoryReasons`）不再写
  「按主胜利条件（4.0）」占位，改由 `profile.main_victory_text()` 给出 8.0/8.1/8.2/8.2a/8.3 中文条件，
  10pt 标题 + 9.3pt 正文同样放进无滚动条滚动区（内容高约 167 > 143，滚轮翻读）。
- 胜利条件窗（`VictoryDetails`）条目里带格号的（VP 地点、计分桥、目标格）渲染为可点链接：
  `app._open_victory_detail()` 把 `state` 与回调传给 `GuideWindow.open_sections(link_state, link_handler)`，
  点击即关闭本窗并由 `_focus_staff_link("", hex)` 把盘面定位（`board.victory_focus`）到该格。
- 回归：`tests/test_ic_scenario_brief.gd`（12 项）覆盖中文标题/背景数据、剧本页文本、背景块、链接入参与格号条目。

## 8. 合成器皮肤（主菜单 → 对局内）

主菜单（`scripts/ui/home.gd`）先换合成器（synthwave）皮肤：深靛玻璃卡 + 青/品红霓虹描边与外发光 + 冷白字；对局内
（`app.gd` / `action_panel.gd` / `setup_panel.gd` / `guide_window.gd` / `hex_tip.gd` / `orientation_guard.gd`）沿用同一套色板：

- 色板：底深靛 `(0.035,0.045,0.100)`；卡 `(0.048,0.060,0.125)` / `(0.062,0.078,0.155)` / `(0.070,0.088,0.170)`；
  冷钢蓝描边 `(0.255,0.395,0.545)`；冰青主强调 `(0.52,0.86,1.0)`；品红霓虹 `(0.86,0.32,0.60)` / 深底 `(0.40,0.13,0.31)`；
  青绿 `(0.30,0.90,0.95)` / 深底 `(0.05,0.26,0.34)`；冷白字 `(0.93,0.96,1.0)`。
- 霓虹发光：`app._style(bg, border, radius)` 对 `radius >= 5` 的按钮/面板自动加同色外发光（`shadow_size=4`，`alpha=border.a*0.45`），
  `radius < 5` 的小格子平涂不发光；手写 StyleBoxFlat 的芯片/横幅/工具栏/结算卡走 `_neon_glow(s, size, alpha)`。
  `action_panel._style`、`setup_panel._style` 同阈值；堆叠窗/初设窗/说明窗体是 10px 青晕；`hex_tip` 4px 光晕；结算卡黑影改 10px 青晕；
  选中的算子行加 3px 冰青晕。
- `board.gd` 只换 `BOARD_BG`（深靛）与 `GRID_COLOR`（冷灰蓝）；地图语义高亮（移动绿/目标红/可选金等）、阵营色、战斗特效、
  盒轨高亮橙与参谋纸质便签保持原样。`menu_icon.gd` 默认白换冷白 `(0.93,0.96,1.0)`。
- 落地方式：`_工作文件/reskin_ui.py`（一次性旧色板→新色板 HSV 映射，`report` / `apply`）+ `reskin_patch.py` / `reskin_patch2.py`
  （发光与收口）；重跑前须先从 HEAD 还原这 6 个文件，映射不可重复 apply。
- 回归：`tests/test_ic_ui_skin.gd`（39 项）断言 `_style` 阈值发光、顶栏/天气卡/底栏/结束按钮/阶段与模式横幅/结算卡/对话框/堆叠窗/
  说明窗/格号提示的发光与冷色、盘面底色与菜单图标。截图探针 `_工作文件/reskin_ui_probe.gd`、`reskin_ui_probe2.gd`
  （顶栏/阶段芯片/底栏/堆叠窗/说明窗/结算卡/增援窗/天气卡/作品选项/胜利条件窗/对话框，输出 `_工作文件/reskin_*.png`）。

## 9. 纪律

- 一个值只有一个来源；作品印值住 `data/works/ic` 或 `scripts/works/ic`；数据层不再硬编码会过期的快照值。
- L1 通规层（`scripts/core`、`ui`、`ai`、`net`、`app.gd`、`work_profile.gd`）不写作品名/剧本号/年份；
  阵营名走 `profile.side_name()` / `WorkCatalog`。
- `_工作文件/`（快照/探针/回归日志）不提交；只提交主要程序、测试与正式文档。
- 未经授意不跑 `ai-selfplay`；用户明确说“推送”才 `git push`。
- 历史台账：`docs/待办事项-IC-2026-12-25.md`；数据库侧两份说明：`docs/地图数据库侧说明与待修正-2026-12-26.md`、
  `docs/剧本与单位数据库侧说明与待修正-2026-12-26.md`。
## 10. 剧本页字号/滚动与主胜利条件写清（批次 42）

- 剧本页「战场背景」：标题 10.5pt、正文 10pt，正文包进 `ScrollContainer`（横向 DISABLED、纵向 SHOW_NEVER：
  滚动条不显示也不占宽度，滚轮仍可翻读）；`home.gd::_scroll_text()` 为背景块与右列胜利条件共用的无条滚动正文。
  8 本剧本背景 79–214 字，10.8 短（87px < 99px 不必滚），其余 7 本可滚。
- 主胜利条件（IC 规则 8.0；原占位句错写成 4.0，4.0 实为 Scenario Rules）：
  - `scripts/works/ic/rules.gd`：`main_victory_text(v)`（剧本页摘要，6 行以内）与 `main_victory_lines(v)`
    （对局胜利窗逐条：华约胜 / 北约胜 / 8.2 五条理由含 8.2a 全部格号 / 8.3 核袭占格与 8.3a、8.3b）；
    `profile.gd` 两个转发方法。格号取胜利数据 `berlinTriggerHexes` 与 `rules.gd` 常量（RUHR_HEXES、BORNHOLM_HEXES、
    COPENHAGEN_HEX、NORTH_SEA_PORTS）。
  - `WorkCatalog.scenario()`：仅当没有 targets / bands / objectives、且 `victoryText` 为空或写「use main victory conditions」
    时用 `profile.main_victory_text()` 填充 `victoryText`（cityPoints 剧本保持 `victoryText` 为空，仍走 VP 地点表）。
  - `VictoryDetails.sections()`：无自带 VP 地点/阈值表的剧本，「胜利条件」段改列 `profile.main_victory_lines()`；
    `type = victoryReasons` 时「判定」段改述每回合末北约崩溃检定（8.2）与第 warTurns 回合末未崩溃即北约胜。
    窗口里带格号的条目仍可点击定位（39.10 / 39.11 / 38.10 等）。
- 验证：`tests/test_ic_scenario_brief.gd` 扩到 49 项（滚动容器 / SHOW_NEVER / 字号 ≥10 / 溢出可滚 / 无 4.0 占位 /
  8.0 文本 / 胜利窗 10.3/10.5/10.7 列主胜利条件且 10.1 仍走 VP 表）；窗口探针 `_工作文件/scenbrief_probe2.gd`
  （8 本全截 `_工作文件/scenbrief_new_*.png`，实测滚轮：背景 scroll_vertical 0→49/42/24 回 0，胜利条件 0→24 回 0，
  vbar.visible 始终 false）与 `_工作文件/victory_window_probe.gd`（对局胜利窗 `_工作文件/vw_main_10_3.png`、`vw_main_10_1.png`）。

## 11. 窗口隔离 + Run-Up 常显 + 未停下禁掷续掷骰（批次 43）

- 视角方（`app._viewer_side()`）：PVE → `player_side`；联机 → `local_side`；SOLO/同机 → `_hotseat_actor_side()` 非空用它，
  否则 `state.active_side`。`_hotseat_actor_side()` 只处理两处阶段内交接：7.5 特种弹药跟 `munitions.cur_side()`；
  7.3b 空战秘密指派跟「还没确认」的那一方（行动方先，确认即交接到对方；双方确认后回落 `active_side`）。
- 窗口归属：`_side_can_see(side) = side == _viewer_side()`；`_ic_side_operable(side)` 同口径（SOLO 也按视角方：
  非视角方控件照旧画但置灰，直接调用也被拦）。空战窗秘密指派期只有本视角方 1 个页签，揭晓后两方页签可看（对手只读）。
  特种弹药窗 `visible = _side_can_see(cur_side)`、库存行只列当前时段方；登陆窗 `visible = _side_can_see(active_side)`；
  `_select_hex`/`_peek_stack` 统一 `_own_ids`（SOLO 不展开对手算子明细）；战损选择窗仍按 `_is_human_side`（SOLO 防守方照选）。
  作品选项（2.3b/POMCUS）是设置窗不是行动，走新助手 `_ic_opt_settable`（单机可设、联机只本席）。
- Run-Up 窗（6.0）常显：`_runup_visible()` = Run-Up 模式 `REINFORCEMENT` 或 `MOVEMENT`；`_runup_place()` 在增援/补充兵窗
  占左上角时把 Run-Up 窗顺到其正下方（下方放不下放右侧）；`_refresh()` 中 `_refresh_runup_window()` 排在增援/补充兵窗之后；
  `_stack_panel_position()` 同时避让 `repl/air_pick/runup/reinf` 四窗。增援段 Run-Up 按钮全灰，提示先落完增援并确认。
- 未停下禁掷（6.0e/f）：`runup.gd::unfinished_movers(state)` 列出开堆成员里 `0 < mp_spent < effective_ma` 的单位；
  `finish_stack` 闸门：Run-Up 模式下非移动阶段拒绝、未停下拒绝；`simple_ai` 先 `finish_move` 再掷；
  `app._runup_roll/_runup_end/_runup_assemble` 加 `_marching` 守卫；`runup_roll_btn` 只在移动段且已停下（或欠掷骰）启用。
  `game_state.movement_block_reason` 把作品层 `extra_movement_block` 提到 `mp_spent` 之前（`runup_done` 优先于 MP 用完）。
- 验证：全量无 AI `TOTAL PASS=3324 FAIL=0 ERR=0`；三门禁 exit 0；无头冒烟 exit 0；截图探针 `_工作文件/shot43_probe.gd`
  → `shot43_1..6.png`（增援段两窗不重叠 / 移动中两钮置灰 / 停下后可掷 / 10.3 SOLO 空战单页签 → 确认后移交对方页签）。

## 12. 参谋室换皮 + 浮窗点击穿透修复 + Run-Up 可整备格高亮/格号定位（批次 44）

- 参谋室皮肤：`scripts/ui/staff_dock.gd`（色板换深靛玻璃 + 霓虹青；`_box()` radius ≥ 5 同色外发光 `shadow_size = 4`；
  `_button()` 四态 StyleBox + font_color；`_field()` / `_form_pick` 冷色）、`staff_bubble.gd`（底 `0.048,0.06,0.125,0.985`、
  边青 `0.36,0.93,1.0,0.85`、青色光晕 10px）、`staff_portrait.gd`（名牌 `INK` 深靛 + `BRASS` 霓虹青）。
- 浮窗点击穿透：Godot Control 命中按树序（后兄弟优先）不看 `z_index`。`app.gd` 里 `staff_dock` 创建后
  `move_child(staff_dock, board.get_index() + 1)`，树序排在盘面正后、所有浮窗之前 —— 作品选项窗压住立绘时点击归选项窗按钮，
  没被压住的立绘区域仍可点开参谋室（`tests/test_ic_staff_overlay.gd` 用 `push_input(ev, true)` 实测 hover/点击）。
- Run-Up（6.2a）可整备格：`app._runup_assemble_hexes(mod)` 按 `state.active_side` 汇总 `is_step_lost` 在场单位的格
  （窗清单与盘面高亮同一口径）；`_refresh()` 在 `_runup_visible()` 时铺薄荷青 `Color(0.30,0.95,0.78,0.30)`；
  `_fill_runup_window` 每行格号改成 `_spec_btn(hx)` 按钮（tooltip「点击定位到 …」）→ `_runup_link_open(hx)`
  → `_focus_staff_link("", hx)`（盘面聚焦 + 圈出该格，不动对局状态）。
- 验证：全量无 AI `TOTAL PASS=3354 FAIL=0 ERR=0`；三门禁 exit 0；无头冒烟 exit 0；截图探针 `_工作文件/shot44_probe.gd`
  → `shot44_1..4.png`；`test_ic_ui_skin.gd` 54 项、`test_ic_staff_overlay.gd` 15 项、`test_ic_runup_ui.gd` 60 项全绿。

## 13. 东缘入场区按 live 每格 entry_letter 重生成（批次 45）

- 口径：字母入场区（A–D）以 live `map_hexes.json` 每格 `entry_letter`（用户在编辑器里按印面红带逐格标的）为准。
  live 标注 40 格：**A**=`41.1`–`48.1`（8）、**B**=`27.1`–`38.1`（12）、**C**=`13.1`–`23.1`（11）、**D**=`1.1`–`9.1`（9）。
- 旧数据偏差：`tools/import_ic_data.py` 原按 live 旧自动识别 `entry_areas.json` 的 `band_rows` 取每行 `*.1`，
  多算 10 格（A `39.1`/`40.1`/`49.1`/`59.1`、B `26.1`、C `12.1`/`24.1`/`25.1`、D `10.1`/`11.1`，无少格）；
  `map.json` 旧快照里 `59.1 entry_letter=A` 也已落后于 live（现为 `null`）。
- 修法：导入器 `# entry areas` 段改为按 `map_hexes.json` 的 `entry_letter` 逐格分组（非 playable 跳过 + WARN，按 (行,列) 排序，
  `order` 先 A,B,C,D 再补其他字母；`anchors` 取各区首格）。手动刷新链路：`tools/sync_ic_map_snapshot.py`（35 文件，
  `syncedAt 2026-12-27T22:20:52`）→ `tools/import_ic_data.py`（`ENTRY areas={'A': 8, 'B': 12, 'C': 11, 'D': 9}`）。
- 连带：`tests/test_ic_reinf_window.gd` 的 D 区池子改动态比对 `entry_area_hexes("D")`；`tests/test_ic_supply_rhine.gd`
  不再断言「WP 补给缘 == WP 入场区」，改为按 4.3h 原文断言东缘补给源集合（最终口径见下方批次 46 段）。
- 验证：全量无 AI `TOTAL PASS=3356 FAIL=0 ERR=0`；三门禁 exit 0；无头冒烟 exit 0。
- 4.3h 补给源（批次 46，用户「可以改」）：WP 东缘改按「最东边缘格」——`scripts/works/ic/profile.gd::supply_sources`
  对 WP 走 `_is_east_map_edge()`（可玩格 + `B<=1` + `nb[0]` 东邻不在图上），共 50 格：`B=0` 23 格（live 的 00 半格列，
  含 `30.0` Wrocław）+ `B=1` 27 格（奇数行 1..49 与 `59.1`）；偶数行 `B=1` 退居内陆不再算（如 `42.1`）。NATO 西缘仍 `B==35`（40 格）。
  入场区 40 格里奇数行 21 格仍是 WP 补给源，偶数行 19 格里 18 格改由同行 `00` 列格当补给源（第 2 行 `2.1` 无 `00` 列，仍是补给源）。
  验证：`test_ic_supply_rhine` 全绿（新增 `30.0` 是源 / `42.1` 不是源 / `41.1` 是源 / 00 列护送格等断言）；全量无 AI `TOTAL PASS=3368 FAIL=0 ERR=0`。

## 14. 空军 / 登陆 / 特种弹药三扇浮窗显示算子图片（批次 47）

- 来源：用户「优化一下现在 IC 的空军窗口、登陆窗口和特种弹药，显示算子图片来显示信息，不要只显示文字」。
- 共用助手（`scripts/app.gd`，都放在 `_airbox_cell` 前）：
  - `_counter_tex_by_image(img)`：按 `units.json` / `markers.json` 里的图片文件名取 `panel.counter_textures`（键 = 去扩展名基名，`_load_counters` 已收集）。
  - `_list_counter_thumb(tex, px, fallback, border, dim)`：`px×px` 深靛描边格（`_style` 半径 4、内边距 2）+ 等比居中 `TextureRect`；缺图退回文字短签不画空框；`dim` 压暗（Destroyed 盒用）。
  - `_airbox_unit_tex(iid, face)`：正面 = `image`、背面 = `back_image`（`null`/空 退回正面），`iid` 先 `get_slice("#", 0)` 取定义；`_airbox_row_thumb(mod, iid, box_id)` 定面规则——Superiority / Strike 盒取 `mod.unit_face(iid)`（制空=正、打击=背），Available / Potential Loss / Recovery 显示正面。
  - `_spec_marker_tex("nuke" | "chem")`：读 `markers.json` 的 `pieces`，按 `marker_type` 取 `Nuclear Strike`（`IC-4-F_347` 蘑菇云）/ `Chemical Strike`（`IC-4-F_289` 化学符号）。
- 空战窗（`_fill_airbox_window`）：五盒名册每行头加 26px 算子缩略图（四种分支共用：Available 制空/打击按钮行、Superiority/Strike「←」行、Ground Strikes 出击行、Recovery 行，else 行同样有）；Destroyed 盒在文字行前加一排 22px 压暗小图。机名/面名文字与按钮结构不变（`test_ic_airwar_ui` 的 `_list_text` / 按钮数断言继续成立）。
- 特种弹药窗（`_fill_spec_window`）：库存行改为 `[核标记图 30px] 核标记 余 N · 已/未释放 [化学标记图 30px] 化学标记 余 N · 已/未释放`（余量 0 时压暗）；每条已落 `Nuke 标记` / `Chem 标记` 行前加 22px 对应标记图。动作行 5 个按钮保持文字（加图会把 398 宽挤爆）。
- 登陆窗（`_fill_land_window`）：每个盒内单位行头加 30px 该单位算子图（`_counter_texture(iid)`），选中时描边提亮成青色 `(0.63,0.93,1.0)` 与按钮高亮同口径；按钮仍是 row 的直接子节点。
- 版式连带：`_airbox_cell` 加 `size_flags_vertical = SIZE_SHRINK_CENTER`（行高被缩略图撑到 26–30 时文字垂直居中）；窗高（`test_ic_window_fit` 实测）：`896 airWar/assign` need 442→482（封顶仍 330）；`1200 airWar/assign` 442→482；`1200 airWar/done` 323→443；`1200 specialMunitions` 161→177；`spec aim on` 178→194；`896/1200 landings` 157→181；`1200 groundStrikes` 340→460；`1200 ic_opt` 440、`runup` 141 不变。`test_ic_window_fit.gd` 的 done 上界按新行高 360→470（附注原因），其余断言未动。
- 测试：新建 `tests/test_ic_window_counter_art.gd` 34 项——10.3 华约全体空军正/背图可取且双面机正≠背；Available 每行一图且首行=正面图；双面机（EG/Czech MiG-17）进 Strike 盒显示背面图、进 Superiority 盒显示正面图、放回 Available 回到正面图；空战走完五盒每机仍有图（含 Destroyed）；特种弹药库存行两枚标记图 + 落一枚 Chem 后新增一行化学标记图（仍带格号文字）；登陆窗每行图 = 该单位 `_counter_texture` 且行里仍有按钮；Ground Strikes 的 Strike 盒「出击」行 = 背面图 + 按钮。
- 截图探针 `_工作文件/shot47_probe.gd` → `shot47_1..8.png`（10.3 SOLO 896×414）：空战指派/指派后/走完、特种弹药初始/落化武后、登陆/选中后、地面打击。
- 验证：全量无 AI `_工作文件/run_all_no_ai.ps1`：`TOTAL PASS=3368 FAIL=0 ERR=0`；三门禁 exit 0；无头冒烟 `--quit-after 60` exit 0 stderr 0 字节；定向 `test_ic_window_fit` 46/0、`test_ic_airwar_ui` 159/0、`test_ic_window_counter_art` 34/0、`test_ic_ui_skin` 54/0、`test_ic_residue` 94/0、`test_ic_staff_overlay` 15/0。
- 提交范围：`scripts/app.gd`、`tests/test_ic_window_fit.gd`、`tests/test_ic_window_counter_art.gd`、`docs/IC接入交接.md`、本台账。未 push。

## 15. 盘面核/化标记落格提示 + 天气译名「浓雾」（批次 48）

- 来源：用户「核爆和化武标记要放在释放格进行提示，然后按规则保留或者移除，翻译也要优化一下，哪有天气叫浓汤的」。
- 规则原文（`data/works/ic/rules.json`）：7.5b「Place a Nuke marker in the hex. Once placed, Nuke markers are never removed.」；
  7.5c「Place a Chem marker in the hex.」；7.5d「Chem Marker Removal: Remove all Chem markers after the NATO Collapse
  Check at the end of each War Turn.」（同条「Nuke Marker Removal: … 1,217,500 turns」为设计师玩笑，按约定不作规则，
  依 7.5b 永久保留）；7.5e 同格同时有 Nuke+Chem 两种掷骰都做。逻辑层原本已按此实现（`profile.gd::on_player_turn_end`
  战争回合末 `_second_side()` 时先 `_collapse_check` 再 `munitions.remove_chem()`，日志「7.5d 回合结束：移除 %d 枚
  Chem 标记（Nuke 永久保留）」），本轮补盘面可视化与结果提示。
- ① 盘面标记（`scripts/ui/board.gd` + `scripts/app.gd`）：
  - `board.gd` 新增成员 `hex_marker_icons: Array`（每项 `{hex, texture, kind}`，外壳按规则状态推上来）；
    `_draw()` 里在 `_draw_work_markers(r, view_rect)` 之后、`_draw_engineer_works` 之前调
    `_draw_hex_marker_icons(r, view_rect)`；`_draw_hex_marker_icons` 遍历清单取格心 `map_to_screen` 出视口跳过、
    同格按 `index` 叠排 `draw_texture_rect`；`hex_marker_rect(center, r, index=0)` 贴在六角格左下角
    （`size = maxf(12.0, r * 0.56)`、`left = center.x - r * 0.80`、`top = center.y + r * 0.56 - index * size * 1.02`），
    有守军时也可见、不压算子下缘攻防/移动数值；同格（7.5e）两枚向上叠。
  - `app.gd`：`_spec_marker_tex(marker_type)` 加缓存 `spec_marker_tex_cache`（`_reload_work_markers()` 清空），
    从 `markers.json` pieces 按 `marker_type` 取图（Nuke=`IC-4-F_347` 蘑菇云、Chem=`IC-4-F_289` 化学符号）；
    新增 `_hex_marker_icons()` 读 `state.profile.special_module()` 的 `mod.nuke`/`mod.chem` 键生成清单；
    `_refresh()` 在 `board.edge_image_markers = []` 之后推 `board.hex_marker_icons = _hex_marker_icons()`；
    `_show_spec_result()` 正常分支结果卡加一行：「已在 %s 放置 Nuke 标记：永久留场（7.5b）」/
    「已在 %s 放置 Chem 标记：本战争回合末移除（7.5d）」（repeat 分支未改）。
- ② 天气译名「浓汤」→「浓雾」（保留 `Soup` 英文锚点）：
  - `scripts/works/ic/profile.gd` 8 处：注释、`weather_label()`（`"浓雾" if weather_state == "Soup" else "晴朗"`）、
    `time_tooltip`「3.2 天气：浓雾 Soup（仅带 W 的全天候飞机可用、不得空降）」、`time_lines` 首行与骰行
    「每战争回合开始掷 1 骰：1–2 浓雾，3–6 晴朗」、`on_turn_begin` 日志中英顺序统一为「浓雾 Soup」/「晴朗 Fair」、
    `push_notice`「浓雾 Soup：仅标 W 的全天候飞机可用、禁止空降」。
  - `scripts/app.gd` 5 处：`_airbox_err` 两条、`weather_cn`（`浓雾 Soup`/`晴朗 Fair`）、空优按钮 tooltip、登陆窗 info
    「（浓雾 Soup：不得空降）」；`scripts/net/match_session.gd` 2 条错误文案同改；`scripts/works/ic/landings.gd` 7.6b
    「7.6b：浓雾（Soup）天气回合不能空降」。
  - 数据/手动文档：`data/manual/operations.json` 3 条中文（天气 3.2、空降 7.6b、芯片说明）、
    `data/works/ic/profile.json`（`airWar.allWeather.effect`）与 `tracks.json`（note）各 1 条（快照
    `_工作文件/ic/src/works-ic/` 同步改字面，未重跑导入）；`docs/IC接入交接.md` 第 3 节现行描述改「浓雾/晴朗」；
    台账历史批次段 4 行「浓汤」保留原文。全仓 grep「浓汤」仅剩台账历史 4 行。
- 测试：新建 `tests/test_ic_board_markers.gd` 30 项——10.3 SOLO 896×414 走空战到特种弹药，核/化标记图非空且不同；
  空守格与有守军格各落一枚 → `board.hex_marker_icons` 含 `{hex, kind, texture}` 且纹理 == `_spec_marker_tex(...)`；
  `hex_marker_rect` 几何（左下角、`max(12, r*0.56)`、第二枚同列向上叠、小半径钳 12）；`on_player_turn_end(second)`
  后 Chem 清空 / Nuke 保留、icons 剩 1 且为核图；手动补同格 Chem 后为两枚（7.5e）。
  适配：`tests/test_ic_weather_ui.gd`（12 处浓雾，33/0）、`tests/test_ic_notice.gd`（天气骰 1 提示与晴朗日志，69/0）。
- 截图探针 `_工作文件/shot48_probe.gd` → `shot48_1_board.png`（zoom6 化学标记空格 62.15）、
  `shot48_2_occupied.png`（zoom6 核击守军格 58.19，不遮 2-3-8）、`shot48_3_after_turn_end.png`（回合末 Chem 消失、
  Nuke 仍在）、`shot48_4_default_occupied.png` / `shot48_5_default_empty.png`（默认 zoom3.2 两枚标记约 16.6 逻辑像素可见）；
  已目视确认标记清晰不压数值。
- 验证：全量无 AI `_工作文件/run_all_no_ai.ps1`：`TOTAL PASS=3368 FAIL=0 ERR=0`（新测与批次 47 同类为 summary 式计数，
  不打印逐条 PASS 行，`test_ic_board_markers FAIL=0 ERR=0`）；三门禁 exit 0；无头冒烟 `--quit-after 60` exit 0。
- 提交范围：`scripts/app.gd`、`scripts/ui/board.gd`（仅本批 hunk，另一会话的 `battle_fx.paint_ground_marks` 调用未入库）、
  `scripts/net/match_session.gd`、`scripts/works/ic/{profile,landings}.gd`、`data/manual/operations.json`、
  `data/works/ic/{profile,tracks}.json`、`tests/test_ic_board_markers.gd`、`tests/test_ic_{weather_ui,notice}.gd`、
  `docs/IC接入交接.md`、本台账。未 push。


## 16. 四作式精简 UI 文案 + 左下角原因信息框（批次 49）

- 来源：用户「遵照原 SCS 四作的 UI 精简方案来精简 SCS_IC 的 UI 中文字，不可行的情况在屏幕左下角用信息框短暂显示原因」。
- **左下角原因框**（`scripts/app.gd`）：
  - `_build_why()`（`_ready` 里 `_build_toast()` 之后调用）：`why_box`（PanelContainer，`visible=false`、`mouse_filter=IGNORE`、`z_index=35`、暖橙描边 + `_neon_glow`、内边距 8/3）+ `why_label`（9pt）+ `why_timer`（单发 2.6s，超时隐藏）。四作与本作原顶部 toast 未动，仍只走 `_toast()`。
  - `_why(text)`：空串忽略；超过 42 字截断为 41 + 「…」；`position = Vector2(10, max(42, 视口高 - 框高 - bottom))`，`bottom=10`，`odds_pill.visible` 时让位 `bottom=46`；每次调用重启 2.6s 计时。
  - `_why_on_disabled(btn, reason)`：把原因写进 `btn` 的 meta `why`，首次挂 `gui_input.connect(_on_disabled_btn_input.bind(btn))`（不重复挂，常驻按钮每次刷新可改原因）。**按钮仍保持 `disabled`**（所有既有 `.disabled` 断言语义不变）；`_on_disabled_btn_input()` 只在 `btn.disabled` 且原因非空时，左键 `pressed` 或 `ScreenTouch.pressed` 弹框并 `accept_event()`。
  - `_not_operable_reason()`：联机「现在不是本席操作时段」，否则「现在不是本方操作时段」。
- **规则拒绝统一出口**：
  - `_refresh()` 中 `state.notice != ""` 由 `_toast` 改为 `_why` 并清空 `state.notice`（规则层拒绝/做不了的原因都从这走）。
  - `_airbox_err` / `_spec_err` 改走 `_why` 并缩短 17 + 8 条文案；`_on_action("end")` 的结束阶段阻断（请先完成当前结算 / 先结算已宣布的炮击 / 先用空军按钮决定空袭拆分 / 本回合还有补充兵没用 / 等待对方炮击结算）改走 `_why`；`_ic_opt_*` 的不可用 / 已锁定 / 已到达改走 `_why`；`_runup_roll` / `_runup_end` / `_runup_assemble` 的规则层 `reason` 改走 `_why`。
  - `scripts/works/ic/profile.gd` `phase_end_block()` 缩为：「空战未完成」「6.0f：先掷续掷骰」「特种弹药未收尾：%s 时段」「空袭进行中」。
  - `scripts/works/ic/landings.gd` 拒绝原因缩短（保留测试关键词：Airborne / Marine / Commando / Major City / Mountain / Soup / 永久失去登陆能力 / 已经在地图上 / 敌军 / 沿海 / 空优 / 堆叠 / 3 格内 / 3.1g）；`scripts/works/ic/runup.gd`、`scripts/works/ic/profile.gd` 同样缩短。
  - `scripts/net/match_session.gd` `_ic_reject()` 22 条错误码文案与客户端 `_airbox_err` / `_spec_err` 同步为同一份短句；7.6d key 同步为「7.6d：已经在地图上，永久失去登陆能力」。
- **IC 五窗 + 日志精简**：
  - 空战窗：标题「空战 · 回合 %d · 晴朗/浓雾」；info 仅留当前步骤一句（指派 / 掷空优 / 潜损检定 / 损失结算 / 完成 / 地面打击目标提示）；按钮「掷空优」「潜损检定」「损失结算」「第二击」「放弃第二击」「取消出击」，全部 disabled 均挂 `_why_on_disabled` 原因；五盒标签「可用 / 空优 / 打击 / 潜在损失 / 恢复」；封存态只 1 行「指派已封存，等对方确认」；潜损 toast 与空损结算行去掉英文 "Potential Loss 盒" 与「战争」二字。
  - 特种弹药窗：标题「特种弹药 · 回合 %d」；info 只「当前时段：%s」（瞄准中加「· 瞄准核打击/化武打击：点目标格」）；释放 / 打击 / 完成按钮及禁用原因；结果卡「同回合同格重复打击：无额外效果（仍耗 1 枚）」「%s 放 Nuke 标记（永久）/ Chem 标记（回合末移除）」「剩余%s标记：%d」；列表行文案保留 `Nuke 标记 ` / `Chem 标记 ` 前缀（测试依赖）。
  - 登陆窗：标题「登陆 · %s」；info「天气 %s%s · 空优 %s」（浓雾加「（不得空降）」）；行按钮「空降」「两栖」，disabled 挂 `_not_operable_reason`。
  - 作品选项窗：标题保留原精确文案（测试断言）；备选初设按钮「勘误 S3 备选初设：%s（锁定）」；info 改行数组「9.1 关＝照 5.3b」「2.3b 点按钮切换：进盒 / 普通增援」「勘误 S3：%s」；空表「没有可设定的 2.3b 候选」；pomcus 不可用「本年代没有 POMCUS 站点」、alt 锁定「开局行动后已锁定」。
  - Run-Up 窗：标题「Run-Up · %s」；info 两行「紧张度 %d/5 · 回合 %d」+「▶ 状态一句」；删去 6.0d/e/f、3.1f 等长说明；按钮「掷续掷骰」「整备」；每行原因「增援段不能掷骰/结束/整备」「先掷续掷骰」「这一堆还在移动（%d）…」等；格号按钮文本与 tooltip 保留（测试依赖「定位」）。
  - 1.9b 空袭拆分 hint 缩短为两行操作提示；`_airbox_loss_text` 「进潜在损失盒 → …」。
- **测试**：新建 `tests/test_ic_why_box.gd` 45 项——原因框初态/2.6s 单发/鼠标穿透/z_index、`_why` 位置 x=10 与贴底、odds_pill 可见上移、>42 字截断、空串忽略、timeout 隐藏、`_why_on_disabled` meta 与只挂一次信号、左键/触摸弹原因/右键与可用按钮不弹、改原因生效、`gui_input` 信号通路、**真实 Viewport 本地坐标 `push_input` 打到 disabled 按钮仍弹原因**（并确认按钮保持 disabled）、`_airbox_err` / `_spec_err` 走 why 框且不覆盖顶部 toast、`_refresh` 把 `state.notice` 路由到 why 框并清空、单机 `_not_operable_reason`。适配 `tests/test_ic_airwar_ui.gd:454`：`airbox_info` 改断言 `contains("高亮敌格")`（原文已去掉「7.4」）。
- **验证**：定向 `test_ic_airwar_ui` 159/0、`test_ic_options_ui` 75/0、`test_ic_runup_ui` 60/0、`test_ic_runup` 256/0、`test_ic_landings` 108/0、`test_ic_notice` 69/0、`test_ic_weather_ui` 33/0、`test_ic_window_counter_art` 34/0、`test_ic_special_munitions` 308/0、`test_ic_why_box` 45/0；全量无 AI `_工作文件/run_all_no_ai.ps1`：`TOTAL PASS=3368 FAIL=0 ERR=0`；三门禁 exit 0；无头冒烟 `--quit-after 60` exit 0。
- **截图探针** `_工作文件/shot49_probe.gd` → `shot49_1_airbox_assign.png`（空战窗新标题/单行 info/短按钮）、`shot49_2_why_airbox.png`（左下角原因框「浓雾：非全天候机不能出击」）、`shot49_3_spec.png`（特种弹药窗 5 按钮 + 库存图）、`shot49_4_why_spec.png`（「先【释放】再【打击】」）、`shot49_5_land.png`（登陆窗）；已目视确认。
- **提交范围**：`scripts/app.gd`、`scripts/net/match_session.gd`、`scripts/works/ic/{profile,landings,runup}.gd`、`tests/test_ic_why_box.gd`、`tests/test_ic_airwar_ui.gd`、`docs/IC接入交接.md`、本台账。未 push。


## 17. 空军单/双面任务面（批次 50）

- 来源：用户「一个空军型号的算子有两面就代表可以二选一执行任务，只有一面就只能干那面代表的任务；数量按剧本给定，例如 MiG-21 有打击和制空两面，一个算子只干一件事」。
- **规则 2.2a**：面印 Superiority / Strike 表示当前角色，只能进对应的 Mission Box；双面机每回合指派时翻面二选一，选定后到下一回合才能改，仍算一步；苏军机只印单任务面（设计注：Non-Soviet Warsaw Pact aircraft are dual mission capable），正面右上角有炸弹/伞 + 箭头符号的才是双面。
- **数据（未改）**：`data/works/ic/units.json` 67 条 air——双面 25（front=superiority、back=strike，`back_image` 非空）、单面 42（制空 16 + 打击 26，仅 front 面）。苏 MiG-21 `IC5555`、波 MiG-21 `IC6052` 是单面制空；捷/东德/匈 MiG-17/21（`IC6049`–`IC6051`、`IC5564`/`IC5566`/`IC5567`）是双面。混 W 双面机 0 架。8 本剧本 `airUnits` 架数与剧本卡一致（18/18/20/19/21/21/21/21），iid 无重复。
- **`scripts/works/ic/airwar.gd`**：所有回 Available Box 的路径补 `face = "front"`——`assign(BOX_AVAILABLE)`（返回值 face 亦为 `"front"`）、`potential_loss_check()` 空优余机、`_resolve_loss_one()` 无事、`return_unused_strikes()`、`return_lingering_assignments()`、`reinforce()`、`_to_available()`。规则判定（`assign_face_for` / `can_assign` / `strike_start` / Soup 全候限制）不变。
- **`scripts/app.gd`**：新增 `_airbox_role_faces(iid)`（从 `air_faces` 收集 role∈{superiority, strike} 的角色面，固定顺序；`air_faces` 缺失时用平铺 `role`/`role_back` 兜底，null 不算）。`_fill_airbox_window()` Available 行改按角色面出按钮：单面机只画 1 枚其唯一角色按钮，双面机画【制空】【打击】两枚二选一；`can_assign` 不满足（Soup 非 W）仍 disabled + `_why_on_disabled("浓雾只收全天候机")`；可用按钮 tooltip 标注「双面·本回合二选一」或「单面机：固定执行」。
- **测试**：新建 `tests/test_ic_air_faces.gd` 111 项（数据自洽 / 剧本架数与开局 `airwar.units` / 单面派错 `role_or_weather` / 双面一机一盒与守恒 / 回可用复位正面 / 确认锁定 / 整轮空战后正视 / Soup / UI 按钮数与点击指派）。
- **验证**：定向 `test_ic_airwar` 0 败、`test_ic_airwar_ui` 159/0、`test_ic_window_counter_art` 34/0、`test_ic_why_box` 45/0、`test_ic_window_fit` 46/0、`test_ic_weather_ui` 33/0；全量无 AI `TOTAL PASS=3368 FAIL=0 ERR=0`；三门禁 exit 0；无头冒烟 exit 0；截图 `_工作文件/shot50_1_wp_fair.png` / `shot50_1b_wp_fair_bottom.png` / `shot50_3b_wp_soup_bottom.png` 已目视。
- **提交范围**：`scripts/app.gd`、`scripts/works/ic/airwar.gd`、`tests/test_ic_air_faces.gd`、`docs/IC接入交接.md`、`docs/待办事项-IC-2026-12-25.md`（本台账）。未 push。


## 18. 核/化打击「地面影响」动画与常驻残留（批次 51）

- 来源：用户「核武和化武对地面影响的动画也做好了，应用进去」。把工作区已完成的核/化地面影响动画（写实贴图 + 落地生长 + 地形层常驻残留）审看、补回归、入库。
- **新资产**：`assets/fx/nuke/scorch_ground.png`（核爆焦土：弹坑 + 放射冲刷痕 + 炭块灰烬，尖顶六角格裁形 RGBA 768²）、`assets/fx/nuke/gas_haze.png`（毒气气团颗粒雾体，六角格裁形 RGBA 768²）。
- **`scripts/ui/battle_fx.gd`**：
  - `_mark_cache` / `_mark_tex(key)`（`res://assets/fx/nuke/<key>.png`）、`_mark_seed(key)`（格号哈希 → 60° 整数倍对齐角 + 镜像）。
  - `paint_ground_marks(canvas: RID)`：按 `profile.munitions.nuke / chem` 的标记格，用 `RenderingServer.canvas_item_add_*`（助手 `_rs_tex / _rs_hex / _rs_line / _rs_soft`）往 board 的 canvas item 直绘；正在播核/化动画的格（`t < DUR + 0.2`）跳过，动画播完常驻层接手。
  - `_paint_nuke_scar`（焦土贴图 2.02r + 冲刷痕 + 六角压边 + 炭块灰烬 + 余烬微光 + 辐射脉动）、`_paint_chem_residue`（六角染色 + 主气团呼吸 + 内层气团漂移 + 边缘雾缕 + 格心浓区 + 呼吸光）。
  - `_draw()` 不再自画残留（`_draw_munition_marks()` / `_nuke_scar()` 已删）。
  - `_draw_nuke`：`hex_burn` 段焦土贴图 0.62→1.0 格生长（2.02r、60° 对齐角）；`_draw_chem`：`bed_a` 段气团贴图 0.70→1.00 倍铺开（2.10r）；两者收尾与常驻残留同图同尺寸。
- **`scripts/ui/board.gd`**：`_draw()` 中在算子循环之前调 `battle_fx.paint_ground_marks(get_canvas_item())`（地形层，不压算子/叠数/格号）。
- **测试**：新建 `tests/test_ic_ground_residue.gd` 43 项（贴图/接线/交接/实机核击+化击/回合末 Chem 清理）。
- **验证**：定向 `test_ic_battle_fx` 72/0、`test_ic_board_markers` 30/0、`test_ic_special_munitions` 308/0、`test_ic_window_counter_art` 34/0、`test_ic_air_faces` 111/0、`test_ic_ground_residue` 43/0；全量无 AI `TOTAL PASS=3368 FAIL=0 ERR=0`；三门禁 exit 0；无头冒烟 exit 0；截图 `_工作文件/shot51_*.png` 已目视。
- **提交范围**：`scripts/ui/battle_fx.gd`、`scripts/ui/board.gd`、`assets/fx/nuke/scorch_ground.png`、`assets/fx/nuke/gas_haze.png`、`tests/test_ic_ground_residue.gd`、`docs/IC接入交接.md`、`docs/待办事项-IC-2026-12-25.md`（本台账）。未 push。


## 19. 空战窗三分类页签 + 多选共用任务按钮（批次 52）

- 来源：用户「把飞机按多用途、制空、对地分三个选项卡，然后制空打击两个按钮是共用的，多选飞机然后点按钮代表选中的飞机干对应的事」。
- **窗口结构**（`_build_airbox_window`）：`airbox_window → margin → VBox` 现为 标题 / 按方页签 `airbox_tabs` / **分类页签 `airbox_role_tabs`（新增，独立一行，不挤占按方页签）** / 信息行 / 阶段按钮行 `airbox_actions` / 名册滚动区 `airbox_list` / **窗底任务行 `airbox_mission`（新增）**。
- **分类判据**（`_airbox_class_of`，基于既有 `_airbox_role_faces`）：两面 → `multi`（多用途）；只有 `superiority` → `sup`（制空）；只有 `strike` → `strike`（对地）。页签标签带该方架数（`_airbox_class_counts` 只数可用/制空/打击三盒）。进场或切方时自动落到第一个非空分类（`_airbox_first_class`）。
- **名册过滤**：五盒逐行按当前分类过滤，盒头计数同步为过滤后数量；名册页签 `_airbox_seal` 保密逻辑（7.3b 封存）不变，封存期整页仍只显示「指派已封存」。
- **行内**：指派阶段（`assign` + 本方可操作 + 本方未确认）下，可用/制空/打击三盒的行前加 `选 / 已选` 勾选按钮（`_airbox_sel_toggle`，toggle_mode），**逐机 `制空`/`打击` 与 `←` 按钮已移除**；地面打击阶段的 Strike 盒「出击」按钮、恢复盒归队文本、已消灭暗色小图保持不变。
- **窗底共用按钮**：`制空 / 打击 / 放回`——未选中时 disabled 并挂 `_why_on_disabled("先在名册里点「选」选中飞机（可多选）")`；选中后一次对整批 `_airbox_assign_selected(box)`：逐机判角色面 + `can_assign`（Soup 只收全天候机）→ `_ic_net_op("air_assign")` 联机逐架提交，否则 `profile.air_assign`；不可派原因按原因聚合后走左下角 `_why()`（例「未派 1 架：只有制空面（Sov MiG-17 Strike #1）」），成功给 `_toast("%d 架 → 打击盒")`。
- **多选态**：`airbox_sel`（iid→true）并入 `_refresh_airbox_window` 的签名串（连同 `airbox_role_tab`），勾选/切页签立即重建；切方、指派成功、被拒后清空；刷新时顺手剔除已不在可派三盒的 iid。
- **术语统一**：`AIRBOX_BOXES` 的 superiority 盒头由「空优」改为「制空」，与按钮/页签同一套叫法。
- **测试**：`tests/test_ic_air_faces.gd` 界面层整段改写为批次52 交互（三页签 + 架数、分类过滤、行内只有勾选、未选中共用按钮全灰、单架指派、跨盒多选两架批量派打击、对地机点【制空】被拒并写原因框、共用【放回】复位正面、Soup 之下非 W 机被拒 / NATO W 双面机照常可派），127 项 0 败；`tests/test_ic_airwar_ui.gd` 揭晓断言按分类页翻页（159/0）；`tests/test_ic_window_counter_art.gd` 缩略图统计改为三页合计、双面机/出击行断言前先切到对应分类（34/0）；`tests/test_ic_window_fit.gd` 896 宽指派态由「必被封顶」改为「按内容收紧且不超封顶」（46/0）。
- **验证**：全量无 AI `TOTAL PASS=…FAIL=0 ERR=0`；三门禁 exit 0；无头冒烟 exit 0；截图 `_工作文件/shot52_1_multi_empty.png`（多用途页）、`shot52_2_selected2.png`（已选 2 架）、`shot52_3_batch_strike.png`（2 架一起进打击盒、打击面）、`shot52_4_refused.png`（左下角「未派 1 架：只有制空面」）、`shot52_5_sup_tab.png`（制空页）已目视。
- **提交范围**：`scripts/app.gd`、`tests/test_ic_air_faces.gd`、`tests/test_ic_airwar_ui.gd`、`tests/test_ic_window_counter_art.gd`、`docs/IC接入交接.md`、`docs/待办事项-IC-2026-12-25.md`（本台账）。未 push。


## 20. 补给迹线缓存 + 地形库重导 + 空战窗算子平铺（批次 53）

- 来源：用户「1.现在1945年剧本进攻时有卡顿，原因是不是因为计算补给线？总之补给线可以按照其它作品一样先算好，只是按规则在合适的时候结算。2.我修正了地形库，应用新的修正。3.我说的空军窗口是在每个选项卡里平铺算子，点击算子就是选中，不需要额外的选中按钮和飞机型号文字」。
- **一、补给迹线缓存（`scripts/works/ic/profile.gd`，消卡顿）**
  - 探针实测 10.1：地图 `hexes=2017` / `edges=12102` / `units=184`、补给源 nato 40 / wp 50；`_trace_oos` 单次 132.7ms、连查 30 格 11673ms；`combat_roll_modifier_at` 485.2ms；20 次「状态变化后重算」4694ms。瓶颈是 BFS 内 `hex_units()` 每次扫全部 184 单位（`can_enter_for_zoc` 扫 12102 边只占 97ms）。
  - 三级缓存：`_trace_edge_cache` + `_trace_edge_epoch`（逐边可通行口径，按 `weather|pontoon_ready|engineer_works.size()` 整回合）、`_trace_reach_cache`（可达集合，按 `side|epoch|state_revision`，留两版）、`_trace_unit_cache` + `_trace_unit_maps`（按 `side|state_revision` 预扫 enemy/friend 格集合与 `zoc_hexes(other_side)`，BFS 内改字典命中）。
  - 口径：新增哨兵 `TRACE_NO_SOURCE = "__none__"`——本方无补给源 = 全格通补（与旧口径一致），有源但全被掐掉 = 处处断补。
  - 兜底：`state.get("state_revision") == null`（测试桩 `FakeSupplyState`）一律现算；`state.get("bridges_mod") != null`（炸桥/浮桥模块）逐边不缓存。
  - 复测：冷启动 38.9ms、缓存命中 30 次 0.3ms、`combat_roll_modifier_at` 0.2ms、20 次重算 4694ms → 287ms。
- **二、地形库重导**：`tools/sync_ic_map_snapshot.py --check` 报 live 变化（`_terr/map_hexes.json`、`_terr/map_edges_v2.json`）→ 刷新快照（`syncedAt = 2026-12-28T10:29:11`）→ `tools/import_ic_data.py` 重导（旧 `map.json` 备份 `_工作文件/bak/map_prev.json`）。实际差异只有 8 条定向边新增 `+bridge`，即 4 座跨大河桥：`16.12 SE ↔ 15.12 NW`、`14.2 SW ↔ 13.3 NE`、`14.4 SE ↔ 13.5 NW`、`13.8 S ↔ 13.9 N`（末者带 `border_loc_1945`）。格 2017 / 边 12102 / `country_assign.json` 均未变；8 本剧本 setup/reinf/air 计数不变，`HEX_NOT_IN_MAP` 全空、`MAP_GAPS []`。引擎侧无需改：`major_river and not bridge` 已有，IC 无爆桥条款（`bridges_mod` 为 null 属正常）。
- **三、空战窗算子平铺（`scripts/app.gd`）**：删 `_airbox_sel_toggle`（「选/已选」勾选）与 `_airbox_row_thumb`（行内 26px 缩略图）；每盒名册改为 `GridContainer(columns = _airbox_columns())` 平铺 `_airbox_tile`（Button 52×52，`icon = _airbox_unit_tex`、`expand_icon = true`、`toggle_mode = pickable`、选中=亮青边+偏青底，不可用压暗 + `_why_on_disabled`，tooltip 带机名/国籍/任务面）；点图即选中，`start_run` 的 Strike 盒点图即出击；窗底【制空 / 打击 / 放回】仍共用；两处文案改为「点算子选机 → 窗底【制空 / 打击】→ 确认指派（双方保密）」「先在名册里点算子选中飞机（可多选）」。元数据 `set_meta("iid"/"box"/"unit_name")` 供测试定位。
- 测试：新建 `tests/test_ic_supply_trace_cache.gd` 22 项（独立暴力 BFS 对 10.1 全部 2017 格逐格比对、天气切换与复原、`eliminate_unit` 后重算、性能门）；改 `tests/test_ic_air_faces.gd`（行→格 helpers，128/0）、`tests/test_ic_airwar_ui.gd`（159/0）、`tests/test_ic_window_counter_art.gd`（`_textures_in` 收 `Button.icon`，35/0）；`tests/test_ic_window_fit.gd` 未改动仍 46/0。
- 验证：全量无 AI `TOTAL PASS=3368 FAIL=0 ERR=0`（新测自报 `TOTAL 22 PASS 22 FAIL 0`）；三门禁 exit 0；无头冒烟 exit 0；截图 `_工作文件/airbox_01_multi_tab.png` / `airbox_02_selected.png` / `airbox_03_nato.png`（1792×828）已目视。
- 提交范围：`scripts/works/ic/profile.gd`、`scripts/app.gd`、`tests/test_ic_supply_trace_cache.gd`、`tests/test_ic_air_faces.gd`、`tests/test_ic_airwar_ui.gd`、`tests/test_ic_window_counter_art.gd`、`data/works/ic/*`（本次真实变化仅 `map.json` 8 个 `hexsides`）、`docs/IC接入交接.md`、`docs/待办事项-IC-2026-12-25.md`、`docs/地图数据库侧说明与待修正-2026-12-26.md`。未 push。

## 21. 版本卡赢点开局归属：按剧本/年代推导（批次 54）

- 来源：用户「按剧本修正一下开局的胜利点所属，例如第一个 1945 剧本的柏林等胜利初设就归属苏联」。
- 缺陷定位：`game_state._load_scenario` 只把「初设单位占住的格」写进 `control`，没单位的胜利格是空归属；`scripts/ui/board.gd` 画 VP 圆点时对空归属按「作品第一方」兜底，而 IC 第一方是 `nato`，于是 10.1 的柏林、维也纳这些苏联占领区里的胜利格被涂成北约蓝（胜利条件本身按实际单位计分，不受影响，但盘面归属显示错）。
- 改法：
  - `tools/import_ic_data.py`：新增 `initial_side_of_country(c, era)` / `initial_side_of_hex(hx, era)`（地图 `country` + 剧本 `era` → 方，**不存在中立控制**：领土开局一律落在铁幕一侧）——东德/波兰/捷克斯洛伐克/匈牙利/南斯拉夫/苏联/罗马尼亚/保加利亚/阿尔巴尼亚 → `wp`（3.1d 史注）；西德/法/荷/比/卢/丹/意/挪/英/美/加/希/土/西/葡，及 3.1g 禁入的瑞士/瑞典（记西方一侧，无人能进）→ `nato`；`West Berlin` 在 `era ≤ eraSplit` 归 `wp`（3.1e 早期全柏林属苏联占领区），之后 `nato`；奥地利 1945 归 `wp`（苏占区），之后 `nato`（3.1d 史注 + 国籍表 `Austrian units are controlled by the NATO player`）。导入末尾 `OWNER_COVERAGE` 体检：有可玩格国别落不到任何一侧即失败退出。
  - `scripts/core/game_state.gd`：在 `locations[].initialOwner` 之后加通用键 `victory.initialControl` 的应用（2 个方 ID 校验 + 格存在校验），L1 不引用作品/剧本/年份字面。
- 结果（8 本剧本，导入日志 `VICTORY`）：10.1 全部 `wp`（柏林四格、德累斯顿、布拉格、维也纳、波兹南、科特布斯）；10.2 全部 `nato`；10.3/10.4/10.5/10.7 柏林东半 `wp`、西半 `nato`；10.6/10.8 全部 `wp`。与初设占用单位零冲突。
- 数据改动范围：仅 8 个 `data/works/ic/scenario_10_*.json` 的 `victory` 块（每个 location 加 `initialOwner`，victory 加 `initialControl`）；map/units/增援等字节未变（重导日志 `HEX_NOT_IN_MAP` 全空、`MAP_GAPS []`）。
- 测试：新建 `tests/test_ic_victory_owner.gd` 134 项（逐剧本归属断言、无空归属、无与初设单位冲突、`initialControl` 覆盖完整、10.1 十一格全华约色且不落兜底分支）。
- 验证：定向 `test_ic_entry` / `test_ic_full_game` / `test_ic_victory_window` / `test_ic_ai_victory` / `test_ic_supply_rhine` / `test_ic_map_col0` / `test_ic_supply_trace_cache` / `test_ic_scenario_brief` 全 exit 0；全量无 AI 回归、三门禁、无头冒烟见本批次台账。
- 探针：`_工作文件/victory_owner_probe.gd`（非 headless）打 `_vp_color` 实测色——10.1 十一格全 `(0.78,0.16,0.16)` 华约红，兜底色 `(0.2,0.38,0.66)` 不再出现。
- 提交范围：`tools/import_ic_data.py`、`scripts/core/game_state.gd`、`data/works/ic/scenario_10_*.json`、`tests/test_ic_victory_owner.gd`、`docs/IC接入交接.md`、`docs/待办事项-IC-2026-12-25.md`、`docs/剧本与单位数据库侧说明与待修正-2026-12-26.md`。未 push。
