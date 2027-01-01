class_name BuildFlags
extends RefCounted

## 构建差异开关：靠导出预设的自定义特性（Godot 的 OS.has_feature）在编译期分叉，
## 同一份代码出 PC / 网页 / B站 Toy 三种包，运行时不用玩家去点。
##
## 现在只挂一条：Toy 包暂不开放多人。
##  - 联机的「玩家 ID／称呼」是自由文本，Toy 要求接内容安全检测（checkInputSafety）
##    或开访问者水印，否则审核驳回；
##  - 中继是自建后端，得先在 Toy 后台开通「外部服务访问」并登记域名（不收裸 IP）。
## 两条都办下来后，把导出预设里的 "toy" 特性去掉（或改 BuildFlags.toy_feature）即可恢复。

const TOY_FEATURE := "toy"


## 是不是 Toy 构建（导出预设 [preset] 的 custom_features 里带 "toy"）。
static func toy_build() -> bool:
	return OS.has_feature(TOY_FEATURE)


## 主菜单「多人游戏」是否开放。force_toy 给测试/预览用，等于临时当 Toy 构建跑。
static func multiplayer_enabled(force_toy := false) -> bool:
	return not (force_toy or toy_build())
