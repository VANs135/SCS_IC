# PVE 应答 AI

玩家自己的指挥入口见[对局内作战参谋](staff-dock.md)。AI 对手、参谋托管与编制指挥共用同一套本地决策核：行军规划、逐条校验和玩家批准流程。参谋单独读取当前席位的作战目标，AI 对手不接收玩家命令。

一句话：AI 只做**玩家在界面上做的那些决定**（选目标、走格、开火、进攻、结束阶段），掷骰、补给、DG、VP 全部还是规则层的事。所以 AI 不可能越权，它调的就是 `GameState` 的公开接口。

## 1. 手动 / 自动分工

| 操作 | 谁做 | 入口 |
| --- | --- | --- |
| 选单位、点目标格 | 手动 | `_on_hex_clicked()` / `_select_hex()` |
| 逐格移动（含整堆） | 手动 | `move_unit()` / `move_stack()` |
| 选炮兵、按「炮击 →」 | 手动 | `barrage_units_for_target()` / `resolve_barrage()` |
| 发起战斗（点红框） | 手动 | `attackers_for()` / `resolve_combat()` |
| 突击 | 手动 | `overrun_targets_for()` / `resolve_overrun()` |
| 空袭目标 | 手动 | `air_targets()` / `resolve_air_strike()` |
| 结束阶段、推进回合 | 手动 | `end_phase()` |
| 视图开关（控制区/VP/补给）、缩放平移 | 仅玩家 | `_toggle_overlay()`、`board` 手势 |

自动、任何人都改不了：

- 骰子与 CRT 查表、战果、Kill Roll、减损
- 补给追踪、断补标记、断补半值与失 ZOC
- ZOC 加价、地形 MP、过河限制、天气修正
- DG/OOS 效果、超堆叠 DG、撤退损失与推进
- 清理阶段、VP 计分、回合切换与结束判定

## 2. AI 每阶段怎么打

| 阶段 | 行为 |
| --- | --- |
| 增援 / 补给 / 清理 | 没有可点的东西，直接结束 |
| 炮击 | 先花掉剩余空袭架次（打守方 D 最高的格），再按守方 D 值从高到低开炮；每一步重算合法炮列表，所以每炮每回合一次、每目标上限、观察员门禁都按规则走 |
| 移动 / 进击 | 单位按「离最近敌军」从近到远排队，逐格靠近，走到邻格就停，把开火权留给战斗阶段；被 DG/OOS/ZOC 挡住时由 `reachable()` 自己拒绝 |
| 战斗 | 只打 odds ≥ 1:1（把地形左移算进去），每次打完重新评估 |
| 突击 | 只在 odds ≥ 4:1 且规则允许时用，宁可不打 |

节奏由 `ai_delay`（默认 0.08 s/拍）控制，一次只做一个决定，做完刷新盘面，所以玩家能看着 AI 一格一格推。

## 3. 界面怎么配合

- 选边在开局前完成：主菜单「单人 → PVE」先进「选择阵营」，点北约或华约，AI 自动执另一方；之后选剧本（10.1–10.8）。选的只是「玩家执谁」，不是「AI 开关」，所以 AI 一定要有对手方。
- PVE 难度在开局前选：选边页是完整「新兵 / 老兵 / 王牌」块，剧本直开行与房间 AI 补位是同一块压成一行；默认老兵。盘面内只显示只读的 `AI 档位` 状态，不提供切换，避免中途改变对手强度。
- 玩家执任一方时，AI 执另一方，若开局行动方就是 AI 方，`_ready` 里直接开跑。
- 轮到 AI 时右下角按钮变「AI 行动中」并禁用，玩家点不动阶段。
- AI 半回合结束只在顶部出一行自动消失的提示（如 `北约 · 炮击 3 · 战斗 7 · 移动 36`），不弹窗、不挡盘面（`_toast()`，2.6 s 自隐）。
- 阶段隔离在 PVE 下按**玩家阵营**算：AI 走棋时玩家点自己的部队仍能看卡，但看不到对方单位明细。

## 4. 边界

- 只有 PVE 需要选边；SOLO 一人控两方、PVP 两人各一方，都不走这一步。
- SCS 是公开信息，没有战争迷雾，所以不存在「隐藏 AI 手牌」这类东西。
- 新兵档（`SimpleAI` 基线）不看补给线，不会为了不断补而后撤，也不会守 VP 城；目前只做「压上去、能打就打」。老兵/王牌档见第 5 节。
- 多人联机见 `docs/lobby.md` 与 `docs/SCS联机-多人同方4V4方案.md`；PVE 的对手方可以来自房间的「AI 补位」。
- IC 作品层目前**没有覆写** `ai_brief()` / `ai_victory()`；`WorkProfile` 也没有定义 `vp_map_hexes()`（调用方都先用 `has_method("vp_map_hexes")` 探测）。AI 走通用兜底：有 `victory.locations` 的剧本（10.1 / 10.2 / 10.6 / 10.8）由 `AiEvaluator._fallback_targets()` 按地点权重取目标格，其余剧本（10.3 / 10.4 / 10.5 / 10.7）没有显式胜法路径，只按敌军/地形等通用评分行动；给 IC 补 `ai_victory` 供参谋推荐是后续待办。

## 5. 三档决策质量

