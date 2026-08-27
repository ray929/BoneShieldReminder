-- BoneShieldReminder 骨盾提醒
-- 鲜血死亡骑士（Blood DK）骨盾监控提醒插件（正式服 12.x）
--
-- 功能：骨盾层数低于 5 层、或骨盾剩余时间不足 5 秒时，在屏幕水平居中、
--       距顶端约 1/3 处闪烁大字"补骨盾"（英文客户端 "Bone Shield!"），
--       并播放对应语言的语音提醒。
--
-- 12.x 环境限制的应对（参考 KiraUI-Plugin_BoneShield 与 ActionbarEnhanced/AutoCDM）：
--   * 光环的数值（剩余时间 / 层数）在受限内容中是 secret 值，插件不可读；
--   * 自身 buff 的"存在性"仍可判断：C_UnitAuras.GetPlayerAuraBySpellID
--     返回光环表即存在（字段可能为 secret）；存在性不可用时，兜底读取暴雪
--     冷却管理器（CDM）光环图标的 IsActive()（暴雪特权代码消费 secret 数据
--     后落盘的明文布尔），再兜底图标 IsShown + alpha；
--   * 剩余时间用自制时钟：施放任一会刷新骨盾的技能 → expire = now + 30s，
--     进入最后 5 秒（即 25 秒定时器到期）开始提醒；能读到真实
--     expirationTime 时（野外等非受限环境）以真实值为准，自动兼容
--     天赋或调参对时长的改动。
--
-- 提醒触发条件（满足任一即触发）：
--   1. 自制时钟进入最后 5 秒（25 秒定时器到期）；
--   2. 骨盾层数可读且 < 5；
--   3. "骨匣"（Ossuary，骨盾 >= 5 层时玩家身上的增益，219786）消失
--      —— 层数不可读的受限环境中，这是判断"低于 5 层"的方式。
--
-- 撤销提醒：施放刷新技能（重置时钟）/ 骨盾完全消失（删除时钟）/ 条件解除。

local ADDON_NAME = ...
local VERSION = '1.0.0'

---------------------------------------------------------------- 常量
local BONE_SHIELD = 195181   -- 骨盾
local OSSUARY     = 219786  -- 骨匣（骨盾 >= 5 层时身上的增益 buff）
local OSSUARY_AT  = 5       -- 骨匣要求的层数（暴雪数值，非设置项）
local BS_DURATION = 30      -- 骨盾固定持续 30 秒
local WARN_TIME   = 5       -- 剩余时间提醒阈值（秒）

-- 会刷新骨盾的技能（获得一层即重置整个 buff 时长）
local REFRESH_IDS = {
    [195182] = true,  -- 骨髓打击 Marrowrend
    [195292] = true,  -- 死亡之攫 Death's Caress
    [108199] = true,  -- 腐烂之握 Gorefiend's Grasp
    [49028]  = true,  -- 符文武器幻舞 Dancing Rune Weapon
    [439843] = true,  -- 12.x 会加骨盾层数的变体技能
}

-- 暴雪 CDM 光环查看器（光环图标宿主）
local VIEWERS = { 'BuffIconCooldownViewer', 'BuffBarCooldownViewer' }

---------------------------------------------------------------- 本地化
local LOCALE = GetLocale()
local L = {}

