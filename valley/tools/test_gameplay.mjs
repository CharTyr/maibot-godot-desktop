#!/usr/bin/env node
// Mai Valley · 核心玩法模拟引擎 (gameplay.js) 全链路自动化测试
// 运行方式：/opt/zerobrew/bin/node valley/tools/test_gameplay.mjs

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  GAMEPLAY_PRESETS,
  CARETAKER_INTERACTIONS,
  RESIDENT_INTERACTIONS,
  FOCUS_DAILY_STAR_CAP,
  createGameplayEngine
} from '../src/gameplay.js';
import { ITEMS_CATALOG } from '../src/sprites-items.js';
import { FURNITURE_CATALOG } from '../src/sprites-furniture.js';
import {
  GRID_CONTAINER_SPECS,
  ITEM_GRID_SIZES,
  getGridItemMeta,
  createGridContainer,
  addGridItem,
  moveGridItem,
  rotateGridItem,
  autoSortGrid
} from '../src/grid-inventory.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

function makeMemoryStorage() {
  const map = new Map();
  return {
    getItem: (k) => (map.has(k) ? map.get(k) : null),
    setItem: (k, v) => { map.set(k, String(v)); },
    removeItem: (k) => { map.delete(k); }
  };
}

const results = [];
async function runTest(name, fn) {
  const t0 = Date.now();
  try {
    await fn();
    results.push({ name, ok: true, ms: Date.now() - t0 });
    console.log(`  ✓ ${name} (${Date.now() - t0}ms)`);
  } catch (err) {
    results.push({ name, ok: false, err, ms: Date.now() - t0 });
    console.error(`  ✗ ${name} (${Date.now() - t0}ms)`);
    console.error('    ', err?.stack || err);
  }
}

console.log('\n=== Mai Valley 核心玩法引擎 gameplay.js 全链路测试 ===\n');

// ----------------------------------------------------------------------------
// 1. 三套开局预设 + 多居民状态 + 接管/放手切换 + 主循环模拟
// ----------------------------------------------------------------------------
await runTest('1. 三套开局预设 (新岛初遇 / P5.5 双人切片 / 满员四姐妹) 与接管/放手自主模拟', async () => {
  let fakeNow = Date.UTC(2026, 4, 15, 2, 0, 0); // 10:00 CST
  const engine = createGameplayEngine({ preset: GAMEPLAY_PRESETS.FRESH_NEW_ISLAND, now: () => fakeNow });

  // Fresh New Island: 1 居民，空星星罐，行李箱有一把木椅
  let st = engine.getState();
  assert.equal(st.residents.length, 1);
  assert.equal(st.starJar.stars, 0);
  assert.equal(st.furnitureStorage.chair_wood, 1);

  // P5.5 Playable Slice: 2 居民 (marina & asya), 2 种不同房型，>= 16 件家具
  st = engine.applyPreset(GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55);
  assert.equal(st.residents.length, 2);
  assert.deepEqual(st.residents.map((r) => r.id), ['marina', 'asya']);
  assert.notEqual(st.residents[0].houseType, st.residents[1].houseType);
  const totalFurnP55 = st.mainHouse.furniture.length + st.outdoorFurniture.length +
    st.residents.reduce((n, r) => n + r.room.furniture.length, 0);
  assert.ok(totalFurnP55 >= 16, `P5.5 切片应包含约 16+ 件家具，实际 ${totalFurnP55}`);

  // Full Cozy Island: 4 位居民 + 4 种不同房型 + Lv2 主屋
  st = engine.applyPreset(GAMEPLAY_PRESETS.FULL_COZY_ISLAND);
  assert.equal(st.residents.length, 4);
  assert.equal(new Set(st.residents.map((r) => r.houseType)).size, 4);
  assert.equal(st.mainHouse.level, 2);

  // 接管 / 放手切换与自主日程推进
  const m1 = engine.setControlMode('takeover', 'marina');
  assert.equal(m1.controlMode, 'takeover');
  assert.equal(m1.activeResidentId, 'marina');
  const m2 = engine.setControlMode('hands_off');
  assert.equal(m2.controlMode, 'hands_off');
  const step = engine.stepSimulation(6, fakeNow + 6000);
  assert.ok(step.clock && step.weather);
  const hud = engine.getHudSnapshot();
  assert.equal(hud.residents.length, 4);
  assert.ok(hud.residents.every((r) => r.comfort > 0 && r.brainStatus));
});

