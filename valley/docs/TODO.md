# MaiValley 待办

2026-12-20 · 来自 2026-12-20 的文档同步审计，以 `cab1dc2` 为准。行号会随改动漂移，按函数名查找。完成后删掉对应条目，必要时同步[实现进度](acnh_phase_progress.md)。

## 违反现有规则

- [ ] **房间总灯先改画面再保存。** `isle_kernel.gd` 中切换总灯时先调用 `interior_stage.toggle_ceiling_light()`（`isle_interior_stage.gd` `toggle_ceiling_light`），它已经改写 `home.rooms[*].ceiling_light_on`、播放音效并刷新灯光，之后才 `session.commit_op("player", "toggle_ceiling_light", …)`。只读存档下画面同样会变。应改为先提交，成功后再刷新画面，和台灯、壁炉的开关一致。
- [ ] **选址横幅写了操作提示句。** `isle_kernel.gd` 搭档小屋和帐篷选址的 `banner_txt` 含「[左键] 放下 [WASD] 移镜头 [右键] 取消」，违反 AGENTS.md 的「ZERO instructional helper sentences」。存档管理空状态「点左下「新建家园」登记出发船票…」（`isle_save_manager_modal.gd`）同理。改成图标或键帽，不写句子。

## 缺陷

- [ ] **存档三槽全满时导入或从备份恢复会写进隐藏槽。** `isle_save.gd` 的 `alloc_new_slot_id` 在三槽全满时返回空串，`_sanitize_slot` 把空串变成 `"default"`，结果写进选档页看不到的 `default` 槽。应在导入和恢复前检查空槽，满了就拒绝并提示。
- [ ] **网页端相册导出拿不到文件。** `isle_photo_album_modal.gd` `_request_export_selected_photo` 在没有原生文件对话框时退回写 `<图片>/MaiValley/…png`。网页端这是浏览器虚拟文件系统，玩家拿不到文件，界面却提示成功。网页端应改用 `JavaScriptBridge.download_buffer` 触发下载，或隐藏导出按钮。
- [ ] **85ffddc 时期的 `homestead_N` 存档不会出现在选档页。** 现在只列 `slot_1`–`slot_3`，旧的 `default` 会迁移，`homestead_N` 不会。需要迁移或提供导入入口。

## 测试与清理

- [ ] `isle_m2_activities_check.gd` 仍在测已下线的气球和弹弓，需要删掉这些用例并更新断言数。
- [ ] `items_core.json` 仍保留 `tool_slingshot`、`tool_golden_slingshot`，只靠代码中的下线列表屏蔽。确认旧档迁移后可以删除条目。
- [ ] `isle_save_system_check.gd` 没有覆盖 3 槽上限、满槽行为和合并写盘。
- [ ] 纯界面商店、访客、演出、咖啡角弹窗（`isle_shop_modal.gd`、`isle_visitor_modal.gd`、`isle_concert_modal.gd`、`isle_cafe_modal.gd`）已不挂载，文件仍在。决定删除还是保留。
- [ ] 角色 2D 立绘已不渲染，`lint_valley_contracts.py` 的 M3 门禁和 `character_validator.gd` 仍在校验它。决定降级为兼容检查还是移除。
