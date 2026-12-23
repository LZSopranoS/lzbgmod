
-- ==========================================
-- 基础配置区
-- ==========================================
QSwap_HotkeyName = "v"         -- 默认开关快捷键（仅在首次未保存过自定义按键时生效）
QSwap_SafeArea   = "LZQXHW"    -- 队友安全区（小黑屋）地图代码（不区分大小写，对应 LZQXHW.ARE）
QSwap_SafePoint  = "[260.520]" -- 离队队友传送回安全区后的坐标
QSwap_DirectJoin = true        -- true = JoinParty() 入队（类似 Ctrl+Q），false = 走确认对话入队，对话模式保证每次加入后KickedOut类变量归0，否则正常离队再JoinParty()直接加入后会出现KickedOut类变量不为0的情况。
                               -- true = 安全区(LZQXHW)内直接 JoinParty() 入队，非安全区自动走对话入队；false = 无论在哪个地图都强制走对话入队。

QSwap_ColorDirect = "^0xFF82BBEE"       -- UI 列表中“直接入队”队友名字的颜色
QSwap_ColorDialog = ""         -- UI 列表中“对话入队”队友名字保持原色（留空即可）
QSwap_CombatRange = 700        -- 战斗检测半径（像素，448 为原版角色标准视野范围）

-- ==========================================
-- 自动检测当前字体（基于 Infinity_GetContentHeight 行高比对）
-- ==========================================
QSwap_DebugFont = false        -- true = 首次打开面板时在消息栏打印实测行高 h；正常使用设为 false

local QSwap_SimSunH = 460      -- BG2EE 原版宋体在 30pt 下的 10 行实测高度（兼容启动顶层 460 / 进游戏后 456）
local QSwap_NotoH   = 400      -- EET 思源黑体在 30pt 下的 10 行实测高度（兼容启动顶层 400 / 进游戏后 406）

--进游戏后控制台输入Infinity_DisplayString(tostring(Infinity_GetContentHeight(styles.normal.font, 2000, "测\n测\n测\n测\n测\n测\n测\n测\n测\n测", 30, 1, 0))), 测高度结果456 / 406
local QSwap_ProbeText = "测\n测\n测\n测\n测\n测\n测\n测\n测\n测"    -- 10 行固定文本，用来放大字体行距差异
local qswapFontChecked  = false    -- 标记本次游戏运行是否已完成字体检测，避免重复检测
local qswapDebugFontMsg = nil      -- 暂存调试信息（因为顶层加载时消息栏可能尚未显示，延迟到首次打开面板输出）

-- 面板各控件对应的基础字体样式表，pt1=2.6.6.0宋体(或h>=430)，pt2=2.6.6.0思源黑体(或h<430且Baldur.lua不为NOTOSANS)，pt3=2.7.3.0思源黑体(或h<430且Baldur.lua为NOTOSANS)
local qswapBaseStyles = {
    { name = 'qswap_portrait', base = 'normal', pt1 = 11, pt2 = 15, pt3 = 12 }, -- 头像格
    { name = 'qswap_title',    base = 'normal', pt1 = 13, pt2 = 15, pt3 = 15 }, -- 标题
    { name = 'qswap_btn_rc',   base = 'button', pt1 =  8, pt2 = 10, pt3 =  8 }, -- 恢复 / 空出按钮
    { name = 'qswap_dhint',    base = 'normal', pt1 = 10, pt2 = 12, pt3 = 12 }, -- 丢装备提示
    { name = 'qswap_list',     base = 'normal', pt1 = 16, pt2 = 18, pt3 = 18 }, -- 空列表提示与候选队友列表
    { name = 'qswap_btn_cc',   base = 'button', pt1 =  7, pt2 =  9, pt3 =  7 }, -- 确认 / 取消 / 返回按钮
    { name = 'qswap_btn_hk',   base = 'button', pt1 =  6, pt2 =  8, pt3 =  6 }, -- 设置 / 快捷键按钮
    { name = 'qswap_title2',   base = 'normal', pt1 = 14, pt2 = 16, pt3 = 16 }, -- 管理面板标题
    { name = 'qswap_hint2',    base = 'normal', pt1 = 11, pt2 = 13, pt3 = 13 }, -- 管理面板操作提示
    { name = 'qswap_hint3',    base = 'normal', pt1 = 16, pt2 = 18, pt3 = 18 }, -- 管理面板空列表 / 战斗提示
}

