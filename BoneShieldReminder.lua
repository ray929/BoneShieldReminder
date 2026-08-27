-- BoneShieldReminder 骨盾提醒
-- 鲜血死亡骑士（Blood DK）骨盾监控提醒插件（正式服 12.x）
--
-- 触发逻辑（事件驱动，非持续判断）：
--   1. 骨盾获得时启动 25 秒倒计时，25 秒到点时语音+文字 3 秒提醒一次；
--   2. 骨匣（Ossuary，骨盾 >= 5 层增益）消失时语音+文字 3 秒提醒一次；
--   3. 施放任意会产生/刷新骨盾的技能时，立即隐藏文字；
--   4. 骨盾彻底消失时停止一切提醒；平时无固定提醒。
--
-- 12.x 环境限制应对：
--   * 自身 buff 存在性用 C_UnitAuras.GetPlayerAuraBySpellID 判断；
--   * 不可读时兜底暴雪冷却管理器（CDM）光环图标的 IsActive()，再兜底 IsShown+alpha；
--   * 骨盾固定 30 秒，插件用 25 秒倒计时覆盖最危险的最后 5 秒窗口，不依赖真实 expirationTime。

local ADDON_NAME = ...
local VERSION = '1.0.1'

---------------------------------------------------------------- 常量
local BONE_SHIELD = 195181   -- 骨盾
local OSSUARY     = 219786   -- 骨匣（骨盾 >= 5 层时身上的增益 buff）
local WARN_AFTER  = 25       -- 骨盾存在 25 秒时提醒（覆盖最后 5 秒）
local TEXT_DURATION = 3      -- 文字显示时长

-- 会产生/刷新骨盾的技能
local REFRESH_IDS = {
    [195182] = true,  -- 骨髓打击 Marrowrend
    [195292] = true,  -- 死亡之攫 Death's Caress
    [108199] = true,  -- 腐烂之握 Gorefiend's Grasp
    [49028]  = true,  -- 符文武器幻舞 Dancing Rune Weapon
    [439843] = true,  -- 12.x 可能加骨盾层数的变体
}

local VIEWERS = { 'BuffIconCooldownViewer', 'BuffBarCooldownViewer' }

---------------------------------------------------------------- 本地化
local LOCALE = GetLocale()
local L = {}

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
        L.help = '/bsr test 预览；/bsr sound on|off 语音；/bsr text on|off 文字；'
            .. '/bsr lang auto|cn|en 语言；/bsr enable on|off 总开关'
        L.bloodYes, L.bloodNo = '鲜血死亡骑士', '非鲜血死亡骑士（插件待机）'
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
        L.help = '/bsr test preview; /bsr sound on|off voice; /bsr text on|off text; '
            .. '/bsr lang auto|cn|en language; /bsr enable on|off master toggle'
        L.bloodYes, L.bloodNo = 'Blood Death Knight', 'not Blood DK (addon idle)'
    end
end

---------------------------------------------------------------- 设置
local DB
local DEFAULTS = {
    enabled = true,
    sound   = true,
    text    = true,
    lang    = 'auto',
}

---------------------------------------------------------------- 工具
local GPA = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID

local function IsSecret(v)
    local ok, res = pcall(function() return issecretvalue and issecretvalue(v) end)
    return ok and res or false
end

---------------------------------------------------------------- 职业门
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
    return spec == 1
end

---------------------------------------------------------------- CDM 光环图标兜底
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

local function CdmUp(list, want)
    PruneList(list, want)
    if #list == 0 then return nil end
    for i = 1, #list do
        if FrameActive(list[i]) then return true end
    end
    return false
end

---------------------------------------------------------------- 光环查询
local function AuraPresent(spellID)
    if not GPA then return nil end
    local ok, aura = pcall(GPA, spellID)
    if ok and aura then return true end
    return false
end

local function BoneShieldUp()
    local p = AuraPresent(BONE_SHIELD)
    if p == true then return true end
    local c = CdmUp(bsFrames, BONE_SHIELD)
    if c ~= nil then return c end
    return p
end

local function OssuaryUp()
    local p = AuraPresent(OSSUARY)
    if p == true then return true end
    local c = CdmUp(ossFrames, OSSUARY)
    if c ~= nil then return c end
    return p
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

local function PositionAlert()
    local h = UIParent:GetHeight() or 768
    alertFrame:ClearAllPoints()
    alertFrame:SetPoint('CENTER', UIParent, 'TOP', 0, -h / 3)
end

local function alertOnUpdate()
    alertText:SetAlpha(0.35 + 0.65 * math.abs(math.sin(GetTime() * math.pi * 2)))
end

local function PlayVoice()
    if not DB or not DB.sound then return end
    local path = ('Interface\\AddOns\\%s\\Sounds\\voice-%s.mp3')
        :format(ADDON_NAME, L.soundLang)
    pcall(PlaySoundFile, path, 'Master')
end

local function HideText()
    alertFrame:Hide()
    alertFrame:SetScript('OnUpdate', nil)
end

local function ShowText()
    if not DB.text then return end
    PositionAlert()
    alertText:SetText(L.alertText)
    alertFrame:SetScript('OnUpdate', alertOnUpdate)
    alertFrame:Show()
    C_Timer.After(TEXT_DURATION, function()
        if alertFrame:IsShown() then HideText() end
    end)
end

