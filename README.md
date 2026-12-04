# 绷铁遗器一键分解

Windows 简体中文客户端的遗器整理工具。按你勾选的五星角色使用 Fribbels 权重评分，低分自动解锁并标记弃置，分解由玩家确认。

**[下载 v1.6.9 测试版：EXE＋中文说明](https://github.com/piqiumanager/hsr-relic-manager/releases/download/v1.6.9/hsr-relic-manager-v1.6.9-windows.zip)** · [发布页](https://github.com/piqiumanager/hsr-relic-manager/releases/tag/v1.6.9)

ZIP 内只有 EXE 和说明，模型与 59 张官网角色立绘内置，无需 Python、Node 或另下素材。

![主界面，示例数据](docs/preview.png)

## 使用

1. 游戏使用 **1920×1080 客户区、简体中文、PC 键鼠模式**。
2. 在“账号角色”里按头像或名称勾选你拥有的五星，点击“保存选择”。可以搜索角色名。
3. 工具会自动载入最近保存的背包。首次使用或更换账号时，先回列车登录页，再在工具里点“快速读取背包”，最后回游戏点“开始游戏”。已有 Reliquary 背包 JSON 时，可从左下角导入并评分。
4. 在“低分弃置”点“弃置角色”，可以点“勾选欢愉”，再按阵容增减角色并保存。点“开始筛选并标记”。最后在游戏中自行确认分解。

![账号角色，模拟名单](docs/roster.png)

## 账号五星

头像随 EXE 提供，可离线显示。账号角色和弃置角色各自保存在本机。弃置角色从账号角色中勾选，强化使用账号角色名单。

已有当前账号的背包时，重新打开工具可以直接开始筛选或强化。任务会核对游戏里的 UID，确认账号一致后才操作遗器。

## 筛选与强化

- 未满级看平均满级潜力，**低于 80 标记弃置**；已锁定的先解锁，再核验标记。
- +15 看当前分，**低于 80 标记弃置，达到 80 保留**。
- 单独设置弃置角色后，未装备件按所选角色评分并标记。已装备的低分件留在评分明细中待复核。
- 每次强化到下一个 +3 节点后重新评分，掉分就停止消耗并标记，高分继续到 +15。非整档等级先补到下一节点。
- 只允许经验材料和未锁定、未装备的四星及以下遗器，禁止使用五星。

“快速读取背包”完成后可查看评分，游戏内标记和强化需要另外启动。标记或强化期间可按 F8 或点击“停止”。识别不清、材料不足或停止导致的未完成项目单独列出。

## 通用高速保护

目前仅保护风套 **晨昏交界的翔鹰** 的下列遗器：

- 速度主词条的鞋。
- 副速度 ≥10 的遗器。
- 未满级、已有速度副词条，且剩余强化仍可能达到副速度 10 的胚子。初始三词条会扣除解锁第四词条的一次机会；隐藏小数按保守上界处理。

保护优先于角色低分判断，评分和实际弃置执行都检查。普通低速风套继续按 80 分处理，其他套装没有额外豁免。受保护的未满级胚子单独列出，角色潜力不足时不自动花材料试速。已有弃置标记的高速件会提示先手动取消。

## 界面

背景每次启动随机更换，不连续重复，固定 82% 不透明度；已移除选图、换图和背景选择页。评分明细支持当前分、平均潜力和理论上限排序。

![评分排序，示例数据](docs/sorting.png)

## 验证与开发

本版覆盖简体中文截图识别、手动勾选五星、读取后开始筛选、3000 件背包、解锁弃置和逐档强化的离线验证。实际游戏操作待实机复测。 [验证记录](docs/VALIDATION.md)

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/prepare-ocr.ps1
node source/repack.mjs
node scripts/run-offline-tests.cjs --ocr --stress
# 界面测试使用静态模拟服务，所有游戏接口均被阻断，需 Playwright：
node scripts/run-offline-ui.cjs
powershell.exe -NoProfile -ExecutionPolicy Bypass -File desktop/build.ps1
```

本机数据在 %LOCALAPPDATA%\HSRRelicManager\data；名单为 account-roster.json，任务记录在 marker-runs。需要管理员权限及 WebView2 Runtime，截图与账号信息不上传。

AGPL-3.0；第三方依赖、官方图片和参考实现说明见 licenses。角色读取参考说明见 [ROSTER_PROVENANCE.json](source/ROSTER_PROVENANCE.json)。