- **调度**：`AiCommander.setup()` 按难度选脑——新兵 `SimpleAI`；老兵/王牌 `TacticalAI`（`scripts/ai/tactical_ai.gd`，继承 `SimpleAI`，共用全部规则入口与动作流程）。同一指挥官换档会换脑。
- **评分器 `AiEvaluator`**（`scripts/ai/ai_evaluator.gd`，只读）：按 `state.state_revision` + 回合缓存；目标价值来自 `profile.ai_brief()` + 在场敌军；补给风险来自 `supply_map()`（空表视为未判定不罚）；威胁图按敌军相邻印刷攻击力；步数价值按攻/防/移动/两步/炮兵。CRT 期望用 `preview_combat()` + 2d6 分布算 `ev/win`。
- **简报 `profile.ai_brief(state, side)`**：基类返回 `{}`；IC 未覆写时 `AiEvaluator._fallback_targets()` 取 `victory.locations` 的目标格与权重。保留此钩子供作品层提供更细的目标/偏好。
- **老兵**：移动在合法候选中按「离最近目标每近 1 格 +8」叠加目标拉力、断补惩罚、ZOC/威胁、堆叠、离图格偏好，原地更优就不动；断补单位可向外挪回补给网；炮击/空袭按守备 + 目标价值 + 堆叠排序；战斗/突袭按 CRT 期望值挑目标（仍守 1:1 / 4:1 门槛）。减损/偏差/落点选择也按评估器挑。
- **王牌**：移动候选取老兵分前 8 格，叠加「到该格后下一战斗阶段可打出的最佳相邻攻击收益」与守点预备队加成；单决策预算 140 ms，超时降级回老兵评分并计 `ace_fallbacks`（测试开关 `force_budget_fallback`）。
- 验收：IC 空战 AI 由 `tests/test_ic_ai_airwar.gd` 覆盖；整体 AI 行为基线用 `_工作文件/ai_digest.gd` 输出摘要比对（探针不入库、未经授意不自动跑）。

## 6. 战役意图与判胜对照

三档 AI 通过 `AiCampaignPlanner` 读取 `profile.ai_brief()` / `profile.ai_victory()` 的胜利路径与守备名单，在本地维持主计划、保留预备队并记录改案。作品层继续决定能走到哪里、怎样算控制和胜负。新兵按任务调整目标距离，老兵和王牌在目标评分中体现分工。实际移动仍须经过规则判定。

- **战役计划层 `AiCampaignPlanner`**（`scripts/ai/ai_campaign_planner.gd`）：三档 AI 共用；按 `state_revision/回合/阶段/损失数/出图数` 缓存重建。`ai_victory.win_plans` 编译为本方显式胜法（all/count/score、negate_plans、no_losses、historical、latest_turn），无显式胜法时从胜路径合成 `auto_win`/`deny_opponent`，数值判胜再补 tier 0 的 `score_primary` 兜底（避免通用分压过剧本胜法）。记录并对外提供 `primary_plan()/opponent_primary_plan()`、`latest_action_turns()`、`reserved_units()/is_reserved()`、`change_log_entries()`、`best_abandoned_plan()`、`summary()`。不可行计划（缺要求、过最晚时点、无损条件失效、连续断补剩余回合不足、损失超上限）降级并记录改案理由。
- **判胜对照 `WorkProfile.ai_victory(state, side)`**：契约是返回对该方越大越好的 `score`、从低到高的 `bands[{min,max,text}]`、未/已达成的胜利路径 `paths[{id,label,side,hexes,weight,met,deadline_turn}]` 与 `remaining_turns`（`lastTurn - turn + 1`）；基类返回 `{}`。**IC 尚未覆写**：`AiCampaignPlanner` 的计划与路径表为空，通用目标兜底由 `AiEvaluator._fallback_targets()` 取 `victory.locations`；10.3 / 10.4 / 10.5 / 10.7 的 `wpWin` / `natoWin` / `berlinTriggerHexes` 胜负口径尚未映射进来；给 IC 补 `ai_victory` 后路径权重、期限紧迫度与参谋推荐将自动接入。
- **评估器**：`AiEvaluator` 消费 `ai_victory`，未达成的己方路径格按 `weight × 紧迫度` 并入目标表（剩余 ≤2 回合 ×1.6、≤4 回合 ×1.25，过 deadline 再 ×1.3），对方路径权重 ×0.8 作为守点要点；提供 `band_rank()`、`plan_summary()`。
- **增援部队的合理运用**：
  - 有代价增援（`optional + vpCost`）：`TacticalAI._step_reinforcement()` 先算扣分后档位，**掉档就放弃**并写入日志「放弃增援 …：原因」；不掉档（或无代价）才入场。IC 10.x 数据当前没有这类增援，分支保留作通用路径。
  - 入场落点仍按评估器目标拉力/堆叠/道路行军条件挑格，而目标拉力现在包含判胜路径与紧迫度，因此增援优先投向当前胜负所需的方向。
- **行军目标选取**：行军不再按几何最近去追散兵。`AiEvaluator.goal_hexes(uid)` 只取未达成的己方胜利路径格（对方路径保留为争夺/固守要点；无战役路径时才回退简报目标），出图格只对 `unit_may_exit(uid)` 为真的单位开放；`goal_priority()` 按「权重 ÷ (1+距离)」挑具体目标，并降低已被友军占住的己控目标权重，使控制环等多格目标自动铺开。`TacticalAI._move_targets()`/`_best_goal()` 改用该目标表。
- **已达标兜底**：`AiEvaluator.goal_priority()` 在己方胜利路径全部达成（`_goal_w` 为空）时，兜底敌军目标不再被误判为 `-INF`，避免 AI 达标后整军停摆。
- 自对演验证（老兵档）与 `tests/test_ai_*.gd` 系列属前期多作品阶段的历史验收记录，已随四作移出本仓；当前 IC 回归不自动跑 ai-selfplay，按台账「未决项」跟进。