// ----------------------------------------------------------------------------
// 2. 专注陪伴模式：现实时钟后台准确计时、中场水壶冒汽、每日 8 颗上限、零惩罚
// ----------------------------------------------------------------------------
await runTest('2. 专注陪伴模式：现实时钟进度同步、中场休息水壶冒汽、星星落罐与 8 颗上限/零惩罚', async () => {
  let fakeNow = Date.UTC(2026, 4, 15, 1, 0, 0);
  const events = [];
  const engine = createGameplayEngine({
    preset: GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55,
    now: () => fakeNow,
    onEvent: (name, payload) => events.push({ name, payload })
  });

  const beforeStars = engine.getState().residents[0].stars;
  const start = engine.startFocusSession({
    residentId: 'marina',
    plannedMinutes: 25,
    timerFurnitureKind: 'hourglass_wood',
    ambiencePreset: 'campfire',
    nowMs: fakeNow
  });
  assert.equal(start.ok, true);
  assert.equal(engine.getFocusSession().focusModeMixTarget, 1.0);
  assert.equal(engine.getState().residents[0].pose, 'sit');

  // 模拟标签页切后台 13 分钟后回到前台（真实时间戳 >= 50%）-> 自动触发中场水壶冒汽
  fakeNow += 13 * 60_000;
  const mid = engine.tickFocusSession(fakeNow);
  assert.equal(mid.active, true);
  assert.equal(mid.onBreak, true);
  assert.ok(mid.progress > 0.5 && mid.progress < 0.6);
  assert.ok(events.some((e) => e.name === 'focusBreak'));

  // 确认场景中沙漏 progress 与铜水壶 steaming 同步
  const hourglass = engine.getState().residents[0].room.furniture.find((f) => f.itemId === 'hourglass_wood');
  assert.ok(hourglass && hourglass.state.progress > 0.5);
  const kettle = engine.getState().mainHouse.furniture.find((f) => f.itemId === 'kettle_copper');
  assert.equal(kettle.state.kettleState, 'steaming');

  // 到达 25 分钟自动结算：落入 2 颗星星
  fakeNow += 12 * 60_000;
  const done = engine.tickFocusSession(fakeNow);
  assert.equal(done.completed, true);
  assert.equal(done.result.starsEarned, 2);
  assert.equal(engine.getState().residents[0].stars, beforeStars + 2);
  assert.equal(engine.getFocusSession().focusModeMixTarget, 0);

  // 提前中断（仅 1 分钟）：零惩罚，不扣星！
  const starsPreStop = engine.getState().residents[0].stars;
  engine.startFocusSession({ residentId: 'marina', plannedMinutes: 25, nowMs: fakeNow });
  fakeNow += 60_000;
  const early = engine.completeFocusSession({ nowMs: fakeNow, stoppedEarly: true });
  assert.equal(early.starsEarned, 0);
  assert.equal(engine.getState().residents[0].stars, starsPreStop);

  // 连续专注直至触发每日 8 颗上限：超出不继续加也不报错
  for (let i = 0; i < 4; i++) {
    engine.startFocusSession({ residentId: 'marina', plannedMinutes: 45, nowMs: fakeNow });
    fakeNow += 45 * 60_000;
    engine.tickFocusSession(fakeNow);
  }
  assert.equal(engine.getState().starJar.earnedToday, FOCUS_DAILY_STAR_CAP);
});

// ----------------------------------------------------------------------------
// 3. 「花钱的是她」：拒绝玩家代买 + 建议心愿签 + 收拾小包 + 她自主花星购买
// ----------------------------------------------------------------------------
await runTest('3. 岛上小摊：拒绝玩家直接购买、贴心愿签建议、收拾小包与居民自主花星购买', async () => {
  let fakeNow = Date.UTC(2026, 4, 15, 2, 0, 0);
  const engine = createGameplayEngine({ preset: GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55, now: () => fakeNow });

  const shop = engine.ensureDailyShopFresh(fakeNow);
  assert.equal(shop.items.length, 6);

  // 玩家不能直接买
  const direct = engine.playerAttemptDirectBuy(shop.items[0].itemId);
  assert.equal(direct.ok, false);
  assert.equal(direct.code, 'RESIDENT_ONLY_PURCHASE');

  // 给小包塞东西 & 贴心愿签建议
  const packed = await engine.packResidentBag('marina', ['flower_lavender']);
  assert.equal(packed.ok, true);
  assert.ok(engine.getState().residents[0].bag.includes('flower_lavender'));

  // 给她足够星星并提建议
  engine.getState().residents[0].stars = 12;
  const sug = await engine.suggestShopItem('marina', shop.items[0].itemId, '觉得这件很衬你的书屋');
  assert.equal(sug.ok, true);

  // 她自己去逛小摊并花自己的星星买下心仪物品
  const browse = engine.residentBrowseShop('marina', { autoPlace: true });
  assert.equal(browse.ok, true);
  assert.equal(browse.bought, true);
  assert.ok(browse.remainingStars < 12);
  const soldSlot = engine.getState().shop.items.find((it) => it.itemId === browse.itemId);
  assert.equal(soldSlot.sold, true);
  assert.equal(soldSlot.boughtBy, 'marina');
});

// ----------------------------------------------------------------------------
// 4. 室内外摆放、墙纸地板主题、主屋 Lv1->Lv3 升级与女儿性格点评
// ----------------------------------------------------------------------------
await runTest('4. 家具摆放/移动/收起、室内外校验、12 套主题更换、主屋升级与女儿性格评价', async () => {
  const engine = createGameplayEngine({ preset: GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55 });

  // 室内放户外秋千应被礼貌拦截
  const badIndoor = engine.placeFurniture('marina', 'swing_wood', 0, 0);
  assert.equal(badIndoor.ok, false);
  assert.equal(badIndoor.code, 'OUTDOOR_ONLY');

  // 户外放秋千成功
  const okOutdoor = engine.placeFurniture('outdoor', 'swing_wood', 40, 80);
  assert.equal(okOutdoor.ok, true);

  // 在 Marina（爱读书/浪漫）小屋摆放她喜爱的 music_box（命中第2性格->like）与 lamp_banker（命中第1性格->love）
  const comfortBefore = engine.computeSpaceComfort('marina').score;
  const placed = engine.placeFurniture('marina', 'music_box', 20, 10);
  assert.equal(placed.ok, true);
  assert.ok(['love', 'like'].includes(placed.critique?.affinity), `应触发喜爱点评，实际：${JSON.stringify(placed.critique)}`);
  const placedFav1 = engine.placeFurniture('marina', 'lamp_banker', -20, 10);
  assert.equal(placedFav1.critique?.affinity, 'love');
  assert.ok(placedFav1.comfort.score >= comfortBefore);

  // 移动 & 收起回仓库（零损耗）
  const moved = engine.moveFurniture('marina', placed.furniture.uid, 32, 18);
  assert.equal(moved.ok, true);
  assert.equal(moved.furniture.x, 32);

  const removed = engine.removeFurniture('marina', placed.furniture.uid);
  assert.equal(removed.ok, true);
  assert.equal(engine.getState().furnitureStorage.music_box, 1);

  // 更换墙纸与地板
  const themed = engine.setRoomTheme('marina', 'wall_sky_cloud', 'floor_starry_carpet');
  assert.equal(themed.ok, true);
  assert.equal(engine.getState().residents[0].room.wallpaper, 'wall_sky_cloud');
  assert.equal(engine.getState().residents[0].room.floor, 'floor_starry_carpet');

  // 主屋升级 Lv1 -> Lv2 -> Lv3
  engine.getState().starJar.stars = 40;
  const lv2 = engine.upgradeMainHouse();
  assert.equal(lv2.ok, true);
  assert.equal(lv2.level, 2);
  const lv3 = engine.upgradeMainHouse();
  assert.equal(lv3.ok, true);
  assert.equal(lv3.level, 3);
  const lv4 = engine.upgradeMainHouse();
  assert.equal(lv4.ok, false);
});

