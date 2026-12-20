extends Control
## 安卓专用操作帮助，打开时保留下面菜单与暂停状态。

signal closed

const TITLES := ["搜打撤操作", "配装与撤离", "丧尸潮模式"]
const PAGES := [
	[
		["移动与冲刺", "视野默认跟随左摇杆方向。推到外圈冲刺，冲刺会消耗体力并暂时退出精瞄。"],
		["瞄准与转向", "点场景让准星和视野转向该点。操作开火圈时以圈内拖动方向为准，点「瞄准」键切换精瞄。"],
		["开火与停火", "保持按住并拖出圈边缘，武器会持续开火。松手或拖回圈内停火。"],
		["武器按钮", "点「换弹」更换弹匣，点「近战」挥砍，点「切枪」切换当前枪械。"],
		["拾取与交互", "靠近容器时点「交互」。可拖动已显现物品，等全部显现后可点「全部拾取」。"],
		["暂停", "点右侧的暂停图标打开菜单。菜单中可继续行动或查看本页。"],
	],
	[
		["营地配装", "打开完整仓库。把枪、护甲和近战武器拖进对应装备槽，配件拖入配件格。"],
		["整理背包", "点背包图标打开背包。点选物品后可点「旋转」，也可以用「自动整理」。"],
		["设置快捷栏", "从背包拖动医疗、药剂或投掷物到快捷槽，也可点快捷槽轮换背包里的可用物品。"],
		["使用快捷物品", "战斗中在 2 秒内连续点按同一快捷格两次。治疗期间避免攻击或受击。"],
		["呼叫撤离", "按地图提示进入绿色撤离区。点「交互」呼叫撤离，在圈内停留 6 秒。"],
		["正式结算", "正式行动成功撤离后带回物资。死亡或放弃会丢失当局装备和背包。训练物资随退出清除。"],
	],
	[
		["移动", "拖动左侧摇杆走位。角色自动瞄准射程内的敌人并攻击。"],
		["升级", "击杀敌人后拾取废料经验。升级时点选一张卡，装备会放入背包。"],
		["装备生效", "背包里的武器、护甲和配件直接生效。装备上限随等级提升。"],
		["管理背包", "点右下角「背包」。点选物品后可使用、旋转或拆解，也可点「整理」。"],
		["恢复与返回", "选中恢复道具，再点「使用」。管理完毕点「返回」继续当前波次。"],
		["独立进度", "丧尸潮是独立玩法，装备和物资只在本轮生存中有效。"],
	],
]

var _shade: ColorRect
var _titles: Array[Label] = []
var _details: Array[Label] = []
var _tabs: Array[Button] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shade = UI.rect(self, Rect2(), Color(0.007, 0.012, 0.012, 0.93))
	_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_fit()
	get_viewport().size_changed.connect(_fit)
	UI.panel(self, Rect2(270, 136, 1380, 808), Color("111718"), UI.AMBER_DIM, 2, 2)
	UI.label(self, "触屏帮助", Vector2(326, 174), 42, UI.INK, "body", 660)
	UI.close_button(self, Rect2(1536, 164, 58, 58), _close)
	for i in TITLES.size():
		var tab := UI.button(self, TITLES[i], Rect2(326 + i * 282, 253, 262, 58), _show_page.bind(i), "ghost", 23)
		tab.toggle_mode = true
		_tabs.append(tab)
	UI.hline(self, 326, 342, 1268, UI.AMBER_DIM)
	for i in 6:
		var y := 365 + i * 81
		_titles.append(UI.label(self, "", Vector2(342, y), 23, UI.AMBER, "body", 218))
		var detail := UI.label(self, "", Vector2(576, y), 21, UI.INK, "body", 980)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_details.append(detail)
		UI.hline(self, 342, y + 61, 1232, Color("30393a"))
	UI.button(self, "返回", Rect2(1322, 866, 272, 52), _close, "normal", 22)
	_show_page(0)

func _fit() -> void:
	UI.fit_menu(self)
	UI.cover_viewport(_shade)

func _show_page(page: int) -> void:
	for i in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == page)
	for i in _titles.size():
		_titles[i].text = PAGES[page][i][0]
		_details[i].text = PAGES[page][i][1]

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	closed.emit()