-- 根据设置（auto / cn / en）填充提示文字、语音文件名与聊天输出
local function ApplyLang()
    local lang = DB and DB.lang or 'auto'
    local zh
    if lang == 'cn' then zh = true
    elseif lang == 'en' then zh = false
    else zh = (LOCALE:sub(1, 2) == 'zh') end

    if zh then
        L.soundLang = 'cn'
        L.alertText = '补骨盾'
        L.tag = '|cff71d5ff[骨盾提醒]|r'
        L.on, L.off = '开', '关'
        L.enabled = '插件'
        L.sound = '语音'
        L.text = '文字'
        L.langName = '语言'
        L.langAuto, L.langCn, L.langEn = '跟随客户端', '中文', '英语'
        L.help = '/bsr test 预览提醒；/bsr sound on|off 语音；/bsr text on|off 文字；'
            .. ' /bsr lang auto|cn|en 语言；/bsr enable on|off 总开关'
        L.clockRunning = function(rem) return ('时钟：剩余 %.1f 秒'):format(rem) end
        L.clockIdle = '时钟：未运行'
        L.bloodYes, L.bloodNo = '鲜血死亡骑士', '非鲜血死亡骑士（插件待机）'
        L.stacksSrc = function(low)
            if low == nil then return '层数来源：不可读（未触发层数提醒）' end
            return ('层数%s 5 层'):format(low and '低于' or '不低于')
        end
    else
        L.soundLang = 'en'
        L.alertText = 'Bone Shield!'
        L.tag = '|cff71d5ff[BoneShieldReminder]|r'
        L.on, L.off = 'on', 'off'
        L.enabled = 'addon'
        L.sound = 'voice'
        L.text = 'text'
        L.langName = 'language'
        L.langAuto, L.langCn, L.langEn = 'auto (client)', 'Chinese', 'English'
        L.help = '/bsr test preview the alert; /bsr sound on|off voice; /bsr text on|off text;'
            .. ' /bsr lang auto|cn|en language; /bsr enable on|off master toggle'
        L.clockRunning = function(rem) return ('clock: %.1fs left'):format(rem) end
        L.clockIdle = 'clock: not running'
        L.bloodYes, L.bloodNo = 'Blood Death Knight', 'not Blood DK (addon idle)'
        L.stacksSrc = function(low)
            if low == nil then return 'stack source: unreadable (no stack warning)' end
            return ('stacks %s 5'):format(low and 'below' or 'at or above')
        end
    end
end

---------------------------------------------------------------- 设置
local DB
local DEFAULTS = {
    enabled = true,   -- 总开关
    sound   = true,   -- 语音提醒
    text    = true,   -- 闪烁文字
    lang    = 'auto', -- auto / cn / en
}

---------------------------------------------------------------- 工具
local GPA = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID

-- secret 值不可比较/运算，必须先检测再使用
local function IsSecret(v)
    local ok, res = pcall(function() return issecretvalue and issecretvalue(v) end)
    return ok and res or false
end

---------------------------------------------------------------- 职业门
-- 专精门在运行时求值：职业缓存一次；专精实时查询，结果为 secret 时保守放行
local isDK
local function IsBlood()
    if isDK == nil then
        local ok, _, cls = pcall(UnitClass, 'player')
        if not ok or IsSecret(cls) then isDK = true return true end
        isDK = (cls == 'DEATHKNIGHT')
    end
    if not isDK then return false end
    local spec
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
        local ok, v = pcall(C_SpecializationInfo.GetSpecialization)
        if ok then spec = v end
    elseif GetSpecialization then
        local ok, v = pcall(GetSpecialization)
        if ok then spec = v end
    end
    if spec == nil or IsSecret(spec) then return true end
    return spec == 1   -- 鲜血
end

---------------------------------------------------------------- CDM 光环图标兜底
-- 通过 CDM 冷却条目匹配法术：条目的每个身份字段都试一遍
-- （buff 条目用 linkedSpellID 指向所跟踪的光环，另有 override 与 linked 列表）
local function CooldownMatches(cooldownID, want)
    if not cooldownID or IsSecret(cooldownID) then return false end
    local get = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo
    if not get then return false end
    local ok, info = pcall(get, cooldownID)
    if not ok or not info then return false end
    local function eq(v) return not IsSecret(v) and v == want end
    if eq(info.spellID) or eq(info.linkedSpellID)
        or eq(info.overrideSpellID) or eq(info.overrideTooltipSpellID) then
        return true
    end
    local linked = info.linkedSpellIDs
    if type(linked) == 'table' then
        for i = 1, #linked do
            if eq(linked[i]) then return true end
        end
    end
    return false
end

local function FrameIsSpell(f, want)
    if not f or not f.GetCooldownID then return false end
    local ok, id = pcall(f.GetCooldownID, f)
    if ok and id then return CooldownMatches(id, want) end
    return false
end

-- 图标激活判断：IsActive() 优先（暴雪自己 ShouldBeShown 消费的字段落盘结果，
-- 是明文布尔，不受"图标在 inactive 时仍显示"等 CDM 设置干扰）；
-- 兜底 IsShown + alpha（部分 UI 会把不用的池化帧挪屏幕外置零透明而非 Hide）
local function FrameActive(f)
    if f.IsActive then
        local ok, a = pcall(f.IsActive, f)
        if ok and a ~= nil and not IsSecret(a) and type(a) == 'boolean' then
            return a
        end
    end
    local ok, shown = pcall(f.IsShown, f)
    if not ok or not shown then return false end
    local okA, alpha = pcall(f.GetAlpha, f)
    if okA and type(alpha) == 'number' and alpha < 0.05 then return false end
    return true