-- 基于原版样式（normal/button）克隆出自定义样式，并锁定边距和禁用系统字体缩放滑块
local function QSwap_MakeStyle(name, baseName, point)
    styles[name] = {}
    local src = styles[baseName] or styles['normal']
    if src then
        for k, v in pairs(src) do
            styles[name][k] = v
        end
    end
    styles[name].pad = {0, 0, 0, 0}
    styles[name].useFontZoom = 0
    styles[name].point = point
end

-- 批量应用字号方案（pt1 / pt2 / pt3）
local function QSwap_ApplyFontPreset(ptKey, dhintPad)
    for _, cfg in ipairs(qswapBaseStyles) do
        local pt = cfg[ptKey] or cfg.pt1
        if not styles[cfg.name] then
            QSwap_MakeStyle(cfg.name, cfg.base, pt)
        else
            styles[cfg.name].point = pt
        end
    end
    styles['qswap_dhint'].pad = dhintPad
end

-- 执行一次字体检测并应用对应样式（整个游戏进程只成功执行一次）
local function QSwap_EnsureFontDetected()
    if qswapFontChecked then return end

	-- 1. 调用引擎测量 10 行 30pt 文本的像素高度（useFontZoom 固定传 0，不受游戏文字缩放影响）
    local font = styles.normal and styles.normal.font
    if not font or not Infinity_GetContentHeight then return end

    local ok, h = pcall(Infinity_GetContentHeight, font, 2000, QSwap_ProbeText, 30, 1, 0)
    if not ok or type(h) ~= "number" or h <= 0 then
		-- 引擎字体尚未初始化完成时直接返回，保持 qswapFontChecked=false，等首次打开面板时再重试
        return
    end

	-- 2. 就近比对实测高度：中间值为 430，h < 430 更接近思源黑体(400)，否则更接近宋体(460)
    local ptKey, dhintPad, hit, iniFont = "pt1", {0, 0, 0, 0}, "宋体(pt1)", ""
	if type(QSwap_SimSunH) == "number" and type(QSwap_NotoH) == "number" then
		if math.abs(h - QSwap_NotoH) < math.abs(h - QSwap_SimSunH) then
			dhintPad = {5, 0, 0, 0}
			local okIni, rawIni = false, ""
			if Infinity_GetINIString then
				okIni, rawIni = pcall(Infinity_GetINIString, "Fonts", "zh_CN", "")
			end
			iniFont = (okIni and type(rawIni) == "string") and string.upper(rawIni) or ""

			if iniFont == "NOTOSANS" then
				ptKey = "pt3"
				hit   = "2.7.3.0 思源黑体(pt3)"
			else
				ptKey = "pt2"
				hit   = "2.6.6.0 思源黑体(pt2)"
			end
		end
	end

    QSwap_ApplyFontPreset(ptKey, dhintPad)
    qswapFontChecked = true
    if QSwap_DebugFont then
        qswapDebugFontMsg = "[QSwap字体调试] ini=[" .. iniFont .. "] h=" .. tostring(h) .. " -> " .. hit
    end
end

-- 启动阶段：先以 pt1 建好样式防止空引用，再立即尝试检测一次
QSwap_ApplyFontPreset("pt1", {0, 0, 0, 0})
QSwap_EnsureFontDetected()

-- ==========================================
-- 运行时状态（由 .menu 界面直接读取或修改）
-- ==========================================
qswapOpen            = false     -- 换人面板当前是否处于打开状态
qswapInCombat        = false     -- 当前打开/刷新列表时是否处于战斗中
qswapPlayer1Slot     = 0         -- 主角（Player 1）当前所在的头像栏位下标（0~5）
qswapEditingSlot     = 1         -- 当前正在编辑的头像栏位下标（0~5）
qswapPending         = {}        -- 各栏位待执行操作，下标 0~5：nil=不变 / "__EMPTY__"=空出 / { id, cn }=换入指定队友
qswapPickerList      = {}        -- 右侧候选队友列表（元素为 { id, cn, label }）
qswapPickerSel       = 0         -- 候选列表当前选中行下标
qswapManageList      = {}
qswapManageSel       = 0
qswapDropInventory   = false     -- 离队时是否丢下身上物品
--qswapMarkedCache = {}          -- 预留：Lua内存缓存表，全局变量跨存档常驻，已改用实时遍历安全区生物列表
qswapBindingKey      = false     -- 是否处于“等待玩家按下新快捷键”的改键状态
qswapHotkeyCode      = nil       -- 当前生效快捷键的 SDL 键码
qswapHotkeyName      = string.upper(QSwap_HotkeyName)      -- 当前生效快捷键的显示名称