---------------------------------------------------------------- 状态机
local state = {
    bsUp = false,      -- 骨盾当前是否存在
    ossUp = false,     -- 骨匣当前是否存在
    timerEnd = 0,      -- 25 秒倒计时结束时间
    alerted = false,   -- 当前窗口是否已经触发过提醒
}

local ticker

local function StartTicker()
    if not ticker then ticker = C_Timer.NewTicker(0.5, Tick) end
end

local function StopTicker()
    if ticker then ticker:Cancel() ticker = nil end
end

local function TriggerAlert(reason)
    if state.alerted then return end
    state.alerted = true
    ShowText()
    PlayVoice()
end

local function ResetWindow()
    state.timerEnd = GetTime() + WARN_AFTER
    state.alerted = false
    StartTicker()
end

local function ClearWindow()
    state.bsUp = false
    state.ossUp = false
    state.timerEnd = 0
    state.alerted = false
    HideText()
    StopTicker()
end

-- 检测骨盾/骨匣存在性变化，在变化瞬间做触发或重置
local function UpdateAuraState()
    local bsUp = BoneShieldUp()
    local ossUp = OssuaryUp()

    if bsUp ~= nil then
        if bsUp and not state.bsUp then
            state.bsUp = true
            ResetWindow()
        elseif not bsUp and state.bsUp then
            ClearWindow()
        end
    end

    if ossUp ~= nil then
        if ossUp and not state.ossUp then
            state.ossUp = true
        elseif not ossUp and state.ossUp then
            state.ossUp = false
            -- 骨匣消失且骨盾仍在：触发提醒
            if state.bsUp then TriggerAlert('ossuary') end
        end
    end
end

function Tick()
    if not DB or not DB.enabled or not IsBlood() then return end
    if state.bsUp and state.timerEnd > 0 and GetTime() >= state.timerEnd then
        TriggerAlert('timer')
    end
end

---------------------------------------------------------------- 事件
local evt = CreateFrame('Frame')

local function RegisterEvents()
    evt:RegisterEvent('PLAYER_ENTERING_WORLD')
    evt:RegisterEvent('PLAYER_SPECIALIZATION_CHANGED')
    evt:RegisterUnitEvent('UNIT_SPELLCAST_SUCCEEDED', 'player')
    evt:RegisterUnitEvent('UNIT_AURA', 'player')
end

evt:RegisterEvent('ADDON_LOADED')
evt:SetScript('OnEvent', function(_, event, arg1, _, spellID)
    if event == 'ADDON_LOADED' then
        if arg1 ~= ADDON_NAME then return end
        BoneShieldReminderDB = BoneShieldReminderDB or {}
        for k, v in pairs(DEFAULTS) do
            if BoneShieldReminderDB[k] == nil then BoneShieldReminderDB[k] = v end
        end
        DB = BoneShieldReminderDB
        ApplyLang()

        -- 非死亡骑士职业：插件完全不启用，不注册任何事件
        local ok, _, cls = pcall(UnitClass, 'player')
        if ok and cls ~= 'DEATHKNIGHT' then return end

        RegisterEvents()
        return
    end

    if not DB then return end

    if event == 'PLAYER_ENTERING_WORLD' then
        ScanCdmFrames()
        local bsUp = BoneShieldUp()
        local ossUp = OssuaryUp()
        if bsUp then
            state.bsUp = true
            state.ossUp = (ossUp == true)
            ResetWindow()
        end
        return
    end

    if event == 'PLAYER_SPECIALIZATION_CHANGED' then
        if arg1 and arg1 ~= 'player' then return end
        ClearWindow()
        ScanCdmFrames()
        return
    end

    if event == 'UNIT_SPELLCAST_SUCCEEDED' then
        if IsSecret(spellID) then return end
        if REFRESH_IDS[spellID] and IsBlood() then
            HideText()                -- 立即隐藏文字
            state.alerted = false     -- 允许下一次危险窗口再次提醒
            if state.bsUp then
                ResetWindow()         -- 骨盾仍在则重置 25 秒倒计时
            end
        end
        return
    end

    if event == 'UNIT_AURA' then
        UpdateAuraState()
        return
    end
end)

---------------------------------------------------------------- 慢速兜底扫描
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
    if state.bsUp and state.timerEnd > 0 then
        print(('  timer: %.1fs left'):format(math.max(state.timerEnd - GetTime(), 0)))
    else
        print('  timer: idle')
    end
    print('  ' .. L.help)
end

local function Test()
    ShowText()
    PlayVoice()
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
        DB.sound = true; print(L.tag, L.sound .. ': ' .. L.on)
    elseif msg == 'sound off' or msg == '语音关' then
        DB.sound = false; print(L.tag, L.sound .. ': ' .. L.off)
    elseif msg == 'text on' or msg == '文字开' then
        DB.text = true; print(L.tag, L.text .. ': ' .. L.on)
    elseif msg == 'text off' or msg == '文字关' then
        DB.text = false; HideText(); print(L.tag, L.text .. ': ' .. L.off)
    elseif msg == 'lang auto' or msg == 'lang cn' or msg == 'lang en' then
        DB.lang = msg:match('(%a+)%s*$')
        ApplyLang()
        print(L.tag, L.langName .. ': ' .. LangName())
    elseif msg == 'enable on' or msg == '启用' then
        DB.enabled = true; print(L.tag, L.enabled .. ': ' .. L.on)
    elseif msg == 'enable off' or msg == '禁用' then
        DB.enabled = false; ClearWindow(); print(L.tag, L.enabled .. ': ' .. L.off)
    else
        print(L.tag, L.help)
    end
end
