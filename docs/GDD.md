# LMZY — Game Design Document

**Status:** Vision doc. Sections 1-3 drafted (Path 1). Sections 4-8 pending.
**Scope target:** 6-month v1 ship.
**Setting:** Mythic-timeless Chinese folkloric village (桃花源 pastoral register). Era-agnostic architecture (timber + tile + courtyards). Tone: warm, idyllic, dreamlike. Folklore is ambient — 灶神, 土地公, 山神 exist in passing as occasional cameos and seasonal beats, not full xianxia/wuxia. **Guard against generic chinoiserie:** lean into specific Chinese architectural vocabulary (影壁, 月洞门, 飞檐, 窗花, 楹联) and the 24 节气 (solar terms) calendar rhythm rather than just four seasons.
**Mechanical DNA:** Inherits from 浪漫庄园 (2008 Chinese MMO) — manor-centric, public 评价 score, reputation-gated NPCs, 师徒 master-pupil, 建筑设计桌 player-designed buildings. **v1 trims the 9 skill trees down to 2: 种植 (planting) + 开采 (mining).** v1 also defers: animals (养殖), cooking (烹饪), 摇钱树 + 收集册. Light crafting (制造) is in. Building construction is in. Explicitly *not* Stardew-style NPC-affection-and-hearts.
**This doc is vision-only.** Current build state lives in the wiki, not here. If a section conflicts with what's in code, the doc is the source of truth for *direction*; the wiki is the source of truth for *current reality*.

---

## 1. Vision

**LMZY is a small manor-decoration game set in a Chinese village.** You inherit your grandmother's 庄园 — a fallen manor estate at the edge of the village — and slowly rebuild it across years of in-game time. You farm, mine, craft, and design custom buildings on the 建筑设计桌. You arrange furniture, plant ornamental gardens, choose between two named theme palettes (农家 rustic farmhouse / 文人 literati garden), and compose a manor that is unmistakably *yours*. Your manor's 评价 — a public three-axis score (装饰 / 种植 / 建筑) — is the visible measure of that work.

The deeper you go, the more the village notices. The village 师傅 watches you for a probationary period before formalizing the 弟子 bond. Specialists who once treated you with formal distance (花匠, 木匠, 矿工, 货郎) open quest chains that unlock new design assets and theme variations. The 邮差 begins bringing personal letters instead of village notices. Trust accrues over weeks of in-game time — addresses shift from 您 to 你, shops extend credit, dialogue registers move from transactional to familiar.

The game has no sleep, no end-of-day tally screen, no win condition, no penalty for absence. The world runs whether you are playing or not. A good day is one where your radishes grew, the postman left a letter on the gate, your 评价 ticked up by one, and you placed a single new lantern by the eastern gate.

In multiplayer (post-v1), your manor becomes visible to other players — they visit, rate, and rank it. Different players develop distinctly different styles, and the village becomes a portfolio of human creativity. **MP is the natural payoff of v1, not a separate feature graft** — the DIY effort that is private craft in v1 becomes public face in v2.

The pitch in one sentence: **a small Chinese-village manor-decoration game where farming and mining feed creative expression, the village rates your work, and the world runs at its own pace.**

Mechanically, LMZY borrows from **浪漫庄园 (2008 Chinese MMO)** — which made the manor itself the centerpiece of the game and built scoring + visiting around it — and discards Stardew-style NPC-affection-and-hearts in favor of 评价, reputation, and 师徒. v1 is deliberately small: 2 skill trees, 2 themes, ~80 decoration assets, no animals/cooking/festivals/marriage. Breadth comes in post-v1 content patches; v1 ships the spine.

---

## 2. Pillars

Three pillars, in priority order: **P1 is the primary pillar; P2 and P3 exist in service of it.** Anything not serving a pillar gets cut.

### P1. Manor as designed object — the spine

This is **the primary pillar**. P2 (village reputation) and P3 (always-on world) exist to feed P1 — they supply DIY materials, asset unlocks, audience, and texture. The end-state the player is reaching for is *a manor that is unmistakably theirs*. The game is a **DIY sim** with farming + village systems as the supply chain.

Five sub-mechanics carry it:

- **建筑设计桌 (Building Design Desk).** Custom-design buildings on your manor — placement, footprint, walkability, interior layout. **v1 ships 2 theme palettes: 农家 (rustic farmhouse) and 文人 (literati garden).** ~40 assets per theme. 农家 is the default starting palette; 文人 unlocks at a 评价 + 声望 threshold. Aesthetic and functional choices are the player's, not preset templates. **Placement is tile-grid, 90° rotation** (inherits from 浪漫庄园; finer-grain placement deferred to v2+).

- **DIY as creative expression.** Decoration is not endgame furniture — it is the central craft. The player accumulates an asset library (furniture, plants, lanterns, signage, paving, water features, decorative animals) through farming, crafting, quests, and shopping. Each new asset is an unlock for the design canvas. **Asset variety is content-critical** — a thin asset library kills the pillar. **v1 target: ~80 distinct decoration assets, floor 50, stretch 100.** Each must be readable as a distinct aesthetic choice. Theme palettes are *named* and recognizable (a literati garden looks unmistakably different from a rustic farmhouse). Post-v1 content patches grow the library.

