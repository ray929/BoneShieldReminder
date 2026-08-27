# BoneShieldReminder

A lightweight Blood Death Knight reminder addon for retail (mainline) 12.x.
It watches your **Bone Shield** and tells you the moment you need to refresh it.

## Features

- Big flashing **"Bone Shield!"** warning in the upper third of the screen when Bone Shield is below 5 stacks or has less than 5 seconds left.
- Voice reminder at the same moment (English or Chinese, follows your client language by default).
- Built for 12.x restrictions: Bone Shield always lasts 30s, so the addon runs its own countdown reset by every Bone Shield generator (Marrowrend, Death's Caress, Gorefiend's Grasp, Dancing Rune Weapon); aura values are never required to be readable.
- Stack tracking without reading stack counts: the **Ossuary** buff only exists while Bone Shield is at 5+ stacks, so its presence/absence answers the question even inside restricted content. Your own buff's existence is checked directly, with the Blizzard Cooldown Manager aura icon (isActive) as a fallback.
- Alert automatically clears when you refresh Bone Shield, and the timer is deleted when the buff drops entirely.

## Commands

- `/bsr` — status and help
- `/bsr test` — preview the alert (text + voice)
- `/bsr sound on|off` — voice reminder on/off
- `/bsr text on|off` — flashing text on/off
- `/bsr lang auto|cn|en` — alert/voice language
- `/bsr enable on|off` — master toggle

## Compatibility

Retail (mainline) 12.1+; only activates on Blood Death Knights.

## Credits

Author: ray929. The 12.x aura-restriction approach follows the proven techniques used by KiraUI-Plugin and ActionbarEnhanced.

## Note

For the low-stack warning to work inside Mythic+ (where aura values are hidden), add **Ossuary** to a Cooldown Manager buff bar — the addon reads whether that icon is active.

---

# 骨盾提醒

一个轻量的鲜血死亡骑士提醒插件（正式服 12.x）。
它全程盯着你的**骨盾**，在需要补盾的那一瞬间告诉你。

## 功能

- 骨盾低于 5 层、或剩余时间不足 5 秒时，屏幕上方约 1/3 处闪烁大字**"补骨盾"**。
- 同一时刻播放语音提醒（中文或英语，默认跟随客户端语言）。
- 针对 12.x 限制设计：骨盾固定持续 30 秒，插件用自己的倒计时——每次施放会刷新骨盾的技能（骨髓打击、死亡之攫、腐烂之握、符文武器幻舞）都会重置它，完全不依赖光环数值可读。
- 不读层数也能判断层数：**骨匣**增益只在骨盾 ≥5 层时存在，看它在不在就知道是否低于 5 层，受限的副本内容中同样有效。自身 buff 的存在性直接查询，并可用暴雪冷却管理器的光环图标（isActive）兜底。
- 刷新骨盾后提醒自动消失；骨盾彻底消失时定时器随之删除。

## 命令

- `/bsr` 或 `/骨盾` — 状态与帮助
- `/bsr test` — 预览提醒效果（文字 + 语音）
- `/bsr sound on|off` — 语音提醒开关
- `/bsr text on|off` — 闪烁文字开关
- `/bsr lang auto|cn|en` — 提醒/语音语言
- `/bsr enable on|off` — 总开关

## 兼容性

正式服（mainline）12.1+；仅对鲜血死亡骑士生效。

## 致谢

作者：ray929。12.x 光环限制的应对方案参考了 KiraUI-Plugin 与 ActionbarEnhanced 的成熟做法。

## 说明

若希望低层数提醒在史诗钥石（光环数值被隐藏）中生效，请把**骨匣**添加到冷却管理器的增益栏——插件通过该图标是否激活来判断层数。