// ----------------------------------------------------------------------------
// 5. 星露谷手感采集、6 格菜园种植/浇水/成长/收获、茶点手作与换星
// ----------------------------------------------------------------------------
await runTest('5. 摇树/摘花/捡材、6 格菜园全周期、10 道茶点手作与非专注换星', async () => {
  let fakeNow = Date.UTC(2026, 4, 15, 2, 0, 0);
  const engine = createGameplayEngine({ preset: GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55, now: () => fakeNow });

  // 摇树与冷却
  const t1 = engine.shakeTree('tree_apple_1', 'apple', 'asya');
  assert.equal(t1.ok, true);
  const t1Cd = engine.shakeTree('tree_apple_1', 'apple', 'asya');
  assert.equal(t1Cd.code, 'COOLDOWN');
  fakeNow += 95_000;
  assert.equal(engine.shakeTree('tree_apple_1', 'apple', 'asya').ok, true);

  // 摘花 & 捡材料
  assert.equal(engine.pickWildflower('spot_a', 'asya').ok, true);
  assert.equal(engine.gatherMaterial('mat_stone', 'asya').ok, true);

  // 6 格菜园：plot_2 播种薄荷 -> 浇水 -> 推进 5 小时成熟 -> 收获 2 份 crop_mint
  assert.equal(engine.getState().gardenPlots.length, 6);
  const planted = engine.plantCrop('plot_2', 'mint', 'asya');
  assert.equal(planted.ok, true);
  assert.equal(engine.waterCrop('plot_2', 'asya').ok, true);
  const ripe = engine.tickGarden(5);
  assert.ok(ripe.some((c) => c.plotId === 'plot_2'));
  const harv = engine.harvestCrop('plot_2', 'asya');
  assert.equal(harv.ok, true);
  assert.equal(harv.itemId, 'crop_mint');
  assert.ok(harv.qty >= 2);

  // 手作薄荷清茶（crop_mint + flower_clover）并兑换口袋星星
  engine.getState().residents[1].inventory.flower_clover = 1;
  const crafted = engine.craftRecipe('recipe_tea_mint', 'asya');
  assert.equal(crafted.ok, true);
  assert.equal(crafted.outputId, 'tea_mint');

  const starsBefore = engine.getState().residents[1].stars;
  const exch = engine.exchangeTreatForStars('tea_mint', 'asya');
  assert.equal(exch.ok, true);
  assert.ok(exch.starsEarned >= 1);
  assert.equal(engine.getState().residents[1].stars, starsBefore + exch.starsEarned);
});

// ----------------------------------------------------------------------------
// 6. 看护者 -> 居民 全部 12 种互动
// ----------------------------------------------------------------------------
await runTest('6. 看护者 -> 居民 全部 12 种互动全链路验证', async () => {
  let fakeNow = Date.UTC(2026, 4, 15, 2, 0, 0);
  const engine = createGameplayEngine({ preset: GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55, now: () => fakeNow });
  assert.equal(CARETAKER_INTERACTIONS.length, 12);

  const marina = engine.getState().residents[0];
  marina.inventory.tea_chamomile = 2;
  marina.inventory.gift_feather_bookmark = 1;

  // 1) poke
  assert.equal((await engine.interactCaretaker('marina', 'poke')).ok, true);
  fakeNow += 65_000;
  // 2) chat
  assert.equal((await engine.interactCaretaker('marina', 'chat', { text: '今天看什么书呀？' })).ok, true);
  fakeNow += 65_000;
  // 3) feed（命中爱读书最爱 tea_chamomile）
  const fed = await engine.interactCaretaker('marina', 'feed', { itemId: 'tea_chamomile' });
  assert.equal(fed.ok, true);
  assert.equal(fed.isFav, true);
  fakeNow += 65_000;
  // 4) gift（放上礼物架 + 写入记忆）
  const gifted = await engine.interactCaretaker('marina', 'gift', { itemId: 'gift_feather_bookmark', note: '给爱读书的你' });
  assert.equal(gifted.ok, true);
  assert.equal(marina.giftShelf.length, 1);
  assert.ok(marina.memories.some((m) => m.type === 'gift_received'));
  fakeNow += 65_000;
  // 5) toggleTakeover
  const tog = await engine.interactCaretaker('marina', 'toggleTakeover');
  assert.equal(tog.controlMode, 'takeover');
  // 6) startFocusTogether (then complete quick demo)
  const foc = await engine.interactCaretaker('marina', 'startFocusTogether', { plannedMinutes: 3 });
  assert.equal(foc.ok, true);
  engine.completeFocusSession({ quickDemo: true });
  fakeNow += 65_000;
  // 7) suggestActivity
  const sug = await engine.interactCaretaker('marina', 'suggestActivity', { activity: 'reading', text: '午后一起看会儿书' });
  assert.equal(sug.ok, true);
  fakeNow += 65_000;
  // 8) tuckInOrWake
  const sleepRes = await engine.interactCaretaker('marina', 'tuckInOrWake');
  assert.equal(sleepRes.sleeping, true);
  const wakeRes = await engine.interactCaretaker('marina', 'tuckInOrWake');
  assert.equal(wakeRes.sleeping, false);
  fakeNow += 65_000;
  // 9) changeOutfit
  const outfit = await engine.interactCaretaker('marina', 'changeOutfit', { outfitName: '春日针织裙', outfitRecipe: { top: 'knit_cardigan' } });
  assert.equal(outfit.ok, true);
  assert.equal(marina.outfitRecipe.top, 'knit_cardigan');
  fakeNow += 65_000;
  // 10) takePhoto（存入照片墙）
  const photo = await engine.interactCaretaker('marina', 'takePhoto', { caption: '窗边阳光纪念' });
  assert.equal(photo.ok, true);
  assert.equal(engine.getState().photoWall.length, 1);
  // 11) decorateTogether
  const dec = await engine.interactCaretaker('marina', 'decorateTogether', { furnitureKind: 'vase_flowers', gx: 10, gy: 12 });
  assert.equal(dec.ok, true);
  // 12) triggerNightDiary + readDiary
  await engine.triggerNightDiary('marina', { force: true });
  const diaryRead = await engine.interactCaretaker('marina', 'readDiary');
  assert.equal(diaryRead.ok, true);
  assert.ok(diaryRead.diaries.length >= 1);
});