local qswapLastCombatCheck = 0   -- 上次后台刷新战斗状态的时间戳（ms）

function QSwap_GetHotkeyButtonText()
    if qswapBindingKey then
        return "请按新键 (ESC取消)"
    end
    return "快捷键: " .. tostring(qswapHotkeyName)
end

function QSwap_StartBindHotkey()
    qswapBindingKey = true
    Infinity_DisplayString("快速重组队伍模式: 请按下新的快捷键（按 ESC 取消改键）")
end

-- ==========================================
-- EEex 底层辅助函数
-- ==========================================

-- 获取游戏主对象 CGameInfGame
local function QSwap_GetGame()
    return EngineGlobals.g_pBaldurChitin.m_pObjectGame
end

-- 读取生物的脚本名（Death Variable，用于拼接死亡全局变量名）
local function QSwap_GetScriptName(sprite)
    if not sprite then return "" end
    local ok, res = pcall(function()
        return EEex_ReadString(EEex_UDToPtr(sprite) + 0x488)
    end)
    if ok and type(res) == "string" then
        return res
    end
    return ""
end

-- 判断生物当前是否处于配置的安全区（小黑屋）地图内
local function QSwap_IsInSafeArea(sprite)
    if not sprite then return false end
    local ok, area = pcall(function()
        return sprite.m_currentArea:get()
    end)
    if ok and type(area) == "string" then
        return string.upper(area) == string.upper(QSwap_SafeArea)
    end
    return false
end

-- 检查角色所在区域：true=在有效地图；false=确认区域为空或 NONE；nil=读取失败
local function QSwap_CheckCurrentArea(sprite)
    if not sprite then return nil end
    local ok, area = pcall(function()
        return sprite.m_currentArea:get()
    end)
    if not ok or type(area) ~= "string" then
        return nil
    end
    area = string.upper(area)
    if area == "" or area == "NONE" then
        return false
    end
    return true
end

-- 判断角色是否已死亡：先检查个体自身 HP，再按有效脚本名检查 SPRITE_IS_DEAD（排除空值与 "None"）
local function QSwap_IsDeadByGlobal(sprite)
    if not sprite then return false end

    -- 1. 先检查个体当前 HP（自建角色脚本名通常为 "None"，必须靠各自 HP 判断生死）
    local hpOk, hp = pcall(function()
        return sprite.m_baseStats and sprite.m_baseStats.m_hitPoints
    end)
    if hpOk and type(hp) == "number" and hp <= 0 then
        return true
    end

    -- 2. 再检查全局死亡变量（排除空字符串与 "NONE"，防止 SPRITE_IS_DEADNONE=1 连坐所有自建队友）
    local dv = QSwap_GetScriptName(sprite)
    dv = string.match(dv, "^%s*(.-)%s*$") or ""
    local upperDV = string.upper(dv)
    if upperDV == "" or upperDV == "NONE" then
        return false
    end
    return QSwap_GetGame().m_variables:getInt("SPRITE_IS_DEAD" .. upperDV) == 1
end

-- 检测角色身上是否带有禁锢术效果（Opcode #211: Imprisonment）
local function QSwap_IsImprisoned(sprite)
    if not sprite or not EEex_Utility_IterateCPtrList then return false end
    local imprisoned = false
    pcall(function()
        if sprite.m_timedEffectList then
            EEex_Utility_IterateCPtrList(sprite.m_timedEffectList, function(effect)
                if not imprisoned and effect and effect.m_effectId == 211 then
                    imprisoned = true
                end
            end)
        end
    end)
    return imprisoned
end

-- 检测当前小队是否处于战斗中（检查任一在队成员视野内是否存在存活的 [ENEMY] 目标）
function QSwap_IsInCombat()
    if not EEex_Sprite_GetAllOfTypeStringInRange then return false end
    local count = Infinity_GetNumCharacters()
    for i = 0, count - 1 do
        local pc = EEex_Sprite_GetInPortrait(i)
        if pc then
            local ok, enemies = pcall(EEex_Sprite_GetAllOfTypeStringInRange, pc, "[ENEMY]", QSwap_CombatRange, false)
            if ok and type(enemies) == "table" then
                for _, enemy in ipairs(enemies) do
                    local hpOk, hp = pcall(function()
                        return enemy.m_baseStats and enemy.m_baseStats.m_hitPoints
                    end)
                    -- 过滤掉已经死亡（HP <= 0）的尸体，仅对存活敌人生效
                    if not hpOk or type(hp) ~= "number" or hp > 0 then
                        return true
                    end
                end
            end
        end
    end
    return false
end

