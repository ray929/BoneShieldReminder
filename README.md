# BoneShieldReminder

A lightweight Blood Death Knight reminder addon for retail (mainline) 12.1.
It watches your **Bone Shield** and tells you the moment you need to refresh it.

## Features

- One-shot voice + flashing **"Bone Shield!"** text (3 seconds) the moment either of these happens:
  - your 25s internal countdown expires (Bone Shield lasts a fixed 30s, so the last 5 seconds are the danger window);
  - the **Ossuary** buff (only present at 5+ Bone Shield stacks) drops off.
- Casting any Bone Shield generator (Marrowrend, Death's Caress, Gorefiend's Grasp, Dancing Rune Weapon) instantly clears the alert and restarts the countdown.
- Pure 12.1 design: aura stack/duration data is secret in combat, so the addon **never reads aura values**. Existence is tracked entirely through the Blizzard Cooldown Manager (CDM) — the aura icons Blizzard renders itself.
- **Requirement:** drag **Bone Shield** and **Ossuary** into the Cooldown Manager (Esc → Edit Mode → Cooldown Manager). If either is missing, a persistent yellow notice on screen reminds you until configured. Run `/bsr` to check tracking status of each entry.
- Only Blood Death Knights get the logic; other classes/specs stay completely idle.
- `/bsr sichuan` switches to **Sichuan dialect** voice (`voice-sichuan.mp3`) separately from the text language.

## Commands

- `/bsr` — status and help
- `/bsr test` — preview the alert (text + voice)
- `/bsr sound on|off` — voice reminder on/off
- `/bsr text on|off` — flashing text on/off
- `/bsr lang auto|cn|en` — alert/voice language
- `/bsr sichuan` — toggle Sichuan dialect voice (overrides language voice)
- `/bsr enable on|off` — master toggle


---

# 骨盾提醒

一个轻量的鲜血死亡骑士提醒插件（正式服 12.1）。
它全程盯着你的**骨盾**，在需要补盾的那一瞬间告诉你。

## 功能

- 以下任一情况发生的瞬间，语音 + 闪烁大字**"补骨盾"**显示 3 秒（单次提醒）：
  - 内部 25 秒倒计时到点（骨盾固定持续 30 秒，最后 5 秒是危险窗口）；
  - **埋骨之所**增益消失（它只在骨盾 ≥5 层时存在）。
- 施放任意产生骨盾的技能（骨髓打击、死亡之攫、腐烂之握、符文武器幻舞）时，提醒立即消失并重新开始 25 秒倒计时。
- 纯 12.1 设计：战斗中光环层数/时间都是保密值，插件**从不读取光环数值**。存在性判断完全依赖暴雪冷却管理器（CDM）——即暴雪自己渲染的光环图标。
- **前提条件**：请把**骨盾**和**埋骨之所**拖入冷却管理器（Esc → 编辑模式 → 冷却管理器）。任一缺失时，屏幕上会常驻黄色提示文字，直到配置完成。可用 `/bsr` 分别查看两个条目的监控状态。
- 只有鲜血死亡骑士才启用提醒逻辑，其他职业/专精完全静默。
- `/bsr sichuan` 可切换**四川话**语音，独立于文字语言设置。

## 命令

- `/bsr` 或 `/骨盾` — 状态与帮助
- `/bsr test` — 预览提醒效果（文字 + 语音）
- `/bsr sound on|off` — 语音提醒开关
- `/bsr text on|off` — 闪烁文字开关
- `/bsr lang auto|cn|en` — 提醒/语音语言
- `/bsr sichuan` — 切换四川话语音（覆盖当前语言版本）
- `/bsr enable on|off` — 总开关