// ----------------------------------------------------------------------------
// 7. 居民 <-> 居民 4 级关系解锁（认识 -> 熟悉 -> 好朋友 -> 挚友）与全部 12+ 互动
// ----------------------------------------------------------------------------
await runTest('7. 居民 <-> 居民 4 级关系升级（认识→熟悉→好朋友→挚友）与全互动门禁/副作用', async () => {
  let fakeNow = Date.UTC(2026, 4, 15, 2, 0, 0);
  const levelUps = [];
  const engine = createGameplayEngine({
    preset: GAMEPLAY_PRESETS.FULL_COZY_ISLAND,
    now: () => fakeNow,
    onRelationUp: (ev) => levelUps.push(ev)
  });
  assert.ok(RESIDENT_INTERACTIONS.length >= 12);

  // 用新相识的一对 (asya, whale) 从 认识(10) 逐步互动升级到 挚友(>=85)
  // 7a) 认识阶段禁止串门与看星星
  const lockedVisit = await engine.triggerResidentInteraction('asya', 'whale', 'visit_cottage');
  assert.equal(lockedVisit.ok, false);
  assert.equal(lockedVisit.code, 'RELATION_TOO_LOW');

  // 7b) 认识阶段互动升级到 熟悉 (10 + 5 + 4 + 5 + 5 = 29 >= 25)
  for (const id of ['greet', 'hop_pass', 'bubble_chat', 'greet']) {
    fakeNow += 65_000;
    const r = await engine.triggerResidentInteraction('asya', 'whale', id, { force: true });
    assert.equal(r.ok, true, `认识互动 ${id} 应成功`);
  }
  assert.ok(levelUps.some((e) => e.level === '熟悉'));

  // 7c) 熟悉阶段互动升级到 好朋友
  for (const id of ['sit_together', 'drink_tea', 'stroll_together', 'share_snacks', 'share_snacks']) {
    fakeNow += 65_000;
    const r = await engine.triggerResidentInteraction('asya', 'whale', id, { force: true });
    assert.equal(r.ok, true, `熟悉互动 ${id} 应成功`);
  }
  assert.ok(levelUps.some((e) => e.level === '好朋友'));

  // 7d) 好朋友阶段：串门 + 互送带签名礼物（上礼物架！）+ 一起浇花（真正浇湿地块！）
  engine.plantCrop('plot_3', 'carrot', 'asya');
  for (const id of ['visit_cottage', 'exchange_gift', 'water_garden_together', 'exchange_gift', 'visit_cottage']) {
    fakeNow += 65_000;
    const r = await engine.triggerResidentInteraction('asya', 'whale', id, { force: true });
    assert.equal(r.ok, true, `好朋友互动 ${id} 应成功`);
    if (id === 'exchange_gift') assert.ok(r.sideEffect.giftExchanged);
    if (id === 'water_garden_together') assert.equal(engine.getState().gardenPlots.find((p) => p.id === 'plot_3').watered, true);
  }
  assert.ok(levelUps.some((e) => e.level === '挚友'));
  const whale = engine.getState().residents.find((r) => r.id === 'whale');
  assert.ok(whale.giftShelf.length >= 1, '互送礼物应摆上礼物架');
  assert.ok(whale.inventory.keepsake_bestie_badge >= 1, '达到挚友应获得挚友纪念徽章');

  // 7e) 挚友阶段：观星/彩虹、小拌嘴后和好、睡前晚安
  for (const id of ['stargaze_or_rainbow', 'playful_bicker_makeup', 'bedtime_goodnight']) {
    fakeNow += 65_000;
    const r = await engine.triggerResidentInteraction('asya', 'whale', id, { force: true });
    assert.equal(r.ok, true, `挚友互动 ${id} 应成功`);
  }
});