-- 面板打开期间每 200ms 刷新一次战斗状态，实时同步两份名单的显示与提示
local function QSwap_RefreshCombatState()
    if not qswapOpen or not Infinity_GetClockTicks then return end
    local now = Infinity_GetClockTicks()
    if (now - qswapLastCombatCheck) < 200 then
        return
    end
    qswapLastCombatCheck = now

    local inCombat = QSwap_IsInCombat()
    if inCombat ~= qswapInCombat then
        QSwap_BuildPicker(qswapEditingSlot)
        if Infinity_IsMenuOnStack('QSWAP_MANAGE') then
            QSwap_BuildManageList()
        end
    end
end

-- ==========================================
-- 识别 Player 1 所在头像栏位
-- ==========================================
function QSwap_DetectPlayer1Slot()
    local game = QSwap_GetGame()
    local p1ID = game.m_characters:get(0)    -- m_characters[0] 固定为主角对象 ID
    local count = Infinity_GetNumCharacters()
    for i = 0, count - 1 do
        if EEex_Sprite_GetInPortraitID(i) == p1ID then
            qswapPlayer1Slot = i
            return i
        end
    end
    qswapPlayer1Slot = 0
    return 0
end

-- ==========================================
-- UI 交互逻辑（动态遍历全图全局生物链表 m_lstGlobalCreatures）
-- ==========================================

-- 判断某头像栏位是否允许编辑（主角所在格不可替换）
function QSwap_IsEditableSlot(slotIdx)
    return slotIdx ~= qswapPlayer1Slot
end

-- 可编辑且当前未被选中（用于控制头像栏位普通高亮/按钮状态）
function QSwap_IsEditableUnselected(slotIdx)
    return slotIdx ~= qswapPlayer1Slot and slotIdx ~= qswapEditingSlot
end

-- 可编辑且当前正被选中（用于控制头像栏位选中框状态）
function QSwap_IsEditableSelected(slotIdx)
    return slotIdx ~= qswapPlayer1Slot and slotIdx == qswapEditingSlot
end

-- 获取头像格上叠加显示的预览文本（空出=""，待换入=新队友名，未改动已有队友="?"，原空位=""）
function QSwap_GetSlotLabel(slotIdx)
    local p = qswapPending[slotIdx]
    if p == "__EMPTY__" then
        return ""
    elseif type(p) == "table" then
        return p.cn
    end
    if slotIdx < Infinity_GetNumCharacters() then
        return "?"
    else
        return ""
    end
end

-- UI面板标题（例如："2号位 (爱蒙)" 或 "5号位 (空位)"）
function QSwap_GetPickerTitle()
    local sprite = EEex_Sprite_GetInPortrait(qswapEditingSlot)
    local curName = sprite and sprite:getName() or ""
    if curName == "" then curName = "空位" end
    return tostring(qswapEditingSlot + 1) .. "号位 (" .. curName .. ")"
end

-- 空列表提示：战斗中优先提示“战斗中无法显示”，非战斗且无人可换才提示“暂无可换入队友”
function QSwap_GetEmptyListHint()
    QSwap_RefreshCombatState()
    if qswapInCombat then
        return "战斗中无法显示"
    end
    if #qswapPickerList == 0 then
        return "暂无可换入队友"
    end
    return ""
end

