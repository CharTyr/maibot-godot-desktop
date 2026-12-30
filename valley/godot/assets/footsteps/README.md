# 居民脚步与划水录音

13 个材质文件各含 16 个等长片段。每对按左、右脚交错排列，播放器按角色动作触发单步。水膜和拂叶各有 8 个独立片段，按需叠加。15 个无损 `.fstep` 资产（`MVFS` v1 按片段独立索引 + 16-bit 差分平面分离 + 标准 Zstd-19）合计 2,342,995 字节（2.234 MiB），较原始 15 个 PCM16 WAV（4,382,436 字节 / 4.179 MiB）节省 2,039,441 字节（46.54%），解码还原与原始 44.1 kHz 单声道 PCM16 逐字节 100% 一致。

| 从 0 开始的片段编号 | 陆地 | 水中 |
| --- | --- | --- |
| 0–7 | 普通行走 | 慢游 |
| 8–11 | 奔跑、落地 | 快划 |
| 12–15 | 轻步 | 潜水 |

步行、奔跑与轻步分别轮换片段。陆地移动速度参数达到 0.65 时切到奔跑，轻步指令优先，落地始终用重一些的触地声。游泳按划水、潜水状态选片。

| `.fstep` 文件名 | 单段时长 | 原始 WAV | 压缩后 `.fstep` | 录音处理 |
| --- | ---: | ---: | ---: | --- |
| grass | 230 ms | 324,620 B | 191,245 B | 短草接触、叶片摩擦和鞋底落地 |
| dirt | 200 ms | 282,284 B | 156,411 B | 土路踩踏和细砂砾 |
| sand | 260 ms | 366,956 B | 199,032 B | 干沙滑动，保留鞋底压下的低频 |
| wet_sand | 250 ms | 352,844 B | 195,592 B | 湿粗沙和浅水溅起的声音 |
| stone | 190 ms | 268,172 B | 133,979 B | 石面运动鞋、混凝土地面的跑步声 |
| brick | 190 ms | 268,172 B | 143,885 B | 铺路砖、硬底触地 |
| wood | 170 ms | 239,948 B | 109,587 B | 木地板、轻鞋和木道共鸣 |
| dock_wood | 200 ms | 282,284 B | 128,709 B | 木平台和木桥 |
| rug | 190 ms | 268,172 B | 134,679 B | 地毯上的走路和跑步声 |
| mat | 200 ms | 282,284 B | 156,201 B | 地毯脚步叠加干草摩擦，模拟蔺草席 |
| tile | 190 ms | 268,172 B | 133,190 B | 轻鞋在瓷砖上的脚步 |
| snow | 260 ms | 366,956 B | 210,608 B | 粉雪、雪壳压碎和鞋底接触 |
| swim | 410 ms | 578,636 B | 324,607 B | 划水、溅水和水泡 |
| water_film | 160 ms | 112,940 B | 59,150 B | 浅水脚步中的水花 |
| foliage | 170 ms | 119,996 B | 66,120 B | 枝叶受到碰触时的摩擦 |

## 容器格式（`MVFS` v1 `.fstep`）与替换验收

- 容器头固定 20 字节（小端）：魔数 `MVFS`（4B）+ 版本 `1`（u16）+ 标志 `flags`（u16，bit 0 = 高低字节平面分离 16-bit 差分）+ `sample_rate`（u32 = 44100）+ `take_count`（u16 = 16 或 8）+ `reserved`（u16 = 0）+ `take_pcm_bytes`（u32）。
- 随后是 `take_count` 项 `(offset: u32, comp_size: u32)` 索引表与对应独立 Zstd-19 压缩块，运行时通过 `FileAccess.open` + `PackedByteArray.decompress(take_pcm_bytes, FileAccess.COMPRESSION_ZSTD)` 按单片段懒解码（单步冷解码 `< 1 ms`，桌面端支持后台非阻塞预热，Web 单线程 WASM 零 `WorkerThreadPool` 依赖），并通过 `valley/tools/build_web_pages.py` 的 `include_filter="*.mid,*.fstep"` 随 `.pck` 一并导出。

1. 编辑时可先解包为标准 44.1 kHz 单声道 PCM16 WAV：`python3 valley/tools/pack_footsteps_zstd.py --unpack --dst-dir /tmp/footsteps_wav`。同一文件内所有片段必须等长并做首尾淡化。
2. 替换后重新打包并清理 `.wav`/`.wav.import`（修改录音时同步更新 `pack_footsteps_zstd.py` 与 `isle_ambient_soundscape_check.gd` 中的 PCM16 SHA-256 清单）：
3. 在仓库根目录执行以下命令，核验 15 银行逐字节 SHA-256、步态切换、片段去重、响度、首尾、木板余音、雨天和花丛混音、游泳状态、空间声像与冷首步解码耗时门禁。

```sh
python3 valley/tools/pack_footsteps_zstd.py --verify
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