// ----------------------------------------------------------------------------
// 8. 特殊天象、早安规划、夜晚日记、邮筒入住预告信与码头登岛（上限 4 人）
// ----------------------------------------------------------------------------
await runTest('8. 天象广播(彩虹/流星)、早安规划、夜晚日记、邮筒预告信与新居民登岛(上限4人)', async () => {
  let fakeNow = Date.UTC(2026, 4, 15, 2, 0, 0);
  const engine = createGameplayEngine({ preset: GAMEPLAY_PRESETS.FRESH_NEW_ISLAND, now: () => fakeNow });

  assert.equal((await engine.triggerMorningRoutine()).ok, true);
  assert.equal((await engine.triggerWeatherChange('rainbow')).ok, true);
  fakeNow += 65_000;
  assert.equal((await engine.triggerWeatherChange('meteor_shower')).ok, true);

  // 首夜日记自动寄出下一位居民入住预告信
  const night = await engine.triggerNightDiary();
  assert.equal(night.ok, true);
  assert.ok(night.arrivalLetter, '未满 4 人时首夜日记应寄出入住预告信');
  assert.equal(engine.getState().mailbox.unread, true);

  // 连续迎接第 2、3、4 位居民登岛，第 5 位被上限拦截
  assert.equal(engine.welcomeNewResident({ presetId: 'asya' }).ok, true);
  assert.equal(engine.welcomeNewResident({ presetId: 'clover' }).ok, true);
  assert.equal(engine.welcomeNewResident({ presetId: 'whale' }).ok, true);
  assert.equal(engine.getState().residents.length, 4);
  const fifth = engine.welcomeNewResident({ id: 'extra_5', name: '第五位' });
  assert.equal(fifth.ok, false);
  assert.equal(fifth.code, 'MAX_RESIDENTS');
});

// ----------------------------------------------------------------------------
// 9. 存档 / 读档 / JSON 导入导出 + 离线补算（含跨日刷新、作物成熟与离线日记保留）
// ----------------------------------------------------------------------------
await runTest('9. localStorage 存档、JSON 导入导出与 26 小时离线补算全链路验证', async () => {
  const storage = makeMemoryStorage();
  const t0 = Date.now();
  const engine1 = createGameplayEngine({ preset: GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55, now: () => t0 });
  engine1.lineCache.remember('marina', 'catchphrase', '麦谷的风带着纸墨香～');
  const saved = engine1.save(storage);
  assert.equal(saved.ok, true);

  // 导出再导入 JSON
  const jsonStr = engine1.exportJson();
  const engineImport = createGameplayEngine({ now: () => t0 });
  const imp = engineImport.importJson(jsonStr);
  assert.equal(imp.ok, true);
  assert.equal(engineImport.lineCache.recall('marina', 'catchphrase'), '麦谷的风带着纸墨香～');

  // 26 小时后回到岛上读档：触发离线补算（菜园成熟 + 小摊换新 + 性格小事件 + 离线日记保留）
  const tLater = t0 + 26 * 3600_000;
  const engine2 = createGameplayEngine({ now: () => tLater });
  const loaded = engine2.load(storage, { nowMs: tLater });
  assert.equal(loaded.ok, true);
  assert.ok(loaded.offlineCatchUp, '离开 26 小时后应触发离线补算');
  assert.equal(loaded.offlineCatchUp.shopRestocked, true);
  assert.ok(loaded.offlineCatchUp.events.length >= 2);
  assert.ok(loaded.offlineCatchUp.ripeCrops.length >= 1, '离岛 26 小时初始草莓/薄荷应成熟且不枯萎');
  assert.ok(engine2.getState().residents[0].diaries.length >= 1, '离线补算生成的日记应完整保留在 resident.diaries 中');
});

// ----------------------------------------------------------------------------
// 10. bundle_single_html.py 多模块单文件 IIFE 拼接兼容性与零冲突检查
// ----------------------------------------------------------------------------
await runTest('10. bundle_single_html.py 全数据+玩法模块 IIFE 串联零冲突验证', async () => {
  const modList = [
    '../src/palette.js',
    '../src/sprites-furniture.js',
    '../src/sprites-items.js',
    '../src/grid-inventory.js',
    '../src/world-data.js',
    '../src/save-system.js',
    '../src/agent-brain.js',
    '../src/gameplay.js'
  ];
  const importRe = /^\s*import\s+\{[\s\S]*?\}\s+from\s+['"][^'"]+['"];\s*/gm;
  const exportRe = /^(\s*)export\s+(const|let|var|function)\s+/gm;

  const chunks = [];
  for (const rel of modList) {
    const abs = path.resolve(__dirname, rel);
    if (!fs.existsSync(abs)) continue;
    let code = fs.readFileSync(abs, 'utf8');
    code = code.replace(importRe, '').replace(exportRe, '$1$2 ');
    const leftover = code.split('\n').filter((l) => /^\s*export\b/.test(l));
    assert.equal(leftover.length, 0, `${rel} 存在不兼容单文件打包的 export 行`);
    chunks.push(`// --- ${rel} ---\n${code}`);
  }
  // 在单一严格模式 IIFE 中编译所有串联模块，确保零重名 const/function 冲突！
  new Function(`'use strict';\n${chunks.join('\n\n')}`);
});

