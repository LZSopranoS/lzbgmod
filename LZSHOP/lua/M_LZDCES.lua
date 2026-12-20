
-- =============================================================================
-- M_LZDCES.lua (开发/测试环境 BG2EE 2.6.6.0 + EEex 1.3.1，兼容 2.7.3.0)
-- 核心功能：
--   将“转职（Dual-Class）”改为像“兼职”一样无封印期
--   1. 转职后 1 级时立刻激活第一职业的所有法术、技能、THAC0、豁免与乡野传奇
--   2. 保留第一职业的全部宗派（Kit）被动加成与特技（CLAB），且升到超越原等级时不出现双倍奖励
--   3. 保留原职业旧武器熟练度与新职业新加熟练度（Original class，Active class取最大值），APR 同步生效
--   4. 保留法师/牧师施法按钮与右键配置快捷法术栏时的法术切换按钮
-- =============================================================================
(function()

	-- -------------------------------------------------------------------------
	-- 工具函数：在内存区间 [startAddr, endAddr] 内逐字节滑窗搜索目标特征码，支持通配符 (false) 的滑窗特征码搜索
	-- 说明：使用 false 作为通配符而非 nil，可避免 Lua 数组长度计算(#)被截断
	-- -------------------------------------------------------------------------
	local function findPattern(startAddr, endAddr, pattern)
		for addr = startAddr, endAddr do
			local ok = true
			for i = 1, #pattern do
				local b = pattern[i]
				if b ~= false and EEex_ReadU8(addr + i - 1) ~= b then
					ok = false
					break
				end
			end
			if ok then
				return addr
			end
		end
		return nil
	end

	-- -------------------------------------------------------------------------
	-- 第 1 步：定位核心锚点 #1 (HasActiveClass 封印判断) 并自动识别游戏版本
	-- -------------------------------------------------------------------------
	local ofTypeAddr = EEex_Label("CAIObjectType::OfType")
	if not ofTypeAddr then
		EEex_Error("M_LZDCES: 无法获取 CAIObjectType::OfType 地址")
		return
	end

	-- 在 CAIObjectType::OfType (0x14011e2e0) 前方定位 FUN_14011e070 中的封印比较指令（2.6.6.0）
	local pattern1 = {
		0x44, 0x3B, 0xF0,                   -- cmp r14d, eax       (比较新职业等级与原职业等级)
		0x0F, 0x86, 0x3B, 0x01, 0x00, 0x00, -- jbe LAB_default     (若新<=原，跳转返回 0 封印)
		0xBB, 0x01, 0x00, 0x00, 0x00,       -- mov ebx, 1          (否则返回 1 激活)
	}
	local match1 = findPattern(ofTypeAddr - 0x220, ofTypeAddr - 0x100, pattern1)
	if not match1 then
		EEex_Error("M_LZDCES: 核心特征码 #1 未匹配（不支持的客户端版本）")
		return
	end

	-- 用 Patch 4 (左键施法栏 0x67->0x71) 的位置区分 2.6.6.0 与 2.7.3.0
	local pattern4 = {
		0xBA, 0x67, 0x00, 0x00, 0x00,       -- mov edx, 0x67
		0x3B, 0xD8,                         -- cmp ebx, eax
		0xB9, 0x71, 0x00, 0x00, 0x00,       -- mov ecx, 0x71
		0x0F, 0x47, 0xD1,                   -- cmova edx, ecx
	}

	local rvaTable = nil
	local imageBase = nil
	local gameVersion = nil

	local base266 = match1 - 0x11e12d
	local base273 = match1 - 0x11e14d

	if findPattern(base266 + 0x2641e8 - 0x30, base266 + 0x2641e8 + 0x30, pattern4) then
		gameVersion = "2.6.6.0"
		imageBase = base266
		rvaTable = {
			p1 = 0x11e12d, p2 = 0x2ac3ad, p3 = 0x2b6934,
			p4 = 0x2641e8, p5 = 0x2652a7,
			p6 = 0x3b7eea, p7 = 0x3b7f69, hook = 0x3b7e92,
		}
	elseif findPattern(base273 + 0x264448 - 0x30, base273 + 0x264448 + 0x30, pattern4) then
		gameVersion = "2.7.3.0"
		imageBase = base273
		rvaTable = {
			p1 = 0x11e14d, p2 = 0x2aca2d, p3 = 0x2b6fb4,
			p4 = 0x264448, p5 = 0x265507,
			p6 = 0x3b852a, p7 = 0x3b85a9, hook = 0x3b84d2,
		}
	else
		EEex_Error("M_LZDCES: 无法识别游戏版本")
		return
	end

	print("[M_LZDCES] 检测到 BG2EE 版本: " .. gameVersion)

	-- -------------------------------------------------------------------------
	-- 第 2 步：定义全部 7 处静态字节补丁（E8 相对跳转偏移用 false 通配）
	-- -------------------------------------------------------------------------
	local bytePatches = {
		-- [补丁 1] 总开关 HasActiveClass：6x NOP 跳过 jbe，解除 127 处核心能力封印
		-- 作用：将 6 字节 jbe 条件跳转抹为 NOP，使全引擎 127 处调用一律判定原职业已激活
		-- 涵盖：奥术/神术、游侠潜行/宿敌、盗贼按钮/技能/背刺、牧师超度、HP体质、豁免、乡野传奇等
		{
			name = "Patch1_HasActiveClass",
			rva = rvaTable.p1,
			expected = pattern1,
			offset = 3,
			bytes = { 0x90, 0x90, 0x90, 0x90, 0x90, 0x90 },  -- 6x NOP 跳过原职业封印比较
		},

		-- [补丁 2] 转职结算 5x NOP 跳过摘除原职业宗派 CLAB 的 CALL
		{
			name = "Patch2_KeepKitCLAB",
			rva = rvaTable.p2,
			expected = {
				0x89, 0x44, 0x24, 0x66,             -- mov dword ptr [rsp+local_c82], eax
				0x66, 0x89, 0x44, 0x24, 0x6A,       -- mov word ptr [rsp+local_c7e], ax
				0xE8, false, false, false, false,   -- call FUN_14036a370 / FUN_14036a9b0 (摘除 CLAB)
				0x85, 0xF6,                         -- test esi, esi
				0x75, 0x10,                         -- jnz LAB_1402ac3cf
			},
			offset = 9,
			bytes = { 0x90, 0x90, 0x90, 0x90, 0x90 },
		},

		-- [补丁 3] 升级解封结算 把原版“若刚解封(0x9cc!=0)则重新发放原职业1~N级CLAB”的 jz 改为无条件 jmp + NOP
		-- 因为补丁 2 已经保留了 CLAB，此处必须跳过，防止以后升到超越原等级时发出双倍宗派技能
		{
			name = "Patch3_PreventDoubleCLABOnLevelUp",
			rva = rvaTable.p3,
			expected = {
				0x83, 0xBB, 0xCC, 0x09, 0x00, 0x00, 0x00, -- cmp dword ptr [rbx+0x9cc], 0
				0x0F, 0x84, 0x92, 0x00, 0x00, 0x00,       -- jz LAB_1402b69d3
			},
			offset = 7,
			bytes = { 0xE9, 0x93, 0x00, 0x00, 0x00, 0x90 },  -- jmp 跳过升级解封时的二次 CLAB 发放
		},

		-- [补丁 4] 动作栏左键点施法按钮 法/牧状态从 0x67(单施法列表) 改为 0x71(带左右法术/神术切换按钮的施法栏)
		{
			name = "Patch4_ActionbarDualSpellToggle",
			rva = rvaTable.p4,
			expected = pattern4,
			offset = 1,
			bytes = { 0x71 },  -- 0x67 -> 0x71：点施法按钮直接开启法/牧切换按钮
		},

		-- [补丁 5] 动作栏右键配置快捷法术槽 法/牧状态从 0x66 改为 0x72，确保右键配置快捷施法同样支持切换按钮
		{
			name = "Patch5_QuickSpellDualToggle",
			rva = rvaTable.p5,
			expected = {
				0xBA, 0x66, 0x00, 0x00, 0x00,       -- mov edx, 0x66
				0x3B, 0xD8,                         -- cmp ebx, eax
				0xB9, 0x72, 0x00, 0x00, 0x00,       -- mov ecx, 0x72
				0x0F, 0x47, 0xD1,                   -- cmova edx, ecx
			},
			offset = 1,
			bytes = { 0x72 },  -- 0x66 -> 0x72：右键配置快捷法术槽同样开启法/牧切换按钮
		},

		-- [补丁 6] 转职武器熟练度合并清理（2.6.6.0） FUN_1403b7d80 (0x1403b7ef1)
		-- 作用：配合下方 JIT Hook 使用。将 AND R14D, -8 (0xF8) 改为 AND R14D, 0 (0x00)
		-- 让 Opcode 233 更新阶段先由低 3 位写入 max(旧星数, 新星数)，随后末尾的 FUN_1403b3810
		-- 会再把原职业星数写回第 3~5 位，确保存档格式与原版解封完全一致 (Active class, Original class)
		{
			name = "Patch6_ProfClearTempHighBits",
			rva = rvaTable.p6,
			expected = {
				0x89, 0x7C, 0x24, 0x20,             -- mov dword ptr [rsp+local_48], edi
				0x41, 0x83, 0xE6, 0xF8,             -- and r14d, 0xfffffff8
				0xBA, 0xE9, 0x00, 0x00, 0x00,       -- mov edx, 0xe9
				0x44, 0x0B, 0xF1,                   -- or r14d, ecx
			},
			offset = 7,
			bytes = { 0x00 },  -- 将 AND R14D, -8 改为 AND R14D, 0，先由低 3 位写入合并后的最大值
		},

		-- [补丁 7] 转职武器熟练度新建效果重载
		-- 作用：将新建 0xe9 效果后的短跳转 EB 17 抹为 2 个 NOP，确保刷新派生属性后再保留高 3 位
		{
			name = "Patch7_ProfReloadStatsAfterNewEffect",
			rva = rvaTable.p7,
			expected = {
				0xFF, 0x90, 0xE8, 0x00, 0x00, 0x00, -- call qword ptr [rax+0xe8]
				0xEB, 0x17,                         -- jmp LAB_1403b7f88
				0xBA, 0x01, 0x00, 0x00, 0x00,       -- mov edx, 1
			},
			offset = 6,
			bytes = { 0x90, 0x90 },  -- 2x NOP 防止新建 0xe9 效果时跳过属性重载导致后续覆盖
		},
	}

	-- -------------------------------------------------------------------------
	-- 第 3 步：定位 JIT Hook 点 (CALL FUN_1401519b0 / FUN_140151bc0)
	-- -------------------------------------------------------------------------
	local hookPattern = {
		0x49, 0x0F, 0x44, 0xCC,                 -- cmovz rcx, r12
		0x48, 0x03, 0xCE,                       -- add rcx, rsi
		0xE8, false, false, false, false,       -- call 获取32位武器熟练度字
		0x8B, 0xD8,                             -- mov ebx, eax
	}
	local hookBaseGuess = imageBase + rvaTable.hook
	local hookMatch = findPattern(hookBaseGuess - 0x40, hookBaseGuess + 0x40, hookPattern)
	if not hookMatch then
		EEex_Error("M_LZDCES: JIT Hook 特征码未匹配 -> ProfMerge_Hook")
		return
	end
	local profHookCallAddr = hookMatch + 7

	-- -------------------------------------------------------------------------
	-- 第 4 步：全量预校验所有静态补丁位置（任何一处不匹配则立刻中止）
	-- -------------------------------------------------------------------------
	local resolved = {}
	for _, p in ipairs(bytePatches) do
		local baseGuess = imageBase + p.rva
		local matchAddr = findPattern(baseGuess - 0x40, baseGuess + 0x40, p.expected)
		if not matchAddr then
			EEex_Error("M_LZDCES: 特征码校验失败 -> " .. p.name)
			return
		end
		table.insert(resolved, {
			name = p.name,
			patchAddr = matchAddr + p.offset,
			bytes = p.bytes,
		})
	end

	-- -------------------------------------------------------------------------
	-- 第 5 步：全部校验通过，统一解除保护并写入补丁与 JIT Hook
	-- -------------------------------------------------------------------------
	EEex_DisableCodeProtection()

	for _, r in ipairs(resolved) do
		for i = 1, #r.bytes do
			EEex_WriteU8(r.patchAddr + i - 1, r.bytes[i])
		end
		print("[M_LZDCES] 已应用 " .. r.name .. " @ " .. tostring(r.patchAddr))
	end

	-- 合并新旧武器熟练度：max(原职业星数 EBP, 新职业星数 ECX) 写入第 3~5 位以便读入 Active class，
	-- 并由原函数末尾保留的 FUN_1403b3810/FUN_1403b3e50 把原职业星数写回 Original 位
	EEex_HookAfterCallWithLabels(profHookCallAddr, {
		{"hook_integrity_watchdog_ignore_registers", {
			EEex_HookIntegrityWatchdogRegister.RAX,
			EEex_HookIntegrityWatchdogRegister.RCX,
		}}},
		{[[
			mov ecx, eax          ; 拷贝返回值
			shr ecx, 3            ; 提取第 3~5 位（新职业星数）
			and ecx, 7            ; 掩码保留 0~7
			cmp ecx, ebp          ; 比较 新星数(ECX) 与 原星数(EBP)
			jge done              ; 如果 新 >= 原，直接放行
			mov ecx, ebp          ; 否则用原职业星数覆盖 EAX 的第 3~5 位
			shl ecx, 3
			and eax, 0xffffffc7   ; 清空第 3~5 位 (bit 3~5)
			or eax, ecx           ; 写入 max 星数
			done:
		]]}
	)
	print("[M_LZDCES] 已安装 ProfMerge JIT Hook @ " .. tostring(profHookCallAddr))

	EEex_EnableCodeProtection()
	print("[M_LZDCES] 转职安逸无封印规则补丁加载完成 (" .. gameVersion .. ")")

end)()