- **庄园评价 (Manor Rating).** A public **three-axis** score for v1 (the 浪漫庄园 original used four; v1 cuts 养殖 since animals are deferred post-v1):
  - **装饰** — decoration (furniture density, layout quality, theme coherence). **Weighted heaviest** — this is the DIY axis.
  - **种植** — planting (cultivated tiles, crop variety, ornamental gardens)
  - **建筑** — buildings (count, tier, custom-design quality)
  Volume *and* coherence both count — you can't game it by spamming furniture. **Theme coherence is a multiplier**: a courtyard that reads as one aesthetic identity scores higher than a flea-market mash-up. (Post-v1: 养殖 axis re-added when animals ship.)

- **Expansion gates.** New land plots, new building types, new theme palettes, new design assets unlock as 评价 + 声望 cross thresholds. The manor grows with your work, not your wallet.

- **Audience — the SP→MP arc, baked into the pillar.** This is what makes the DIY effort feel meaningful:
  - **v1 (SP):** Villagers visit your manor on schedule. 师傅 walks the courtyard and comments. Specialists drop by for quest deliveries and notice changes ("you replaced the well? cleaner now"). The village is the audience.
  - **v2 (MP):** Other players visit. Photo mode + manor showcase gallery. Public 评价 leaderboard. Style-tag rankings (best-rustic, best-pavilion, best-courtyard). Different players develop distinctly different aesthetic identities, and the server's villages become a portfolio of human creativity.

**MP is the natural payoff of P1, not a separate feature graft.** Private craft becomes public face. This is the architectural reason MP stays in the long-term roadmap even though v1 ships SP.

Long-term pull: *"I want my manor to be a 5-star place that 师傅 nods at, that visiting players screenshot, that becomes a recognizable style on the leaderboard."*

Without 评价 + DIY + audience, there is no game. This is the spine.

### P2. Reputation-gated village (not NPC affection)

NPCs are **role-coded specialists with reputation gates**, not friends with heart-meters. There are no gift preferences, no birthday tables, no heart-event cutscenes. The social mechanic is your **standing in the village's economy and the villagers' regard**, expressed through three layers.

**Tonal framing — the village is cool-on-arrival, warming over real weeks of in-game time.** This is a deliberate choice. Villagers are polite but distant on day one; trust accrues through presence and demonstrated work. Tangible expressions of this arc:

- Address shifts from formal **您** to informal **你** as you earn standing
- Shops require up-front cash until reputation earns credit lines
- Dialogue rotates from functional/transactional (early) to personal/familiar (late)
- Villagers begin sharing personal news, asking your opinion, inviting you in only after multiple quest chains
- The first time a villager addresses you by 名 instead of role title is *a moment*, not a baseline

The arrival is not warm; the eventual warmth is earned. This complements the mechanical reputation gating with an emotional progression arc.

The three layers:

- **师徒 (Master-Pupil) — 1 mentor NPC, deep arc.**
  The village 师傅 watches you for a **probationary period** (a few opening quest interactions) before formalizing the 弟子 bond. Once the bond is formal, he teaches the tools (the 工具培训员 onboarding pattern from 浪漫庄园 — one tutorial quest per tool, in your own manor), gives ongoing quests, shows up at your manor on key days, and has personal lore that surfaces over months. Formal 出师 graduation eventually. This is the deepest social relationship in v1, and the only one that goes from formality to genuine warmth.
- **Specialists — 6–8 reputation-gated quest-givers.**
  花匠 (gardener), 木匠 (carpenter), 渔夫 (fisher), 矿工 (miner), 邮差 (postman), 酿酒师 (brewer), 货郎 (peddler). Each opens a multi-quest chain at a 声望 threshold. You earn their work, not their affection. They become useful, not friends.
- **Village head (里正 / 乡老) — title gate.**
  Gates village titles (working spec: 里民 → 乡贤 → 庄主, TBD). Each title unlocks land expansion, building types, and small mechanical perks. Equivalent to 浪漫庄园's 爵位 system but in Chinese-rural register, not European nobility.

You are not collecting hearts. You are earning regard. The villager who runs the dry-goods stall doesn't fall in love with you — she eventually trusts you enough to extend credit, and that's a different and arguably more interesting beat.

**This is the deepest divergence from Stardew, and a deliberate one.** Stardew's social pillar is 12 marriageable NPCs with heart-events; LMZY's social pillar is **师徒 + 评价 + reputation**. Different game, different feel, and the entire reason to build LMZY instead of cloning Stardew.

### P3. Always-on, ambient world

No bedtime. No end-of-day modal. No "ready up." The world clock runs whether you're online or offline.