// ----------------------------------------------------------------------------
// 11. 塔科夫 / 华容道空间网格引擎：90/90 尺寸覆盖、堆叠、碰撞、边缘旋转、交换/挤让、一键整理
// ----------------------------------------------------------------------------
await runTest('11. 塔科夫 / 华容道网格引擎：90 件目录尺寸、堆叠规则、碰撞、边缘旋转、华容道交换与整理', async () => {
  // 11a) 46 物品 + 44 家具 100% 尺寸覆盖与精准堆叠规则
  const itemIds = Object.keys(ITEMS_CATALOG);
  const furnIds = Object.keys(FURNITURE_CATALOG);
  assert.equal(itemIds.length, 46);
  assert.equal(furnIds.length, 44);
  for (const id of itemIds) {
    assert.ok(ITEM_GRID_SIZES[id], `物品 ${id} 缺少网格尺寸定义`);
    const meta = getGridItemMeta(id, 'item');
    assert.ok(meta.baseW >= 1 && meta.baseH >= 1);
    const is1x1Raw = meta.baseW === 1 && meta.baseH === 1 && (meta.category === 'foraged' || meta.category === 'crop');
    assert.equal(meta.maxStack, is1x1Raw ? 3 : 1, `${id} 堆叠上限不符塔科夫规则`);
  }
  for (const id of furnIds) {
    assert.ok(ITEM_GRID_SIZES[id], `家具 ${id} 缺少网格尺寸定义`);
    const meta = getGridItemMeta(id, 'furniture');
    assert.equal(meta.maxStack, 1, `家具 ${id} 禁止堆叠`);
  }

  // 11b) 容器准入规则：satchel 拒收家具；pocket 接收 <=2x2 家具、拒收 2x3 大书架；storage 全收
  const pocket = createGridContainer('pocket:test', 6, 4);
  const satchel = createGridContainer('satchel:test', 4, 3);
  const storage = createGridContainer('storage:island', 10, 7);

  assert.equal(addGridItem(satchel, 'lamp_banker', 1, { kind: 'furniture' }).ok, false);
  assert.equal(addGridItem(pocket, 'bookshelf_tall', 1, { kind: 'furniture' }).ok, false);
  assert.equal(addGridItem(pocket, 'lamp_banker', 1, { kind: 'furniture' }).ok, true);
  assert.equal(addGridItem(pocket, 'chair_wood', 1, { kind: 'furniture' }).ok, true);
  assert.equal(addGridItem(storage, 'bookshelf_tall', 1, { kind: 'furniture' }).ok, true);

  // 11c) 1x1 采集物最多堆叠 3 个，第 4 个拆新格；2x2 甜品永远不堆叠
  const gStack = createGridContainer('pocket:stack', 6, 4);
  addGridItem(gStack, 'fruit_berry', 4);
  const berrySlots = gStack.items.filter((x) => x.itemId === 'fruit_berry');
  assert.equal(berrySlots.length, 2);
  assert.deepEqual(berrySlots.map((x) => x.qty).sort(), [1, 3]);
  addGridItem(gStack, 'snack_strawberry_cake', 2);
  assert.equal(gStack.items.filter((x) => x.itemId === 'snack_strawberry_cake').length, 2);

  // 11d) 越界与多物品碰撞拒绝
  const gMove = createGridContainer('pocket:move', 6, 4);
  const cakeUid = addGridItem(gMove, 'snack_strawberry_cake', 1, { gx: 0, gy: 0 }).placedUids[0]; // 2x2 at (0,0)
  const b1 = addGridItem(gMove, 'tea_chamomile', 1, { gx: 2, gy: 0 }).placedUids[0];
  const b2 = addGridItem(gMove, 'tea_mint', 1, { gx: 3, gy: 0 }).placedUids[0];
  const oob = moveGridItem({ fromGrid: gMove, toGrid: gMove, uid: cakeUid, toGx: 5, toGy: 0 });
  assert.equal(oob.ok, false);
  assert.equal(oob.code, 'OUT_OF_BOUNDS');
  const multiCol = moveGridItem({ fromGrid: gMove, toGrid: gMove, uid: cakeUid, toGx: 2, toGy: 0 });
  assert.equal(multiCol.ok, false);
  assert.equal(multiCol.code, 'COLLISION');
  assert.equal(multiCol.overlaps.length, 2);

  // 11e) 贴边 90° 旋转自动微挪（1x2 贴在最右边 x=5，旋转成 2x1 时应自动左移到 x=4）
  const gRot = createGridContainer('pocket:rot', 6, 4);
  const lavUid = addGridItem(gRot, 'flower_lavender', 1, { gx: 5, gy: 0 }).placedUids[0]; // 1x2 at x=5
  const rotRes = rotateGridItem(gRot, lavUid);
  assert.equal(rotRes.ok, true);
  assert.equal(rotRes.nudged, true);
  assert.equal(rotRes.item.rotated, true);
  assert.equal(rotRes.item.gx, 4);

  // 11f) 华容道单重叠交换（A 拖到 B 的位置 -> B 顺滑换入 A 原位）+ 华容道邻格挤让（B 放不回 A 原位时滑到最近空位）
  const gSwap = createGridContainer('pocket:swap', 6, 4);
  const uidA = addGridItem(gSwap, 'flower_lavender', 1, { gx: 0, gy: 0 }).placedUids[0]; // 1x2 at (0,0)
  const uidB = addGridItem(gSwap, 'gift_feather_bookmark', 1, { gx: 2, gy: 0 }).placedUids[0]; // 1x2 at (2,0)
  const sw = moveGridItem({ fromGrid: gSwap, toGrid: gSwap, uid: uidA, toGx: 2, toGy: 0 });
  assert.equal(sw.ok, true);
  assert.equal(sw.swapped?.mode, 'swap');
  assert.equal(sw.moved.gx, 2);
  assert.equal(sw.swapped.gx, 0);

  // 1x1 拖到 2x2 蛋糕上，蛋糕(2x2)放不下 1x1 旧格(旁边被堵住)，应触发华容道邻格挤让 (nudge)
  const gNudge = createGridContainer('pocket:nudge', 6, 4);
  const smallUid = addGridItem(gNudge, 'tea_chamomile', 1, { gx: 0, gy: 0 }).placedUids[0];
  addGridItem(gNudge, 'tea_mint', 1, { gx: 1, gy: 0 });
  addGridItem(gNudge, 'tea_berry', 1, { gx: 0, gy: 1 });
  const bigUid = addGridItem(gNudge, 'snack_strawberry_cake', 1, { gx: 2, gy: 0 }).placedUids[0]; // 2x2 at (2,0)
  const nudge = moveGridItem({ fromGrid: gNudge, toGrid: gNudge, uid: smallUid, toGx: 2, toGy: 0 });
  assert.equal(nudge.ok, true);
  assert.equal(nudge.swapped?.uid, bigUid);
  assert.equal(nudge.swapped?.mode, 'nudge');

  // 11g) 一键自动整理（合并堆叠 + 大件优先紧凑排布且零重叠）
  const gSort = createGridContainer('pocket:sort', 6, 4);
  addGridItem(gSort, 'fruit_berry', 1, { gx: 5, gy: 3 });
  addGridItem(gSort, 'fruit_berry', 2, { gx: 4, gy: 3 });
  addGridItem(gSort, 'snack_strawberry_cake', 1, { gx: 2, gy: 1 });
  addGridItem(gSort, 'flower_lavender', 1, { gx: 0, gy: 2 });
  const sorted = autoSortGrid(gSort);
  assert.equal(sorted.ok, true);
  assert.equal(gSort.items.filter((x) => x.itemId === 'fruit_berry').length, 1);
  assert.equal(gSort.items.find((x) => x.itemId === 'fruit_berry').qty, 3);
  assert.equal(gSort.items[0].itemId, 'snack_strawberry_cake');
});

