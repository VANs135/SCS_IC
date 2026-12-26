# SCS_IC · 《Iron Curtain（铁幕）》（Godot 4.8 / Android 横屏）

SCS 1.8 通规内核 + 《Iron Curtain（SCS #23，铁幕）》一本的独立程序。入口是**主菜单**：选模式 → 选剧本 → 进盘面。
其余四作（Autumn for Barbarossa / Fallschirmjäger / It Never Snows / Rostov '41）不在这里，留在 `E:\Project_SCS\SCS`（Godot 4.7.2）那个程序里。

- 作品 id：`iron-curtain`（`data/works/ic/`，`scripts/works/ic/`）
- 双方：`nato`（北约）/ `wp`（华约）
- 默认剧本：`10.3`（1962 苏军进攻，默认验证剧本；所有剧本均从 Run-Up 开局）
- 剧本：10.1–10.8（`data/works/ic/work.json` 的 `scenarios`；10.9–10.12 规则书无正文，未列入）。英文名与回合段见 `data/catalog/works.json`：

| 剧本 | 年代 / 进攻方 | 回合 |
|---|---|---|
| 10.1 | 1945 · 西方盟军进攻 | 1–15 |
| 10.2 | 1945 · 苏军进攻 | 1–15 |
| 10.3 | 1962 · 苏军进攻 | 1–13 |
| 10.4 | 1975 · 苏军进攻 | 1–17 |
| 10.5 | 1983 · 苏军进攻 | 1–18 |
| 10.6 | 1983 · 北约进攻 | 1–18 |
| 10.7 | 1989 · 苏军进攻 | 1–18 |
| 10.8 | 1989 · 北约进攻 | 1–18 |

## 运行

- Godot 4.8（GL Compatibility）。`project.godot` 的 `run/main_scene` 指向 `home.tscn`。
- 编辑器打开 `E:\Project_SCS\SCS_IC` 运行；命令行：
  `E:\godot\Godot_v4.8-stable_win64.exe --path E:\Project_SCS\SCS_IC`
- 设计分辨率 896×414，Android 横屏；桌面窗口默认 2 倍（`window_override` 1792×828）。
- 设置写入 `user://settings.cfg`：全屏、`content_scale_factor`（100/125/150%）。

## 目录分层

| 层 | 位置 | 说明 |
|---|---|---|
| L1 通规内核 | `scripts/core/`、`scripts/ui/`、`scripts/ai/`、`scripts/net/`、`scripts/app.gd` | 流程 / ZOC / 移动 / 堆叠 / 增援 / 战斗 / 撤退 / 推进 / 进击 / 补给 / 格控 / 界面 / 联机；**不写作品名、剧本号、年份**（`tools/check-layer-edges.ps1`、`tools/check-master-discipline.ps1` 守） |
| 系列常量 | `data/series/scs-1.8.json` | 通规常量（ZOC +2MP、突袭 2MP、取整、阶段骨架、OOS 效果…），`SeriesRules` 读取 |
| L2 IC 作品层 | `scripts/works/ic/`（profile / rules / tables / airwar / landings / munitions / runup） | 铁幕专规：`profile.gd` 是钩子入口；`airwar.gd` 7.3–7.4 空战；`munitions.gd` 核化 / 化学；`landings.gd` 7.6；`runup.gd` 6.0–6.3 |
| L3 IC 数据 | `data/works/ic/`（`work.json`、`units.json`、`map.json`、`tables/`、`scenario_10_*.json`、`markers.json`、增援表） | 由 `tools/import_ic_data.py` 从冻结快照导入（见 `docs/IC接入交接.md`） |
| 素材 | `assets/map/ic.png`、`assets/counters/ic/`（+ `pack_iron-curtain.res`）、`assets/markers/`（GR_AIR / SU_AIR / Clear 等根目录标记）、`assets/fx/`、`assets/fonts/`、`assets/staff/advisor.jpg`、`assets/staff/portraits/`（4 张参谋立绘：美军 / 苏军装甲兵上校 × 早期年代 / 现代，384×512 透明底） | 只带 IC 需要的 |
| 测试 | `tests/test_ic_*.gd` + 不依赖四作夹具的通用 L1 用例 | 见下 |
| 工具 | `tools/`（导入 / 地图快照 / 三门禁 / 手牌整包） | 四作专用工具已随四作移走 |

## IC 专规模块（已接）