-- ==========================================
-- 统一候选队友生成：换人名单与管理名单共用全部筛选条件
-- includeHidden=false：换人名单，排除 QSWAP_HIDDEN=1
-- includeHidden=true ：管理名单，保留隐藏角色供恢复
-- ==========================================
local function QSwap_BuildCandidateList(includeHidden)
    local result = {}

    -- 战斗中两个名单都不显示任何角色
    qswapInCombat = QSwap_IsInCombat()
    if qswapInCombat then
        return result
    end

    local game = QSwap_GetGame()
    if not game or not game.m_lstGlobalCreatures then
        return result
    end

    -- 当前队伍成员（收集对象 ID 与队友名字；跳过主角 Player 1 自身名字避免误伤同名 NPC）
    local p1ID         = game.m_characters:get(0)
    local inPartyIDs   = {}
    local inPartyNames = {}
    local count        = Infinity_GetNumCharacters()
    for i = 0, count - 1 do
        local partyID = EEex_Sprite_GetInPortraitID(i)
        if partyID and partyID > 0 then
            inPartyIDs[partyID] = true
            if partyID ~= p1ID then
                local partySprite = EEex_GameObject_Get(partyID)
                if partySprite and partySprite:isSprite(true) then
                    local partyName = partySprite:getName() or ""
                    if partyName ~= "" then
                        inPartyNames[partyName] = true
                    end
                end
            end
        end
    end

    -- 已经预选到任意头像格的角色（同时排除同 ID 与同名角色，防止同次操作拉入两个同名队友）
    local pendingIDs   = {}
    local pendingNames = {}
    for slot = 0, 5 do
        if type(qswapPending[slot]) == "table" then
            pendingIDs[qswapPending[slot].id] = true
            if qswapPending[slot].cn and qswapPending[slot].cn ~= "" then
                pendingNames[qswapPending[slot].cn] = true
            end
        end
    end

	-- 遍历全局生物链表筛选
    local node = game.m_lstGlobalCreatures.m_pNodeHead
    while node do
        local sid = node.data
        if type(sid) == "number" and sid > 0
           and not inPartyIDs[sid] and not pendingIDs[sid] then
            local sprite = EEex_GameObject_Get(sid)
            if sprite and sprite:isSprite(true) then
                local isRecorded = sprite:getLocalInt("QSWAP_MARKED") == 1
                if isRecorded then
                    local isHidden = sprite:getLocalInt("QSWAP_HIDDEN") == 1
                    local areaState = QSwap_CheckCurrentArea(sprite)

                    if areaState == false then
                        -- 确认当前区域为 None/空（已离队消失）：永久移除标记，不再保留在名单记录中
                        sprite:setLocalInt("QSWAP_MARKED", 0)
                        if isHidden then
                            sprite:setLocalInt("QSWAP_HIDDEN", 0)
                        end
                    elseif areaState == true and not QSwap_IsDeadByGlobal(sprite) then
                        local name = sprite:getName() or ""
                        if name ~= "" then
                            if inPartyNames[name] then
                                -- 队伍中已有同名（最新）队友：永久移除名单里旧同名角色的标记
                                sprite:setLocalInt("QSWAP_MARKED", 0)
                                if isHidden then
                                    sprite:setLocalInt("QSWAP_HIDDEN", 0)
                                end
                            elseif (includeHidden or not isHidden)
                               and not pendingNames[name]
                               and not QSwap_IsImprisoned(sprite) then
                                local inSafe      = QSwap_IsInSafeArea(sprite)
                                local useDirect   = QSwap_DirectJoin and inSafe
                                local colorPrefix = useDirect and QSwap_ColorDirect or QSwap_ColorDialog
                                table.insert(result, {
                                    id          = sid,
                                    cn          = name,
                                    hidden      = isHidden,
                                    colorPrefix = colorPrefix,
                                    label       = colorPrefix .. name
                                })
                            end
                        end
                    end
                end
            end
        end
        node = node.pNext
    end

    -- 名称相同时按对象 ID 次级排序，保证刷新顺序稳定不跳动
    table.sort(result, function(a, b)
        if a.cn ~= b.cn then return a.cn < b.cn end
        return a.id < b.id
    end)
    return result
end

function QSwap_BuildPicker(slotIdx)
    qswapPickerSel = 0
    qswapPickerList = QSwap_BuildCandidateList(false)
end

-- 管理名单与换人名单使用同一份候选池；仅在隐藏状态时于名字后追加“(隐藏)”
function QSwap_BuildManageList()
    qswapManageSel = 0
    qswapManageList = QSwap_BuildCandidateList(true)

    for _, item in ipairs(qswapManageList) do
        -- 先显示角色名字，保留直接/对话入队对应的原始名字颜色
        local stateLabel = item.hidden and "(隐藏)" or ""
        item.label = (item.colorPrefix or "") .. item.cn .. stateLabel
    end
end

-- 管理面板空列表/战斗提示
function QSwap_GetManageEmptyHint()
    QSwap_RefreshCombatState()
    if qswapInCombat then
        return "战斗中无法显示"
    end
    if #qswapManageList == 0 then
        return "暂无已记录的队友"
    end
    return ""
end

function QSwap_ToggleManageRow(rowIdx)
    local item = qswapManageList[rowIdx]
    if not item then return end

    local sprite = EEex_GameObject_Get(item.id)
    if sprite and sprite:isSprite(true) then
        if sprite:getLocalInt("QSWAP_HIDDEN") == 1 then
            sprite:setLocalInt("QSWAP_HIDDEN", 0)
        else
            sprite:setLocalInt("QSWAP_HIDDEN", 1)
        end
    end

    QSwap_BuildPicker(qswapEditingSlot)
    QSwap_BuildManageList()
end