end

-- 每个法术的 CDM item frame 持久列表。用 GetChildren 而非 GetItemFrames：
-- 光环消失时 item 被 Hide，不再出现在 GetItemFrames 里——而消失正是要读的时刻。
-- 池化帧复用后可能改带别的法术，每次读取前先重新校验身份，失效即剔除。
local bsFrames, ossFrames = {}, {}

local function MergeFrames(list, found)
    for i = 1, #found do
        local f, dup = found[i], false
        for j = 1, #list do if list[j] == f then dup = true break end end
        if not dup then list[#list + 1] = f end
    end
end

local function ScanCdmFrames()
    local bsFound, ossFound = {}, {}
    for v = 1, #VIEWERS do
        local viewer = _G[VIEWERS[v]]
        if viewer and viewer.GetChildren then
            local ok, n = pcall(function() return select('#', viewer:GetChildren()) end)
            if ok and type(n) == 'number' then
                for i = 1, n do
                    local okC, f = pcall(function() return select(i, viewer:GetChildren()) end)
                    if okC and f and f.GetCooldownID then
                        if FrameIsSpell(f, BONE_SHIELD) then bsFound[#bsFound + 1] = f end
                        if FrameIsSpell(f, OSSUARY) then ossFound[#ossFound + 1] = f end
                    end
                end
            end
        end
    end
    MergeFrames(bsFrames, bsFound)
    MergeFrames(ossFrames, ossFound)
end

local function PruneList(list, want)
    for i = #list, 1, -1 do
        if not FrameIsSpell(list[i], want) then table.remove(list, i) end
    end
end

-- CDM 兜底查询：true=激活 / false=不激活 / nil=无可用图标（未知）
local function CdmUp(list, want)
    PruneList(list, want)
    if #list == 0 then return nil end
    for i = 1, #list do
        if FrameActive(list[i]) then return true end
    end
    return false
end

---------------------------------------------------------------- 光环查询
-- 光环存在性：GPA 返回光环表即存在（字段可能为 secret）
-- 返回 true / false / nil（API 不可用）
local function AuraPresent(spellID)
    if not GPA then return nil end
    local ok, aura = pcall(GPA, spellID)
    if ok and aura then return true end
    return false
end

-- 真实剩余时间（可读时），否则 nil
local function RealExpire()
    if not GPA then return nil end
    local ok, aura = pcall(GPA, BONE_SHIELD)
    if not ok or not aura then return nil end
    local exp = aura.expirationTime
    if IsSecret(exp) or type(exp) ~= 'number' or exp <= 0 then return nil end
    return exp
end

-- 可读层数，否则 nil
local function ReadStacks()
    if not GPA then return nil end
    local ok, aura = pcall(GPA, BONE_SHIELD)
    if not ok or not aura then return nil end
    local n = aura.applications
    if IsSecret(n) or type(n) ~= 'number' then return nil end
    return n
end

-- 骨盾是否在：GPA 优先；GPA 判不在时允许 CDM 图标证据推翻（受限环境兜底）
local function BoneShieldUp()
    local p = AuraPresent(BONE_SHIELD)
    if p == true then return true end
    local c = CdmUp(bsFrames, BONE_SHIELD)
    if c ~= nil then return c end
    return p   -- false 或 nil
end

-- 骨匣是否在（= 骨盾是否 >= 5 层）
local function OssuaryUp()
    local p = AuraPresent(OSSUARY)
    if p == true then return true end
    local c = CdmUp(ossFrames, OSSUARY)
    if c ~= nil then return c end
    return p
end

-- 层数是否低于 5：true / false / nil（无法判断）
local function StacksLow()
    local n = ReadStacks()
    if n then return n < OSSUARY_AT end
    local o = OssuaryUp()
    if o ~= nil then return not o end
    return nil
end

---------------------------------------------------------------- 提醒界面
local alertFrame = CreateFrame('Frame', 'BoneShieldReminderAlert', UIParent)
alertFrame:SetFrameStrata('DIALOG')
alertFrame:EnableMouse(false)
alertFrame:Hide()

local alertText = alertFrame:CreateFontString(nil, 'OVERLAY')
alertText:SetPoint('CENTER')
alertText:SetFont(STANDARD_TEXT_FONT or [[Fonts\FRIZQT__.TTF]], 64, 'THICKOUTLINE')
alertText:SetTextColor(1, 0.15, 0.15)

-- 位置：水平居中，距屏幕顶端 1/3（每次显示时重算，兼容分辨率/缩放变化）
local function PositionAlert()
    local h = UIParent:GetHeight() or 768
    alertFrame:ClearAllPoints()
    alertFrame:SetPoint('CENTER', UIParent, 'TOP', 0, -h / 3)
end

-- 闪烁：正弦透明度，约每秒 2 次
alertFrame:SetScript('OnUpdate', function()
    alertText:SetAlpha(0.35 + 0.65 * math.abs(math.sin(GetTime() * math.pi * 2)))
end)

local alertActive = false
local lastVoice = 0

local function PlayVoice()
    if not DB or not DB.sound then return end
    local path = ('Interface\\AddOns\\%s\\Sounds\\voice-%s.mp3')
        :format(ADDON_NAME, L.soundLang)
    pcall(PlaySoundFile, path, 'Master')
end

-- 提醒开关：进入时定位+文字+语音；退出时隐藏。语音单次触发并限频
local function SetAlert(on)
    if on and not alertActive then
        alertActive = true
        PositionAlert()
        alertText:SetText(L.alertText)
        if DB.text then alertFrame:Show() end
        local now = GetTime()
        if now - lastVoice >= 3 then
            lastVoice = now
            PlayVoice()
        end
    elseif not on and alertActive then
        alertActive = false
        alertFrame:Hide()
    end
end

---------------------------------------------------------------- 时钟与状态机
local expire = 0       -- GetTime() 基准的骨盾到期时刻；0 = 未运行
local downSince = 0    -- 骨盾持续"消失"计时（抗池化帧抖动）
local quietUntil = 0   -- 刷新技能后短暂静默（等光环/层数落定，避免闪烁抖动）
local testUntil = 0    -- /bsr test 预览截止时刻

-- 刷新：重置为 30 秒，并尝试下一帧用真实过期时间修正
local function ResetClock()
    expire = GetTime() + BS_DURATION
    downSince = 0
    C_Timer.After(0, function()
        local exp = RealExpire()
        if exp then expire = exp end
    end)
end

local function ClearClock()
    expire = 0
    downSince = 0
end

-- 核心 Tick（0.25s）：存在性、层数、时钟三件事都在这里裁决
local function Tick()
    if GetTime() < testUntil then SetAlert(true) return end
    if testUntil > 0 then testUntil = 0 SetAlert(false) end

    if not DB.enabled or not IsBlood() then
        SetAlert(false)
        return
    end

    local up = BoneShieldUp()

    if up == false then
        -- 骨盾消失（层数耗尽/被驱散/到期）：删除定时器，撤下提醒
        if downSince == 0 then downSince = GetTime() end
        if GetTime() - downSince >= 0.75 then
            ClearClock()
            SetAlert(false)
        end
        return
    end
    if up == nil and expire <= 0 then return end   -- 未知且时钟未跑：无事可做
    downSince = 0

    local rem = expire - GetTime()

    -- 时钟已耗尽但骨盾还在：存在未追踪的刷新来源。真实时长不可读时撤下
    -- 时钟（避免对已被刷新的骨盾误报），层数监控照常继续
    if expire > 0 and rem < -1 then
        local exp = RealExpire()
        if not exp then
            ClearClock()
            SetAlert(false)
            return
        end
        expire = exp
        rem = expire - GetTime()
    end

    local timeLow = expire > 0 and rem <= WARN_TIME
    local low = StacksLow()
    local quiet = GetTime() < quietUntil
    SetAlert((low == true or timeLow) and not quiet)
end

local ticker

local function SyncTicker()
    if not ticker then
        ticker = C_Timer.NewTicker(0.25, Tick)
    end
end

---------------------------------------------------------------- 事件
local evt = CreateFrame('Frame')
evt:RegisterEvent('ADDON_LOADED')
evt:RegisterEvent('PLAYER_ENTERING_WORLD')
evt:RegisterEvent('PLAYER_SPECIALIZATION_CHANGED')
evt:RegisterUnitEvent('UNIT_SPELLCAST_SUCCEEDED', 'player')
evt:RegisterUnitEvent('UNIT_AURA', 'player')

evt:SetScript('OnEvent', function(_, event, arg1, _, spellID)
    if event == 'ADDON_LOADED' then
        if arg1 ~= ADDON_NAME then return end
        BoneShieldReminderDB = BoneShieldReminderDB or {}
        for k, v in pairs(DEFAULTS) do
            if BoneShieldReminderDB[k] == nil then BoneShieldReminderDB[k] = v end
        end
        DB = BoneShieldReminderDB
        ApplyLang()
        SyncTicker()
        return
    end

    if not DB then return end

    if event == 'PLAYER_ENTERING_WORLD' then
        ScanCdmFrames()
        -- 登录时骨盾已在且可读：直接采纳真实时钟
        local exp = RealExpire()
        if exp then expire = exp end
        return
    end

    if event == 'PLAYER_SPECIALIZATION_CHANGED' then
        if arg1 and arg1 ~= 'player' then return end
        ClearClock()
        SetAlert(false)
        ScanCdmFrames()
        return
    end

    if event == 'UNIT_SPELLCAST_SUCCEEDED' then
        if IsSecret(spellID) then return end
        if REFRESH_IDS[spellID] and IsBlood() then
            ResetClock()
            SetAlert(false)          -- 刷新成功：先撤提醒，Tick 会按新状态重评
            quietUntil = GetTime() + 1
        end
        return
    end

    -- UNIT_AURA：能读到真实过期时间时校正时钟（受限环境中为 no-op）；
    -- 未追踪来源获得的骨盾也会在这里启用时钟
    if event == 'UNIT_AURA' then
        local exp = RealExpire()
        if exp then expire = exp end
        return
    end
end)

---------------------------------------------------------------- 慢速兜底扫描
-- CDM 会在规格切换/编辑/换区时把池化帧重新洗牌，5 秒重扫保证帧列表不过期
C_Timer.NewTicker(5, function()
    if DB and DB.enabled then ScanCdmFrames() end
end)

---------------------------------------------------------------- 命令
local function LangName()
    local lang = DB.lang or 'auto'
    if lang == 'cn' then return L.langCn end
    if lang == 'en' then return L.langEn end
    return L.langAuto
end

local function PrintStatus()
    print(L.tag, 'v' .. VERSION)
    print(('  %s: %s | %s: %s | %s: %s | %s: %s'):format(
        L.enabled, DB.enabled and L.on or L.off,
        L.sound, DB.sound and L.on or L.off,
        L.text, DB.text and L.on or L.off,
        L.langName, LangName()))
    print('  ' .. (IsBlood() and L.bloodYes or L.bloodNo))
    if expire > 0 then
        print('  ' .. L.clockRunning(math.max(expire - GetTime(), 0)))
    else
        print('  ' .. L.clockIdle)
    end
    print('  ' .. L.stacksSrc(DB.enabled and StacksLow() or nil))
    print('  ' .. L.help)
end

local function Test()
    testUntil = GetTime() + 3
    SetAlert(true)
end

SLASH_BONESHIELDREMINDER1 = '/bsr'
SLASH_BONESHIELDREMINDER2 = '/骨盾'
function SlashCmdList.BONESHIELDREMINDER(msg)
    if not DB then return end
    msg = (msg or ''):lower():gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')

    if msg == '' or msg == 'help' or msg == '状态' then
        PrintStatus()

    elseif msg == 'test' or msg == '测试' then
        Test()

    elseif msg == 'sound on' or msg == '语音开' then
        DB.sound = true
        print(L.tag, L.sound .. ': ' .. L.on)
    elseif msg == 'sound off' or msg == '语音关' then
        DB.sound = false
        print(L.tag, L.sound .. ': ' .. L.off)

    elseif msg == 'text on' or msg == '文字开' then
        DB.text = true
        print(L.tag, L.text .. ': ' .. L.on)
    elseif msg == 'text off' or msg == '文字关' then
        DB.text = false
        SetAlert(false)
        print(L.tag, L.text .. ': ' .. L.off)

    elseif msg == 'lang auto' or msg == 'lang cn' or msg == 'lang en' then
        DB.lang = msg:match('(%a+)%s*$')
        ApplyLang()
        print(L.tag, L.langName .. ': ' .. LangName())

    elseif msg == 'enable on' or msg == '启用' then
        DB.enabled = true
        print(L.tag, L.enabled .. ': ' .. L.on)
    elseif msg == 'enable off' or msg == '禁用' then
        DB.enabled = false
        SetAlert(false)
        ClearClock()
        print(L.tag, L.enabled .. ': ' .. L.off)

    else
        print(L.tag, L.help)
    end
end