- **空战 7.3 / 7.4（1.10）**：Air War 阶段五盒名册（Available / Air Superiority / Strike / Dead / Recover），热座保密指派 7.3b → 掷空优 → 潜在损失检定 → 损失结算 → 地面打击；窗口 `airbox_window`。
- **核化 / 化学武器 8.x**：Special Munitions 阶段，释放 / 瞄准 / 结算；窗口 `spec_window`。
- **登陆 7.6 / 2.3b**：Special Assets Box 空降 / 两栖登陆；窗口 `land_window`。
- **Run-Up 6.0–6.3**：`mode = "runup"`，逐堆移动 + 续掷骰（6.0e/f）+ 整备（6.2a）；窗口 `runup_window`。
- **入场类别 5.3a / 5.3b / 9.1 / 2.3b**：点名格 / 5.3b 按国别许可格 / 9.1 POMCUS 可选 / 2.3b 候选二选一；窗口 `ic_opt_window`。
- **6.0c 铁幕格边 / 3.1f 国界限制 / 4.3d 三对白路双边**：`runUp.curtainEdges` 与国别数据驱动。
- **VP 台账 / 战略目标**：`vp` 格、战略目标与胜负阈值都在数据里。
- **战斗结算 CRT（4.3g / 7.2）**：通规 `load_work` 调作品钩子 `crt_for_scenario()` 把 `crt.json` 容器压成当前剧本年代的**单张表**再赋给 `state.crt`。早期年代走传统 2d6 表（通规 7.0/8.0/9.0/10.0；`r` = 守方撤退 3 格、No Retreat 地形忽略 `r`、OOS DRM ±2/+1/0/−2、守方地形左移一列、低于表底自动 A1）；之后年代走三段骰程序（7.2：逐攻方堆 / 逐守方单位 / 一次撤退骰，守方地形下移一行，Shift Only 行只由该位移进入；突袭 5.2a 同用）。赔率列/行一律按印面标签取（`state.attack_column()`，SCS 7.4 常规取整；`state.crt_is_odds_rows()` / `column_name()` 兼容逐行掷骰表）。

> 5 扇 IC 浮窗（airbox / spec / land / ic_opt / runup）都**按内容收紧**：高度 = 标题 + 说明 + 按钮行 + 清单内容，最多到视口剩余高（多出部分由清单滚动）；内容少时不再拉成 520 高的大白块。`tests/test_ic_window_fit.gd` 守这条。

## 测试与门禁

```powershell
$godot = 'E:\godot\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe'
# 单支
& $godot --headless --path E:\Project_SCS\SCS_IC --script res://tests/test_ic_work.gd
# 批量（列表逗号分隔，日志落 _工作文件\<LogName>）
pwsh -File E:\Project_SCS\SCS_IC\_工作文件\run_list.ps1 -Names 'test_ic_work,test_ic_airwar' -LogName 'x.log'

# 三门禁（都要绿）
pwsh -File tools\check-layer-edges.ps1
pwsh -File tools\check-master-discipline.ps1
pwsh -File tools\check-series-provenance.ps1
```

- IC 用例（`test_ic_*`）：work / crt / airwar / airwar_ui / ai_airwar / ai_victory / citypoints / entry / landings / special_munitions / runup / runup_ui / options_ui / reinf_window / reinf_window_ui / window_fit / staff_portrait / home_side / odds_rank / map_tracks / map_col0 / mapmove / supply_rhine / stacking / hexside_airmobile / full_game / battle_fx / residue（battle_fx / residue / home_side 守四作残壳不回潮与主菜单纯 IC 化；`full_game` 守 8 本整局流程）。
- AI 判胜/简报：`scripts/works/ic/profile.gd` 的 `ai_victory` / `ai_brief` 覆盖 10.x cityPoints 与 8.x victoryReasons（柏林触发 + 五条理由 + 8.2a 海道）；`test_ic_ai_victory` 守战役计划层契约。
- 通用 L1 用例只留了不依赖四作夹具的那些；四作残壳已清（程序内只剩 SCS 1.8 通规 + 铁幕一本），四作夹具的旧用例留在 `E:\Project_SCS\SCS` 那个程序里。

## IC 文本

- 操作说明：`data/manual/operations.json`。`general` 为 SCS 1.8 盘面操作（不点作品名），IC 专章在
  `works["iron-curtain"]`（9 节），由 `OperationManual.work("iron-curtain")` 装入操作手册窗口。
- 参谋立绘：`scripts/ui/staff_portrait.gd` 按 阵营（nato→美军 / wp→苏军）× 剧本年代（10.1、10.2 → 早期年代；10.3–10.8 → 现代）选 `assets/staff/portraits/` 里四张之一，未知输入回 `advisor.jpg`；原图取自 `E:\Project_SCS\美工\DeepSeek娘\Q版军装\13–16_*装甲兵上校*.jpg`（美工目录只在 `E:\Project_SCS\美工` 干活，仓内只放成品 PNG）。
- 参谋只走本地：军情、拟案、托管都在本机计算，不联网、不外发军情（原 DeepSeek 线上咨询已随第九批删除）。

## 文档

- `docs/IC接入交接.md`：IC 接入的契约、数据来源、隔离与边界。
- `docs/待办事项-IC-2026-12-25.md`：IC 逐项台账（含未决项与已知缺口）。
- `docs/通规集.md`、`docs/通规-专规边界.md`：通规条目与分层纪律。
- 四作专属的历史文档、审查与旧界面截图已于 2026-12-26 移出本仓（原件以 `E:\Project_SCS\SCS` 那个程序为准）；
  其余通用引擎文档（联机、大厅、参谋、PVE AI 等）仍在 `docs/`。