-- 打开管理面板时临时弹出 QSWAP_PICKER，防止点击穿透误触底部按钮及黑底叠加变暗
function QSwap_OpenManage()
    QSwap_BuildManageList()
    qswapLastCombatCheck = Infinity_GetClockTicks and Infinity_GetClockTicks() or 0
    if Infinity_IsMenuOnStack('QSWAP_PICKER') then
        Infinity_PopMenu('QSWAP_PICKER')
    end
    if not Infinity_IsMenuOnStack('QSWAP_MANAGE') then
        Infinity_PushMenu('QSWAP_MANAGE')
    end
end

-- 关闭管理面板时清理未完成的改键状态，并重新恢复 QSWAP_PICKER
function QSwap_CloseManage()
    qswapBindingKey = false
    if Infinity_IsMenuOnStack('QSWAP_MANAGE') then
        Infinity_PopMenu('QSWAP_MANAGE')
    end
    if qswapOpen and not Infinity_IsMenuOnStack('QSWAP_PICKER') then
        QSwap_BuildPicker(qswapEditingSlot)
        qswapLastCombatCheck = Infinity_GetClockTicks and Infinity_GetClockTicks() or 0
        Infinity_PushMenu('QSWAP_PICKER')
    end
end

-- 点击头像格，切换当前编辑栏位并刷新候选列表
function QSwap_SelectSlot(slotIdx)
    if Infinity_IsMenuOnStack('QSWAP_MANAGE') then return end
    if slotIdx == qswapPlayer1Slot then return end
    qswapEditingSlot = slotIdx
    QSwap_BuildPicker(slotIdx)
end

-- 点击“恢复”：取消当前栏位的待改动状态
function QSwap_SetReset()
    qswapPending[qswapEditingSlot] = nil
    QSwap_BuildPicker(qswapEditingSlot)
end

-- 点击“空出”：将当前栏位标记为离队
function QSwap_SetEmpty()
    qswapPending[qswapEditingSlot] = "__EMPTY__"
    QSwap_BuildPicker(qswapEditingSlot)
end

-- 切换“离队时丢下所有装备”复选状态
function QSwap_ToggleDrop()
    qswapDropInventory = not qswapDropInventory
end

-- 在UI名单里点击候选队友，预选入当前正在编辑的栏位
function QSwap_SelectPickerRow(rowIdx)
    local item = qswapPickerList[rowIdx]
    if not item then return end
    qswapPending[qswapEditingSlot] = { id = item.id, cn = item.cn }
    QSwap_BuildPicker(qswapEditingSlot)
end

-- 关闭面板并清理改键等待状态
function QSwap_Close()
    if Infinity_IsMenuOnStack('QSWAP_MANAGE') then
        Infinity_PopMenu('QSWAP_MANAGE')
    end
    if Infinity_IsMenuOnStack('QSWAP_PICKER') then
        Infinity_PopMenu('QSWAP_PICKER')
    end
    if Infinity_IsMenuOnStack('QSWAP_OVERLAY') then
        Infinity_PopMenu('QSWAP_OVERLAY')
    end
    qswapBindingKey = false    -- 防止改快捷键到一半时取消卡在等待状态
    qswapOpen = false
end

-- 开关UI
function QSwap_Toggle()
    if qswapOpen then
        QSwap_Close()
    else
        QSwap_EnsureFontDetected()
        if QSwap_DebugFont and qswapDebugFontMsg then
            Infinity_DisplayString(qswapDebugFontMsg)
            qswapDebugFontMsg = nil
        end
        qswapPending = {}
        QSwap_DetectPlayer1Slot()
        QSwap_AutoMarkFast()   -- 打开面板时顺手给当前在队成员补一次入队标记
        qswapEditingSlot = (qswapPlayer1Slot == 0) and 1 or 0
        QSwap_BuildPicker(qswapEditingSlot)
        qswapLastCombatCheck = Infinity_GetClockTicks and Infinity_GetClockTicks() or 0
        qswapOpen = true
        Infinity_PushMenu('QSWAP_OVERLAY')
        Infinity_PushMenu('QSWAP_PICKER')
    end
end

