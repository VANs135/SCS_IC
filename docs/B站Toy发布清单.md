# B站 Toy 发布清单（SCS《铁幕》网页轻量版）

2026-12-31 · 对应包：`_工作文件/发布/SCS-IC-web-bilibilitoy.zip`（44.20MB，含「参谋默认关」与「多人入口编译掉」两批）

## 结论

**包能发，硬限制全兜住了；真正卡人的是权限、版权、联机三条。** 首发建议「链接访问」+ 小号试玩，别一上来就公开发。

## 平台硬限制 × 本项目现状

| 限制项 | 官方口径 | 本项目 |
|---|---|---|
| 整包大小 | ≤ 50MB，超出需在「创作者设置」里单独申请 | 44.20MB（解压 76.5MB）✅ 余 5.8MB |
| 入口文件 | `index.html` 单独 1MB 上限 | 10KB ✅ |
| 包结构 | zip **根目录**直接是 `index.html`，不能再套一层文件夹 | ✅ |
| 文件后缀 | 只发布白名单后缀，其余（含 `.pck`）自动过滤 | 原包的 `.pck`／`使用说明.txt`／`*.import` 会被吃掉 → 已改 `.data` + `README.md` ✅ |
| 站外跳转 / 第三方登录 / iframe | 一律禁止 | 程序内无外链，relay 地址由玩家自己填 ✅ |
| 自由文本输入 | 须接内容安全检测 `checkInputSafety`，或开启「访问者水印」，否则审核直接驳回 | 当前 Toy 包把多人入口编译掉了 → 无自由文本输入 ✅（放开多人前必须先接检测） |
| 自建后端 / 外部接口 | 需在发布后台开通「外部服务访问」并登记域名（不支持裸 IP），2027-01-23 起审核拦截 | Toy 包无外部请求（联机入口编译掉）✅；PC 版仍走 relay |
| 素材版权 | 与视频同标准，投诉即处理 | SCS 商业兵棋素材（地图／算子／规则扫描图）⚠️ 最大风险 || 横竖屏 / 沉浸 | 由 Toy SDK 的 `setContainerMode` 控制 | 已在包内注入，容器存在时请求 `{orientation:'landscape', immersive:true}` ✅ |
| 引擎兼容 | 官方 FAQ 明说 Godot 4 Web「兼容性一般、需全量下载」，Web 向推荐 ThreeJS/Unity | 只能接受；首屏 47MB 工程包，手机加载偏慢 |

## 本次改了什么

- `tools/pack_bilibili_toy.ps1`（新）：只拷白名单文件 → `index.pck` 改名 `index.data` → 改 `GODOT_CONFIG`（`mainPack` + `fileSizes` 键）→ 注入容器适配 → 生成 README → 打成根目录平铺的 zip → 四条体检（白名单／根目录／50MB／1MB）。
- `tools/bilibili_toy_adapter.js`（新）：检测到 Toy 容器的 `toy` 全局对象才动作，普通浏览器里空转。
- 产物：`_工作文件/发布/bilibili-toy/`（待传目录）、`_工作文件/发布/SCS-IC-web-bilibilitoy.zip`。
- 32 批：作战参谋改成**设置里的可选开关，默认关闭，标注「测试中」**（局内设置窗第 5 行「参谋（测试中）」→ `AppSettings.staff_enabled`，关着时对局右下角不出现立绘、也没有拟案／托管入口；开关即时生效；`恢复默认` 一并关掉）。Toy 包里因此默认是干净的纯棋盘玩法，观众打开不会被参谋面板劝退。
- 33 批：Toy 包**不摆「多人游戏」入口**（编译期开关）。`scripts/core/build_flags.gd` 读 Godot 自定义特性 `toy`，导出预设「Web (轻量发行)」的 `custom_features="toy"` 就是开关；主菜单卡片按可用项顺排（Toy 包是 单人游戏／设置／操作说明 三张）；`multi`/`lobby`/`net_*`/`room` 这些联机页在 Toy 包里一律退回主菜单，`_goto`/`_choose_mode` 也挡住，不是只把按钮藏起来。PC 版与不带 `toy` 特性的网页版照旧有联机。注意「PVP 同机」（一台设备两人交替）也挂在这个入口下、一并隐藏——它本身不联网，之后想单独放回来，把 `_render_modes` 的联机大厅与同机两张卡拆成两个开关即可。

## 实测