- Day = **12 real minutes**. Season = **7 in-game days** = **84 real minutes**. Year = **4 seasons** ≈ **5.6 real hours**.
- Drop in for 10 minutes between meetings, or 3 hours on a Sunday — the day, season, and village rhythm accommodate.
- Time is **texture, not pressure**. The clock makes the world breathe; it doesn't punish.
- The day boundary fires automatically at in-game 06:00. Crops grow, mail arrives, gold settles into your account silently. You may notice it through a pulsing mailbox icon and a passive "yesterday on the farm" journal page; you will never be interrupted by a modal.

This is the pillar that defines the *feel*. Everything else inherits from it.

---

## 3. Core loop

The atomic unit is the **in-game day** (12 real minutes). The macro unit is the **season** (7 days = 84 real minutes). The cycle is the **year** (~5.6 real hours).

### Within a day

The player joins (or has been continuously playing) and the rhythm is:

1. **Mailbox check** — yesterday's letter: a quest hint, an NPC note, a system update, a seed catalog.
2. **Farm walk** — yesterday's watered crops are one stage closer or fully ready. Harvest what's mature.
3. **Shipping bin** — drop crops in. Gold credits at next rollover, *not* immediately. (This is the "tomorrow" anticipation engine.)
4. **Day's farm work** — dig holes in new tiles, plant seeds, water everything, feed animals, repair tools.
5. **Energy depletes** — slow-bleed pool, see §3.3.
6. **Secondary activity** — village visit (talk to villagers on schedule, browse shops while open), mines, chopping, light crafting at the workbench, manor decoration / DIY work.
7. **Continue, eat to refill, or log off** — the world ticks forward regardless. Player has no obligation to end the day.

### Day boundary (in-game 06:00)

Server-side `onDayRollover()` fires automatically, with or without the player online:

1. Crops on watered tiles advance one stage
2. Shipping bin contents tally → gold credit to player
3. Mail generates (letter-of-the-day, NPC events, quest unlocks, system messages)
4. Daily quest cooldowns reset (in-game day count, *not* 24 real hours)
5. Energy tops up by a fixed amount (partial, not full — see pacing)
6. **Manor 评价 recalculates** across all four axes (装饰 / 种植 / 养殖 / 建筑); rep + title check for unlocks
7. Season / year tick if applicable
8. NPC schedules and shop hours refresh for the new day
9. Weather rolls for the new day

**No modal. No fade. No interrupt.** The transition is observable only through ambient surfaces:
- Mailbox icon pulses in HUD
- Live earnings ticker: "Today: +47g, +12 XP"
- Journal "Yesterday on the manor" page (passive, opt-in to read)
- Toast notifications for level-ups, crop-ready, mail-arrived

### Pacing wall

Without sleep, the player would grind 24/7. The wall comes from two layers:

**v1 — P1 (ships now): Energy as slow-bleed pool**
- Real-time regen, low rate (~3 per in-game hour outdoors, faster in the manor)
- Cap grows with farming level
- No full daily refill — rollover only adds a partial top-up
- Raw produce (radish, potato, etc.) is the only fast-fill — no cooking system in v1
- Pacing wall: *"I ran out of energy, I need to eat or take a break."*

**v2 — P2 (layered in over 6 months): Time-gated content**
- Shop closes at in-game 20:00
- Villagers retire to homes and become unavailable for quests/dialogue after 21:00
- Mines lock at night (or get harder / yield less, TBD)
- Mailbox empty until 06:00
- Pacing wall: *"It's 2am in-game, the village is asleep, nothing useful is open — log off, come back tomorrow."*

P1 and P2 coexist gracefully. **P1 ships in v1** because it requires no NPC schedule investment. **P2 layers in** as the social pillar (§5, TBD) gets hardened.

### Offline behavior

Time runs offline. A player who logs back in 2 real hours later sees ~10 in-game days have passed:
- Crops watered before logoff continued growing (1 stage per rollover)
- Crops without water **paused until next watering — no withering, no death**
- Mature crops sit unharvested indefinitely with no quality loss
- Shipping bin tallied each rollover, gold credited
- Mail accumulated (capped buffer to prevent spam)
- 评价 recalculated each rollover regardless of player presence

The world is **fully soft** — never punishes absence. This is the cost-and-appeal of always-on: the village is real whether you're watching or not, but it never penalizes you for stepping away. *"Time is texture, not pressure"* (P3) is enforced here, not just stated.

---

## Sections 4–8: TBD

- **§4 Systems** — farming, animals, mining, foraging, cooking, crafting, manor restoration. One page each.
- **§5 Cast & social** — name + personality + role + arc for each of the 6–8 v1 villagers.
- **§6 Calendar & events** — seasons, festivals (Spring Festival, Mid-Autumn, Lantern, Dragon Boat — 1 per season for v1), birthdays, weather rhythm.
- **§7 Year-1 content scope** — explicit list: crops shippable, NPCs, quests, festivals, manor restoration unlocks, building tiers.
- **§8 Out of scope (post-v1)** — combat, marriage, fishing, multi-biome farms, second town, multiplayer (architectural support stays, gameplay deferred).
