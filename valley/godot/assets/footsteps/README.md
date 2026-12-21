# 居民脚步与划水录音

13 个材质文件各含 16 个等长片段。每对按左、右脚交错排列，播放器按角色动作触发单步。水膜和拂叶各有 8 个独立片段，按需叠加。15 个 WAV 文件合计 4,382,436 字节。

| 从 0 开始的片段编号 | 陆地 | 水中 |
| --- | --- | --- |
| 0–7 | 普通行走 | 慢游 |
| 8–11 | 奔跑、落地 | 快划 |
| 12–15 | 轻步 | 潜水 |

步行、奔跑与轻步分别轮换片段。陆地移动速度参数达到 0.65 时切到奔跑，轻步指令优先，落地始终用重一些的触地声。游泳按划水、潜水状态选片。

| WAV 文件名 | 单段时长 | 录音处理 |
| --- | ---: | --- |
| grass | 230 ms | 短草接触、叶片摩擦和鞋底落地 |
| dirt | 200 ms | 土路踩踏和细砂砾 |
| sand | 260 ms | 干沙滑动，保留鞋底压下的低频 |
| wet_sand | 250 ms | 湿粗沙和浅水溅起的声音 |
| stone | 190 ms | 石面运动鞋、混凝土地面的跑步声 |
| brick | 190 ms | 铺路砖、硬底触地 |
| wood | 170 ms | 木地板、轻鞋和木道共鸣 |
| dock_wood | 200 ms | 木平台和木桥 |
| rug | 190 ms | 地毯上的走路和跑步声 |
| mat | 200 ms | 地毯脚步叠加干草摩擦，模拟蔺草席 |
| tile | 190 ms | 轻鞋在瓷砖上的脚步 |
| snow | 260 ms | 粉雪、雪壳压碎和鞋底接触 |
| swim | 410 ms | 划水、溅水和水泡 |
| water_film | 160 ms | 浅水脚步中的水花 |
| foliage | 170 ms | 枝叶受到碰触时的摩擦 |

## 替换与验收

1. 将单次动作裁切、混音、均衡并做首尾淡化。同一文件内的所有片段必须等长。替换其中一步时保持总帧数不变。
2. 使用 44.1 kHz 单声道 PCM16。Godot 导入时关闭压缩、自动裁切、归一化和循环，保留对应的 `.wav.import` 文件。
3. 在仓库根目录执行以下命令。检查覆盖步态切换、片段去重、响度、首尾、木板余音、雨天和花丛混音、游泳状态与空间声像。

```sh
godot --headless --path valley/godot --import
godot --headless --path valley/godot -s res://tools/isle_ambient_soundscape_check.gd
```

## 录音来源

下列 27 份 Freesound 录音都以 [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) 发布。游戏使用高质量 MP3 预览中的独立动作片段，经裁切、变速、滤波、分层和响度调整后保存为 PCM。部分轻步用较轻的走路片段制作，部分跑步叠加另一种地面的鞋底触地声。

| 原作者与录音 | 使用位置 |
| --- | --- |
| [Yuval · footsteps rug](https://freesound.org/people/Yuval/sounds/205731/) | grass、rug、mat |
| [Yuval · footsteps grass.wav](https://freesound.org/people/Yuval/sounds/206030/) | grass |
| [Yuval · footsteps child parquet](https://freesound.org/people/Yuval/sounds/207638/) | sand、wood、dock_wood、snow |
| [launemax · walking slow, walking fast and running on sand](https://freesound.org/people/launemax/sounds/249933/) | sand |
| [aglinder · Footsteps Dirt 01](https://freesound.org/people/aglinder/sounds/264469/) | dirt |
| [aglinder · Footsteps Water 01](https://freesound.org/people/aglinder/sounds/265582/) | wet_sand、water_film |
| [sturmankin · ceramic_14c_lightshoes_run.wav](https://freesound.org/people/sturmankin/sounds/272138/) | tile |
| [sturmankin · ceramic_14a_lightshoes_walk.wav](https://freesound.org/people/sturmankin/sounds/272150/) | tile |
| [sturmankin · concrete_17c_boots_run.wav](https://freesound.org/people/sturmankin/sounds/272301/) | stone、brick |
| [sturmankin · paving_11a_sneakers_walk.wav](https://freesound.org/people/sturmankin/sounds/273077/) | brick |
| [sturmankin · wood_14a_lightshoes_walk.wav](https://freesound.org/people/sturmankin/sounds/273362/) | wood、dock_wood |
| [sturmankin · wood_14c_lightshoes_run.wav](https://freesound.org/people/sturmankin/sounds/273400/) | wood、dock_wood |
| [Anthousai · footsteps - pasture 01.wav](https://freesound.org/people/Anthousai/sounds/398775/) | grass |
| [Anthousai · footsteps - wood 01.wav](https://freesound.org/people/Anthousai/sounds/398780/) | wood、dock_wood |
| [Magdaadga · Walking on a wooden walkway.wav](https://freesound.org/people/Magdaadga/sounds/420391/) | wood、dock_wood |
| [craigsmith · G54-26-Person Swimming.wav](https://freesound.org/people/craigsmith/sounds/438845/) | swim |
| [audioninja001 · footsteps-wood-bridge-01-running.wav](https://freesound.org/people/audioninja001/sounds/455065/) | dock_wood |
| [UnplugTheFridge · Footsteps - Gritty Soil - Walk Fast then Run.wav](https://freesound.org/people/UnplugTheFridge/sounds/529224/) | dirt |
| [bruno.auzet · footsteps in wet coarse sand.wav](https://freesound.org/people/bruno.auzet/sounds/539175/) | wet_sand |
| [taure · run carpet.wav](https://freesound.org/people/taure/sounds/575318/) | rug、mat |
| [MicheleFalleri · Stepping on dry grass](https://freesound.org/people/MicheleFalleri/sounds/578459/) | mat |
| [xkeril · Footsteps on snow (clean)](https://freesound.org/people/xkeril/sounds/611277/) | snow |
| [sillygrizzlies · Running Footsteps on Grass](https://freesound.org/people/sillygrizzlies/sounds/635051/) | grass |
| [kyles · foliage leaves rustle brush movement.flac](https://freesound.org/people/kyles/sounds/637547/) | foliage |
| [xkeril · Footsteps stone + sneaker](https://freesound.org/people/xkeril/sounds/677069/) | stone |
| [Vrymaa · Footsteps Snow 2 - Walk & run](https://freesound.org/people/Vrymaa/sounds/773740/) | snow |
| [thesynesthiser · Walking on sand](https://freesound.org/people/thesynesthiser/sounds/852213/) | sand |