- 本地 `http.server` + 无头 Edge（SwiftShader WebGL）打开包内 `index.html`：主菜单正常渲染，`index.data` 被 `mainPack` 正确加载 —— 证明改名没破坏 Godot 的包加载。
- 截图：`_工作文件/发布/bilibili-toy-smoke.png`（Toy 包主菜单只有 单人游戏／设置／操作说明 三张卡，无「多人游戏」）。
- `tests/test_ic_toy_flags.gd`：25 项全过——强制 Toy 时主菜单无多人卡、八个联机页全退回主菜单、`_goto`/`_choose_mode` 拒绝、不拉起大厅客户端；非 Toy 时四张卡与联机入口照常。
- 未验证：真实 B站 App WebView 里的横屏／安全区、Toy SDK 实际返回的容器状态（要上传后在有权限账号下才看得到）。

## 发布步骤

1. 打开 <https://www.bilibili.com/toy/publish/>，确认账号已开通 Toy 权限；进不去就走「权限申请」（每周二、周四集中处理）。
2. 上传 `SCS-IC-web-bilibilitoy.zip` 原样，不要再压一层文件夹。
3. 填名称／封面（4:3 与 16:9）／图标／分类；「参与活动」按需勾。
4. 可见性先选**链接访问**，用小号在 App 内打开实测：横屏是否生效、触摸是否够大、首屏加载多久。
5. 确认无误再转**所有人可见**（会由账号自动发一条公开动态）。
6. 视频联动：投稿带 tag `bilibilitoy` + 话题「哔哩哔哩Toy创意挑战」；视频绑定后 Toy 会挂在视频详情页下方，再申请推流。

## 想发多人／公开之前，按顺序解决

1. **版权**（决定性）：Toy 素材按视频标准审核，商业兵棋的扫描素材被投诉就是下架。要么换自制／授权素材，要么只在小范围用「链接访问」。
2. **昵称输入**：联机的「玩家ID／称呼」是自由文本，接 `checkInputSafety` 或开「访问者水印」。**Toy 包当前已把整个多人入口编译掉**，这一条在放开多人之前必须先做完。
3. **relay 后端**：申请「外部服务访问」权限 + 登记域名（裸 IP 不行），否则 2027-01-23 后带外部请求的作品审核拦截。

### 放开多人（开关怎么拨）

1. 后台办好 2、3 两条（昵称接 `checkInputSafety`、域名登记通过）。
2. 删掉 `export_presets.cfg` 里 Web 预设的 `custom_features="toy"`（或把 `build_flags.gd` 的 `TOY_FEATURE` 改成不带的值），重新导出 + 打包。
3. 回本地验一遍：`tests/test_ic_toy_flags.gd` 里「plain」那组断言（主菜单有四张卡、`multi` 能进、`联机大厅` 在）就代表放开了。
4. **题材**：核化武器、1945–1989 冷战、10.7/10.8 的 1989 剧本可能卡审；Toy 版可先只开 10.3（1962）一条。
5. **体积**：47MB 工程包在手机 WebView 里是慢的。真要做公开版，建议裁一个只含 1–2 个剧本的试玩包（地图降采样 + 只带需要的算子与音频）。

## 复跑

```powershell
# 0) 降体积：把工程复制到 _工作文件\web_light\proj 并降采样地图/特效贴图（必须从副本导出，
#    否则导出的是 63MB 全质量 pck，整包会顶到 50MB 线上）
py _工作文件\web_light_stage.py

# 1) Godot 从副本导出 Web（preset「Web (轻量发行)」，--import 先把降质贴图重导一遍）
godot --headless --path _工作文件\web_light\proj --import
godot --headless --path _工作文件\web_light\proj --export-release "Web (轻量发行)" "_工作文件\发布\SCS-IC-网页轻量版\index.html"

# 2) 打包 + 体检
pwsh -File tools\pack_bilibili_toy.ps1 -ExportDir "_工作文件\发布\SCS-IC-网页轻量版"

# 若平台把 .data 也过滤（上传后 index.data 404），退回原名再试：
pwsh -File tools\pack_bilibili_toy.ps1 -ExportDir "_工作文件\发布\SCS-IC-网页轻量版" -PackName index.pck
```

## 依据

- 《Toy 开发者 FAQ》（更新至 2026.12.01）：50MB／index.html 1MB／白名单过滤／根目录／Godot 兼容性。 <https://www.bilibili.com/opus/1241171666570051585>
- Toy 平台介绍（可见状态、推流、联投、tag 与话题）。 <https://www.bilibili.com/toy/intro>
- 【更新日志 26.12.23】外部服务访问与 iframe 权限 2027-01-23 起审核拦截、用户输入安全检测与访问者水印。 <https://www.bilibili.com/opus/1284939230136500231>
- 【更新日志 26.12.16】Toy 内链接不得跳转站外、不支持 iframe 外部网页。 <https://www.bilibili.com/opus/1282361334969663494>
- 白名单后缀表（社区整理，含 `.wasm` / `.data`，不含 `.pck`）。 <https://pygamestudio.com/zh-cn/platform/bilibili_toy/>