-- 点击“确认”：按“先离队送回安全区 -> Wait(1) -> 拉新队友入队”顺序向游戏队列下达脚本动作
function QSwap_Confirm()
    -- 兜底校验：战斗中静默拦截“确认”，同时立即刷新面板提示
    if QSwap_IsInCombat() then
        qswapInCombat        = true
        qswapPickerList      = {}
        qswapPickerSel       = 0
        qswapLastCombatCheck = Infinity_GetClockTicks and Infinity_GetClockTicks() or 0
        return
    end

    local numChars = Infinity_GetNumCharacters()
    local p1Slot   = QSwap_DetectPlayer1Slot()
    local p1Sprite = EEex_Sprite_GetInPortrait(p1Slot)

    -- 第一步：处理所有需要离开当前位置的原队友（置为 "__EMPTY__" 或被替换为新队友的已有成员）
    for i = 5, 0, -1 do
        if i ~= p1Slot and qswapPending[i] ~= nil and i < numChars then
            local kickSprite = EEex_Sprite_GetInPortrait(i)
            if kickSprite then
                if qswapDropInventory then
                    EEex_Action_QueueResponseStringOnAIBase('DropInventory()', kickSprite)
                end
                --EEex_Action_QueueResponseStringOnAIBase('SetLeavePartyDialogFile()', kickSprite)           --LeaveParty()已包含
                --EEex_Action_QueueResponseStringOnAIBase('SetGlobal("KickedOut","LOCALS",1)', kickSprite)   --同关小黑屋假离队，不设KickedOut = 1
                EEex_Action_QueueResponseStringOnAIBase('LeaveParty()', kickSprite)
                EEex_Action_QueueResponseStringOnAIBase('MoveGlobal("' .. QSwap_SafeArea .. '",Myself,' .. QSwap_SafePoint .. ')', kickSprite)
            end
        end
    end

    -- 第二步：用 EEex_Target("QSWx") 直接按对象 ID 拉人，彻底绕过重名脚本名，用MoveGlobalObject("Aerie", Player1)会因为有多个Aerie而抓错人。在 LZQXHW 内直接入队，非 LZQXHW 走对话入队。
    local incoming = {}
    for i = 0, 5 do
        if i ~= p1Slot and type(qswapPending[i]) == "table" then
            table.insert(incoming, qswapPending[i])
        end
    end

    if #incoming > 0 and p1Sprite then
        EEex_Action_QueueResponseStringOnAIBase('Wait(1)', p1Sprite)  -- 等离队动作完成腾出队伍名额
        for idx, p in ipairs(incoming) do
            local targetSprite = EEex_GameObject_Get(p.id)
            if targetSprite then
                local key = "QSW" .. tostring(idx)
                -- 在真正执行前再次实时检测所在地图是否为 LZQXHW.ARE
                local useDirect = QSwap_DirectJoin and QSwap_IsInSafeArea(targetSprite)
                p1Sprite:setStoredScriptingTarget(key, targetSprite)
                EEex_Action_QueueResponseStringOnAIBase('MoveGlobalObject(EEex_Target("' .. key .. '"),Player1)', p1Sprite)
                EEex_Action_QueueResponseStringOnAIBase('ActionOverride(EEex_Target("' .. key .. '"),JumpToObject(Myself))', p1Sprite)
				--EEex_Action_QueueResponseStringOnAIBase('SmallWait(2)', p1Sprite)
                if useDirect then
                    EEex_Action_QueueResponseStringOnAIBase('ActionOverride(EEex_Target("' .. key .. '"),JoinParty())', p1Sprite)
                else
                    EEex_Action_QueueResponseStringOnAIBase('ActionOverride(EEex_Target("' .. key .. '"),StartDialogueNoSet(Player1))', p1Sprite)
                end
            end
        end
    end

    QSwap_Close()
end

-- ==========================================
-- 快捷键读取、保存与监听
-- ==========================================

-- 从 Baldur.lua（INI）读取用户之前保存的快捷键；没有记录则回退到默认 QSwap_HotkeyName
local function QSwap_InitHotkey()
    if not EEex_Key_GetFromName then return end
    local ok, savedCode = pcall(Infinity_GetINIValue, "QSwap", "HotkeyCode")
    local numCode = ok and tonumber(savedCode) or nil
    if numCode and numCode > 0 then
        qswapHotkeyCode = numCode
        local okN, savedName = pcall(Infinity_GetINIString, "QSwap", "HotkeyName", "")
        if okN and type(savedName) == "string" and savedName ~= "" then
            qswapHotkeyName = savedName
        else
            qswapHotkeyName = (EEex_Key_GetName and EEex_Key_GetName(numCode)) or tostring(numCode)
        end
    else
        qswapHotkeyCode = EEex_Key_GetFromName(QSwap_HotkeyName)
        qswapHotkeyName = string.upper(QSwap_HotkeyName)
    end
end

