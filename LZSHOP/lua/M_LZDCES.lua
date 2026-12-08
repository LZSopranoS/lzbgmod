
-- =============================================================================
-- M_LZDCES.lua (开发/测试环境 BG2EE 2.6.6.0 + EEex 1.3.1)
-- 核心功能：
--   将“转职（Dual-Class）”改为像“兼职”一样无封印期
--   1. 转职后 1 级时立刻激活第一职业的所有法术、技能、THAC0、豁免与乡野传奇
--   2. 保留第一职业的全部宗派（Kit）被动加成与特技（CLAB），且升到超越原等级时不出现双倍奖励
--   3. 保留原职业旧武器熟练度与新职业新加熟练度（Original class，Active class取最大值），APR 同步生效
--   4. 保留法师/牧师施法按钮与右键配置快捷法术栏时的法术切换按钮
-- =============================================================================
(function()

	-- -------------------------------------------------------------------------
	-- 工具函数：在内存区间 [startAddr, endAddr] 内逐字节滑窗搜索目标特征码
	-- -------------------------------------------------------------------------
	local function findPattern(startAddr, endAddr, pattern)
		for addr = startAddr, endAddr do
			local ok = true
			for i = 1, #pattern do
				if EEex_ReadU8(addr + i - 1) ~= pattern[i] then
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
	-- 第 1 步：通过 EEex 符号表定位基准地址，反推出本次启动的 ImageBase（对抗 ASLR）
	-- -------------------------------------------------------------------------
	local ofTypeAddr = EEex_Label("CAIObjectType::OfType")
	if not ofTypeAddr then
		EEex_Error("M_LZDCES: 无法获取 CAIObjectType::OfType 地址")
		return
	end

	-- 在 CAIObjectType::OfType (0x14011e2e0) 前方定位 FUN_14011e070 中的封印比较指令
	local pattern1 = {
		0x44, 0x3B, 0xF0,                   -- cmp r14d, eax       (比较新职业等级与原职业等级)
		0x0F, 0x86, 0x3B, 0x01, 0x00, 0x00, -- jbe LAB_default     (若新<=原，跳转返回 0 封印)
		0xBB, 0x01, 0x00, 0x00, 0x00,       -- mov ebx, 1          (否则返回 1 激活)
	}
	local match1 = findPattern(ofTypeAddr - 0x220, ofTypeAddr - 0x100, pattern1)
	if not match1 then
		EEex_Error("M_LZDCES: 核心特征码 #1 未匹配（请确认版本为 BG2EE 2.6.6.0）")
		return
	end

	-- match1 对应静态地址 0x14011e12d（相对模块基址 RVA 为 0x11e12d）
	local imageBase = match1 - 0x11e12d

	-- -------------------------------------------------------------------------
	-- 第 2 步：定义全部 7 处静态字节补丁（均携带完整上下文特征码以确保安全）
	-- -------------------------------------------------------------------------
	local bytePatches = {
		-- [补丁 1] 总开关 FUN_14011e070 (HasActiveClass, 0x14011e130)
		-- 作用：将 6 字节 jbe 条件跳转抹为 NOP，使全引擎 127 处调用一律判定原职业已激活
		--       （涵盖：奥术/神术、游侠潜行/宿敌、盗贼按钮/技能/背刺、牧师超度、HP体质、豁免、乡野传奇等）
		{
			name = "Patch1_HasActiveClass (0x14011e130)",
			rva = 0x11e12d,
			expected = pattern1,
			offset = 3,
			bytes = { 0x90, 0x90, 0x90, 0x90, 0x90, 0x90 },  -- 6x NOP 跳过原职业封印比较
		},

		-- [补丁 2] 转职结算 FUN_1402ac250 (0x1402ac3b6)
		-- 作用：将 CALL FUN_14036a370 抹为 5 个 NOP，阻止引擎在转职瞬间摘除原职业的宗派 CLAB 效果与特技
		{
			name = "Patch2_KeepKitCLAB (0x1402ac3b6)",
			rva = 0x2ac3ad,
			expected = {
				0x89, 0x44, 0x24, 0x66,             -- mov dword ptr [rsp+local_c82], eax
				0x66, 0x89, 0x44, 0x24, 0x6A,       -- mov word ptr [rsp+local_c7e], ax
				0xE8, 0xB5, 0xDF, 0x0B, 0x00,       -- call FUN_14036a370 (摘除 CLAB)
				0x85, 0xF6,                         -- test esi, esi
				0x75, 0x10,                         -- jnz LAB_1402ac3cf
			},
			offset = 9,
			bytes = { 0x90, 0x90, 0x90, 0x90, 0x90 },
		},

		-- [补丁 3] 升级解封结算 FUN_1402b68f0 (0x1402b693b)
		-- 作用：把原版“若刚解封(0x9cc!=0)则重新发放原职业1~N级CLAB”的 jz 改为无条件 jmp + NOP
		--       因为补丁 2 已经保留了 CLAB，此处必须跳过，防止以后升到超越原等级时发出双倍宗派技能
		{
			name = "Patch3_PreventDoubleCLABOnLevelUp (0x1402b693b)",
			rva = 0x2b6934,
			expected = {
				0x83, 0xBB, 0xCC, 0x09, 0x00, 0x00, 0x00, -- cmp dword ptr [rbx+0x9cc], 0
				0x0F, 0x84, 0x92, 0x00, 0x00, 0x00,       -- jz LAB_1402b69d3
			},
			offset = 7,
			bytes = { 0xE9, 0x93, 0x00, 0x00, 0x00, 0x90 },  -- jmp 跳过升级解封时的二次 CLAB 发放
		},

		-- [补丁 4] 动作栏左键点施法按钮 FUN_1402633f0 (0x1402641e9)
		-- 作用：法/牧状态从 0x67(单施法列表) 改为 0x71(带左右法术/神术切换按钮的施法栏)
		{
			name = "Patch4_ActionbarDualSpellToggle (0x1402641e9)",
			rva = 0x2641e8,
			expected = {
				0xBA, 0x67, 0x00, 0x00, 0x00,       -- mov edx, 0x67
				0x3B, 0xD8,                         -- cmp ebx, eax
				0xB9, 0x71, 0x00, 0x00, 0x00,       -- mov ecx, 0x71
				0x0F, 0x47, 0xD1,                   -- cmova edx, ecx
			},
			offset = 1,
			bytes = { 0x71 },  -- 0x67 -> 0x71：点施法按钮直接开启法/牧切换按钮
		},

		-- [补丁 5] 动作栏右键配置快捷法术槽 FUN_140264b30 (0x1402652a8)
		-- 作用：法/牧状态从 0x66 改为 0x72，确保右键配置快捷施法同样支持切换按钮
		{
			name = "Patch5_QuickSpellDualToggle (0x1402652a8)",
			rva = 0x2652a7,
			expected = {
				0xBA, 0x66, 0x00, 0x00, 0x00,       -- mov edx, 0x66
				0x3B, 0xD8,                         -- cmp ebx, eax
				0xB9, 0x72, 0x00, 0x00, 0x00,       -- mov ecx, 0x72
				0x0F, 0x47, 0xD1,                   -- cmova edx, ecx
			},
			offset = 1,
			bytes = { 0x72 },  -- 0x66 -> 0x72：右键配置快捷法术槽同样开启法/牧切换按钮
		},

		-- [补丁 6] 转职武器熟练度合并清理 FUN_1403b7d80 (0x1403b7ef1)
		-- 作用：配合下方 JIT Hook 使用。将 AND R14D, -8 (0xF8) 改为 AND R14D, 0 (0x00)
		--       让 Opcode 233 更新阶段先由低 3 位写入 max(旧星数, 新星数)，随后末尾的 FUN_1403b3810
		--       会再把原职业星数写回第 3~5 位，确保存档格式与原版解封完全一致 (Active class, Original class)
		{
			name = "Patch6_ProfClearTempHighBits (0x1403b7ef1)",
			rva = 0x3b7eea,
			expected = {
				0x89, 0x7C, 0x24, 0x20,             -- mov dword ptr [rsp+local_48], edi
				0x41, 0x83, 0xE6, 0xF8,             -- and r14d, 0xfffffff8
				0xBA, 0xE9, 0x00, 0x00, 0x00,       -- mov edx, 0xe9
				0x44, 0x0B, 0xF1,                   -- or r14d, ecx
			},
			offset = 7,
			bytes = { 0x00 },  -- 将 AND R14D, -8 改为 AND R14D, 0，先由低 3 位写入合并后的最大值
		},

		-- [补丁 7] 转职武器熟练度新建效果重载 FUN_1403b7d80 (0x1403b7f6f)
		-- 作用：将新建 0xe9 效果后的短跳转 EB 17 抹为 2 个 NOP，使其落入 FUN_1403ab390 立即重载属性，
		--       防止紧接着的 FUN_1403b3810 读到未刷新的旧派生属性而把新建的星数覆盖清零
		{
			name = "Patch7_ProfReloadStatsAfterNewEffect (0x1403b7f6f)",
			rva = 0x3b7f69,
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
	-- 第 3 步：定位 JIT Hook 点 (FUN_1403b7d80 @ 0x1403b7e99: CALL FUN_1401519b0)
	-- -------------------------------------------------------------------------
	local hookPattern = {
		0x49, 0x0F, 0x44, 0xCC,             -- cmovz rcx, r12
		0x48, 0x03, 0xCE,                   -- add rcx, rsi
		0xE8, 0x12, 0x9B, 0xD9, 0xFF,       -- call FUN_1401519b0 (读取完整 32 位熟练度字)
		0x8B, 0xD8,                         -- mov ebx, eax
	}
	local hookBaseGuess = imageBase + 0x3b7e92
	local hookMatch = findPattern(hookBaseGuess - 0x20, hookBaseGuess + 0x20, hookPattern)
	if not hookMatch then
		EEex_Error("M_LZDCES: JIT Hook 特征码未匹配 -> ProfMerge_Hook")
		return
	end
	local profHookCallAddr = hookMatch + 7

	-- -------------------------------------------------------------------------
	-- 第 4 步：全量预校验所有静态补丁位置（任何一处不匹配则立刻中止，绝不写入半截）
	-- -------------------------------------------------------------------------
	local resolved = {}
	for _, p in ipairs(bytePatches) do
		local baseGuess = imageBase + p.rva
		local matchAddr = findPattern(baseGuess - 0x20, baseGuess + 0x20, p.expected)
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
	-- 第 5 步：全部校验通过，解除代码段写保护并统一打入字节补丁与 JIT Hook
	-- -------------------------------------------------------------------------
	EEex_DisableCodeProtection()

	for _, r in ipairs(resolved) do
		for i = 1, #r.bytes do
			EEex_WriteU8(r.patchAddr + i - 1, r.bytes[i])
		end
		print("[M_LZDCES] 已应用 " .. r.name .. " @ " .. tostring(r.patchAddr))
	end

	-- 在 CALL FUN_1401519b0 返回之后插入汇编逻辑：
	--   此时 EAX 第 3~5 位是新职业刚点的星数，EBP 是原职业的旧星数
	--   取 max(原职业星数 EBP, 新职业星数 ECX) 放进 EAX 的第 3~5 位，
	--   随后原代码 sar ebx,3; and ebx,7 就会把最大值读进 EBX 并写入低 3 位 (Active class)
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
	print("[M_LZDCES] 转职安逸无封印规则补丁加载完成")

end)()