// ----------------------------------------------------------------------------
// 12. 玩法引擎 6 个空间容器 API、HUD 快照、满格溢出、双向同步与新旧存档无损往返
// ----------------------------------------------------------------------------
await runTest('12. 空间网格与玩法全链路：6 个容器 API、HUD 快照、口袋满格溢出与新旧存档迁移', async () => {
  const storage = makeMemoryStorage();
  let fakeNow = Date.UTC(2026, 4, 15, 2, 0, 0);
  const engine = createGameplayEngine({ preset: GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55, now: () => fakeNow });

  // 12a) getGridContainers + getHudSnapshot 完整暴露三类容器（6x4 口袋 / 4x3 小包 / 10x7 木箱），且三套预设所有网格物品 100% 属于真实目录
  for (const preset of Object.values(GAMEPLAY_PRESETS)) {
    const tmpEng = createGameplayEngine({ preset, now: () => fakeNow });
    const st = tmpEng.getState();
    const grids = [st.storageGrid, ...st.residents.flatMap((r) => [r.pocketGrid, r.satchelGrid])];
    for (const g of grids) {
      for (const it of g.items) {
        const exists = it.kind === 'furniture' ? Boolean(FURNITURE_CATALOG[it.itemId]) : Boolean(ITEMS_CATALOG[it.itemId]);
        assert.equal(exists, true, `预设 ${preset} 的 ${g.id} 存在未知目录 ID: ${it.itemId} (${it.kind})`);
      }
    }
  }
  const c0 = engine.getGridContainers('marina');
  assert.equal(c0.ok, true);
  assert.equal(c0.pocket.cols, 6);
  assert.equal(c0.pocket.rows, 4);
  assert.equal(c0.satchel.cols, 4);
  assert.equal(c0.satchel.rows, 3);
  assert.equal(c0.storage.cols, 10);
  assert.equal(c0.storage.rows, 7);
  assert.ok(c0.pocket.items.length >= 5);
  assert.ok(c0.storage.items.some((it) => it.itemId === 'bookshelf_tall' && it.baseW === 2 && it.baseH === 3));

  const hud = engine.getHudSnapshot();
  assert.equal(hud.storageGrid.cols, 10);
  assert.equal(hud.residents[0].pocketGrid.cols, 6);
  assert.equal(hud.residents[0].satchelGrid.cols, 4);

  // 12b) rotateContainerItem + moveContainerItem（同容器移动 & 跨容器拖拽）+ quickTransferContainerItem + autoSortContainer
  const lav = c0.pocket.items.find((it) => it.itemId === 'flower_lavender');
  assert.ok(lav);
  const rot = engine.rotateContainerItem({ container: 'pocket', uid: lav.uid, residentId: 'marina' });
  assert.equal(rot.ok, true);
  assert.notEqual(rot.item.rotated, lav.rotated);

  // 跨容器快捷转移：将 1x2 小台灯从 10x7 大木箱转移到 Marina 6x4 口袋，再拒收 2x3 高书架进 6x4 口袋
  const lamp = c0.storage.items.find((it) => it.itemId === 'lamp_banker');
  const shelf = c0.storage.items.find((it) => it.itemId === 'bookshelf_tall');
  assert.ok(lamp && shelf);
  const qtLamp = engine.quickTransferContainerItem({ fromContainer: 'storage', toContainer: 'pocket', uid: lamp.uid, residentId: 'marina' });
  assert.equal(qtLamp.ok, true);
  const qtShelf = engine.quickTransferContainerItem({ fromContainer: 'storage', toContainer: 'pocket', uid: shelf.uid, residentId: 'marina' });
  assert.equal(qtShelf.ok, false);
  assert.equal(qtShelf.code, 'TOO_LARGE_FOR_POCKET');

  // 12c) useContainerItem 覆盖 place_furniture / feed / gift / exchange_star / pack_satchel
  const furnBefore = engine.getState().residents[0].room.furniture.length;
  const placedLamp = await engine.useContainerItem({
    container: 'pocket',
    uid: lamp.uid,
    action: 'place_furniture',
    residentId: 'marina',
    spaceId: 'marina',
    gx: 18,
    gy: 16
  });
  assert.equal(placedLamp.ok, true);
  assert.equal(engine.getState().residents[0].room.furniture.length, furnBefore + 1);

  const c1 = engine.getGridContainers('marina');
  const tea = c1.pocket.items.find((it) => it.itemId === 'tea_chamomile');
  const bookmark = c1.pocket.items.find((it) => it.itemId === 'gift_feather_bookmark');
  const cookie = c1.pocket.items.find((it) => it.itemId === 'snack_apple_cookie');
  const cup = c1.pocket.items.find((it) => it.itemId === 'gift_blue_teacup');
  assert.ok(tea && bookmark && cookie && cup);

  assert.equal((await engine.useContainerItem({ container: 'pocket', uid: tea.uid, action: 'feed', residentId: 'marina' })).ok, true);
  fakeNow += 65_000;
  assert.equal((await engine.useContainerItem({ container: 'pocket', uid: bookmark.uid, action: 'gift', residentId: 'marina' })).ok, true);
  assert.equal((await engine.useContainerItem({ container: 'pocket', uid: cookie.uid, action: 'exchange_star', residentId: 'marina' })).ok, true);
  const packedCup = await engine.useContainerItem({ container: 'pocket', uid: cup.uid, action: 'pack_satchel', residentId: 'marina' });
  assert.equal(packedCup.ok, true);
  assert.ok(engine.getState().residents[0].bag.includes('gift_blue_teacup'));

  // 12d) 一键自动整理
  const sortedPocket = engine.autoSortContainer({ container: 'pocket', residentId: 'marina' });
  assert.equal(sortedPocket.ok, true);
  const sortedStorage = engine.autoSortContainer({ container: 'storage' });
  assert.equal(sortedStorage.ok, true);

  // 12e) 通过真实引擎连续采集将 6x4 口袋自然填满，下一次采集应平滑溢出至 10x7 岛屿储物箱 (overflowedToStorage === true) 且绝不丢物品！
  let overflowRes = null;
  const storageCountBefore = engine.getState().storageGrid.items.reduce((s, it) => s + it.qty, 0);
  for (let i = 0; i < 16; i++) {
    const res = engine.gatherMaterial('mat_wood', 'marina');
    assert.equal(res.ok, true);
    if (res.overflowedToStorage) {
      overflowRes = res;
      break;
    }
  }
  assert.ok(overflowRes && overflowRes.overflowedToStorage === true, '口袋全满时采集应优雅溢出至大木箱');
  const storageCountAfter = engine.getState().storageGrid.items.reduce((s, it) => s + it.qty, 0);
  assert.equal(storageCountAfter, storageCountBefore + 1);

  // 12f) JSON 导出再导入精确保留每一个物品的 (gx, gy, rotated) 坐标
  const cPreSave = engine.getGridContainers('marina');
  const movedTarget = cPreSave.storage.items.find((it) => it.itemId === 'mat_wood');
  assert.ok(movedTarget);
  const movedExplicit = engine.moveContainerItem({
    fromContainer: 'storage',
    toContainer: 'storage',
    uid: movedTarget.uid,
    gx: 8,
    gy: 5,
    rotated: true
  });
  assert.equal(movedExplicit.ok, true);

  const exported = engine.exportJson();
  const engine2 = createGameplayEngine({ now: () => fakeNow });
  assert.equal(engine2.importJson(exported).ok, true);
  const reloadedWood = engine2.getGridContainers('marina').storage.items.find((it) => it.uid === movedTarget.uid);
  assert.ok(reloadedWood, '导入后应保留原 uid 物品');
  assert.equal(reloadedWood.gx, 8);
  assert.equal(reloadedWood.gy, 5);
  assert.equal(reloadedWood.rotated, true);

  // 12g) 旧版无网格存档兼容迁移：删掉所有 *Grid 字段后导入仍能无损还原为完整空间网格
  const legacyRaw = JSON.parse(exported);
  delete legacyRaw.data.storageGrid;
  for (const r of legacyRaw.data.residents) {
    delete r.pocketGrid;
    delete r.satchelGrid;
  }
  const engineLegacy = createGameplayEngine({ now: () => fakeNow });
  const impLegacy = engineLegacy.importJson(JSON.stringify(legacyRaw.data));
  assert.equal(impLegacy.ok, true);
  const legContainers = engineLegacy.getGridContainers('marina');
  assert.equal(legContainers.pocket.cols, 6);
  assert.equal(legContainers.storage.cols, 10);
  assert.ok(legContainers.storage.items.some((it) => it.itemId === 'bookshelf_tall' && it.kind === 'furniture'));
  assert.ok(legContainers.satchel.items.some((it) => it.itemId === 'gift_blue_teacup'));

  // localStorage 存档往返也保持同步
  assert.equal(engine2.save(storage).ok, true);
  const engine3 = createGameplayEngine({ now: () => fakeNow });
  assert.equal(engine3.load(storage).ok, true);
  assert.equal(engine3.getGridContainers('marina').storage.items.find((it) => it.uid === movedTarget.uid)?.gx, 8);
});

const passed = results.filter((r) => r.ok).length;
const failed = results.length - passed;
console.log(`\n测试汇总：${passed}/${results.length} 通过，${failed} 失败。\n`);
if (failed > 0) {
  process.exit(1);
}