-- 注册全局按键监听（仅在游戏主世界界面 worldScreen 生效）
if EEex_Key_AddPressedListener and EEex_Key_GetFromName then
    QSwap_InitHotkey()
    local qswapEscKey = (SDL_Keycode and SDL_Keycode.SDLK_ESCAPE) or 27

    EEex_Key_AddPressedListener(function(key)
        if worldScreen ~= e:GetActiveEngine() then return end

        -- 1. 改快捷键：ESC 取消，忽略纯修饰键，其余按键保存为新快捷键
        if qswapBindingKey then
            if key == qswapEscKey then
                qswapBindingKey = false
                return true
            end

            local keyName = (EEex_Key_GetName and EEex_Key_GetName(key)) or ""
            local lowerName = string.lower(keyName)
			-- 忽略单独按下的 Shift / Ctrl / Alt / Win / CapsLock
            if keyName == ""
               or string.find(lowerName, "shift", 1, true)
               or string.find(lowerName, "ctrl", 1, true)
               or string.find(lowerName, "alt", 1, true)
               or string.find(lowerName, "gui", 1, true)
               or string.find(lowerName, "caps", 1, true)
            then
                return true
            end

            qswapHotkeyCode = key
            qswapHotkeyName = keyName
            pcall(Infinity_SetINIValue, "QSwap", "HotkeyCode", tostring(key))
            pcall(Infinity_SetINIValue, "QSwap", "HotkeyName", keyName)
            qswapBindingKey = false
            Infinity_DisplayString("快速重组队伍模式: 快捷键已更换为 " .. keyName)
            return true
        end

        -- 2. 面板打开时按 ESC 一键全关
        if qswapOpen and key == qswapEscKey then
            QSwap_Close()    -- 吞掉这次 ESC，避免顺手弹出游戏系统设置菜单
            return true
        end

        -- 3. 按下快捷键开关面板，排除过场动画、对话界面、作弊控制台
        if qswapHotkeyCode and key == qswapHotkeyCode then
            local inCut = Infinity_GetInCutsceneMode()
            if inCut == 1 or inCut == true then return end
            if Infinity_IsMenuOnStack("WORLD_DIALOG") or Infinity_IsMenuOnStack("cheatConsole") then
                return
            end
            QSwap_Toggle()
            return true
        end
    end)
end

-- ==========================================
-- 队友入队自动打标（Actionbar 监听）
-- ==========================================

-- 清理全局生物表中其他同名旧角色的标记（保留当前在队的最新成员）
local function QSwap_UnmarkSameNameDuplicates(keepID, targetName)
    if not targetName or targetName == "" then return end
    local game = QSwap_GetGame()
    if not game or not game.m_lstGlobalCreatures then return end

    -- 先记录当前所有在队成员 ID，确保不会误清在队成员
    local inPartyIDs = {}
    local count = Infinity_GetNumCharacters()
    for i = 0, count - 1 do
        local pid = EEex_Sprite_GetInPortraitID(i)
        if pid and pid > 0 then
            inPartyIDs[pid] = true
        end
    end

    local node = game.m_lstGlobalCreatures.m_pNodeHead
    while node do
        local sid = node.data
        if type(sid) == "number" and sid > 0 and sid ~= keepID and not inPartyIDs[sid] then
            local sprite = EEex_GameObject_Get(sid)
            if sprite and sprite:isSprite(true) and sprite:getLocalInt("QSWAP_MARKED") == 1 then
                local name = sprite:getName() or ""
                if name == targetName then
                    sprite:setLocalInt("QSWAP_MARKED", 0)
                    if sprite:getLocalInt("QSWAP_HIDDEN") == 1 then
                        sprite:setLocalInt("QSWAP_HIDDEN", 0)
                    end
                end
            end
        end
        node = node.pNext
    end
end

-- Actionbar监听打标，DPLAYER2.BCS关闭AI不起作用，BALDUR.BCS对话加入一瞬间暂停开除打不上标。
function QSwap_AutoMarkFast()
    local game = QSwap_GetGame()
    if not game then return end

    local count = game.m_nCharacters
    if not count or count <= 1 then return end

    for i = 1, count - 1 do
        local sid = game.m_characters:get(i)
        if sid and sid > 0 then
            local sprite = EEex_GameObject_Get(sid)
            if sprite and sprite:isSprite(true) and sprite:getLocalInt("QSWAP_MARKED") ~= 1 then
                sprite:setLocalInt("QSWAP_MARKED", 1)
				QSwap_UnmarkSameNameDuplicates(sid, sprite:getName())
            end
        end
    end
end

if EEex_Actionbar_AddListener then
    EEex_Actionbar_AddListener(function()
        QSwap_AutoMarkFast()
    end)
end
