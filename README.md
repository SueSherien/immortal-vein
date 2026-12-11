# Immortal Vein（仙脉）

一个使用 **Godot 4.6（GDScript）** 制作的中式仙侠题材 **2D 种田 / 生活模拟** 游戏原型。

当前已跑通「时辰推进 → 种地 → 作物生长 → 收获 → 进背包」的核心闭环，其余系统（烹饪、家具、装饰、存档、联机等）仍在搭建中。

---

## 1. 运行环境

| 项目 | 说明 |
| --- | --- |
| 引擎 | Godot **4.6**（标准版即可，无需 .NET/Mono） |
| 语言 | 全部为 GDScript |
| 渲染 | Forward+（D3D12 / Vulkan 均可） |
| 分辨率 | 基准 960×540，整数缩放 + 保持宽度 |

运行步骤：

1. 用 Godot 4.6 打开本目录（含 `project.godot` 的根目录）。
2. 首次打开会重新导入 `assets/` 下的资源。
3. 按 F5 / F6 运行。当前可玩场景为 **`scenes/test/testworld/testworld.tscn`**。

> 注意：仓库不包含 `.godot/` 导入缓存（已在 `.gitignore` 中忽略），新环境首次打开需要等待资源导入完成。

---

## 2. 操作说明

| 按键 | 功能 |
| --- | --- |
| `W` / `A` / `S` / `D` | 八方向移动；装修编辑模式下移动视口 |
| `B` | 打开 / 关闭背包（打开背包时快捷栏隐藏） |
| `1` ~ `0` | 切换快捷栏选中格 |
| 鼠标左键 | 选中种子后种植；按住拖动可连续种植；装修编辑下铺设墙 / 地板 / 区域 / 装备，点击已放置物品可移动 |
| 鼠标右键 | 使用当前快捷栏物品；装修编辑下取消当前选中的物品（回到纯鼠标状态） |
| 鼠标中键 | 装修编辑下切换选中物品的镜像贴图（需在 `.tres` 配置 `mirroredTexture`） |
| `空格` (`ui_accept`) | 收获附近的成熟作物；靠近工具棚时进入装修编辑模式；客栈内靠近灶台 / 储物柜时交互 |
| 踩上红色区域 | 主地图房子前的 4×2 红色区域 → 进入客栈；客栈内红色入口 → 返回主地图 |
| `K` | 调试：快进 4 个时间步（半个时辰） |
| `L` | 调试：直接跳到下一天 |

背包内：左键拿起 / 放下整组，右键拿取一半或放下单个，同种物品可堆叠。

---

## 3. 目录结构

```
addons/war3tilemaplayer/   自研 War3 风格「角点地形混合」编辑器插件
addons/item_id_assigner/   自动分配 / 修复 itemId 的编辑器插件
assets/                    美术资源（buildings / characters / items / plants / tilesets / ui ...）
resources/                 数据资源（物品 / 可放置物 / 作物 / 装备）
  items/                   非放置类 ItemData（果实、工具、种子…）
  items/placeable_data.gd  可放置类 PlaceableData 脚本
  placeables/              可放置类 .tres（家具、装饰、植物…，含占地面积）
  plants/                  作物数据 PlantData
scenes/                    角色、组件、物件、测试场景
  characters/player/       玩家控制与组合换装
  components/              可拾取物等通用组件
  objects/                 炉灶、家具、作物、工具棚等场景物件
  test/testworld/          当前可玩的测试世界（含场景协调脚本）
  test/inside_inn/         客栈内部场景（建造玩法）
scripts/                   全局管理器（时间、农场、客栈、库存、场景路由）
tilesets/                  TileSet 资源（地形、表现高亮）
ui/                        游戏内 UI、主菜单、设置、背包/快捷栏格子
```

---

## 4. 核心系统

### 时间系统 `scripts/time_manager.gd`（Autoload: `TimeManager`）
- 每 15 秒推进 1 步，8 步 = 1 个时辰，约 2 分钟 / 时辰；一天 11 个时辰（寅时视为睡觉跳过），约 22 分钟 / 游戏日。
- 4 天 / 节气，25 个节气（24 节气 + 春节）/ 年。
- 通过信号解耦：`timeChanged`、`hourScrollStarted`、`dayEnded`。
- 存档接口 `saveGame()` 在每天结束时调用 `FarmManager.save_crops()` 持久化作物。

### 农场系统 `scripts/farm_manager.gd`（Autoload: `FarmManager`）
- 以 `cropMap: Vector2i -> CropData` 记录地块作物。
- 监听 `TimeManager.dayEnded` 推进生长，4 个生长阶段（贴图由 `PlantData` 横向 Atlas 自动切分）。
- 支持一次性收获与再生型作物；再生作物按 `regrowthDays` 计算再次成熟时间。
- `harvestCount` 控制单次收获数量；`witherAfterDays` 控制成熟后多少天枯萎（0 = 不枯萎）。
- 地形是否可种植读取瓦片自定义数据 `ground_type`（`dry_field` / `wet_field`）。
- 种植范围以玩家所在格为中心的 **菱形 3×3（等轴视角）**，共 9 格，模拟角色伸手可及。
- **持久化**：种植、收获、枯萎、每天结束都会写入 `user://farm_save.json`；
  启动时自动读取，进入农场场景后重新实例化作物节点。`FarmManager.reset()` 会同时删除存档。

### 库存系统 `scripts/inventory_manager.gd`（`class_name Inventory`）
- 60 格 `Resource`，挂载在玩家身上；快捷栏复用前 10 格，背包显示全部 60 格。
- 数据（`Slot`）与显示严格分离：UI 只通过 Inventory API 修改数据，格子按钮只负责发信号。
- 支持堆叠（`maxStack`）、交换、拿起 / 放下、对半拆分。

### 玩家 `scenes/characters/player/player.gd`
- 八方向移动 + 身体 / 头 / 眼睛 / 头发多图层组合换装。
- 种植高亮：范围高亮层 + 鼠标格子高亮层，连续种植时每格消耗 1 个种子。

### 自研地形插件 `addons/war3tilemaplayer/`
- 用 4 个 `TileMapLayer` 子层模拟《魔兽争霸 3》的角点地形过渡。
- 每个瓦片四角独立记录地形 ID，编辑器内提供地形树、圆形笔刷、按权重随机选瓦片、撤销 / 重做。
- 详见插件内 `plugin.gd` 与 `node.gd`。

### 客栈建造 `scenes/test/inside_inn/` + `scripts/inn_manager.gd`（Autoload: `InnManager`）
- **两种进入方式**：
  - 主地图上靠近 `tool_shed` 按空格 → **装修编辑模式**（没有角色，上帝视角）。
  - 主地图房子前的 4×2 红色区域 → **拜访模式**（操控角色进入客栈内部）。
- 装修编辑模式：
  - `WASD` 移动视口；鼠标左键按住连续铺地板 / 墙 / 区域 / 装备。
  - **鼠标右键**：取消当前选中的可放置物品，回到纯鼠标状态（不再用于删除）。
  - **鼠标中键**：选中可放置物品时切换镜像贴图；物品需在 `.tres` 中配置 `mirroredTexture`，
    未配置时中键无反应。移动中的物品也可以用中键整组切换。
  - **删除已改为专用按钮**：墙体 / 地板 / 区域划分在 DetailsPanel 中各有独立的删除按钮，
    勾选后左键点击（地板 / 区域按当前笔刷范围）才会删除对应内容。
  - `build_ui` 分类：墙体、地板、设备、装饰、**区域划分、厨房用品、经营用品**。
  - **地板**固定使用 `2×2` 笔刷，并按默认地板的 2 格网格对齐；拖拽铺设 / 拆除时步进也是 2×2，
    连续拖动会拼出整齐的 2×2 地板块。
  - **地板样式**：DetailsPanel 可选择「木地板」或「石板」两种样式；默认地板固定为木地板，
    新铺设的地板按当前选择的样式保存和绘制。已铺设的地板可以直接用另一种样式覆盖替换。
  - **区域划分**支持 `1×1 / 2×2 / 4×4` 三种笔刷（DetailsPanel 中选择）。
  - **区域划分**：在已有地板上刷蓝色厨房区 / 橙色经营区；区域层与区域高亮在「区域划分」下显示两种，
    在「厨房用品」下只显示厨房区，在「经营用品」下只显示经营区；其他分类和拜访模式下隐藏。
    区域写入布局存档并参与「恢复初始布局」。
  - **厨房用品**：灶台（Stove）、储物柜（Cupboard），只能放在蓝色厨房区。
  - **经营用品**：柜台（Counter）、桌子（table）、椅子（chair），只能放在橙色经营区。
  - **移动物品**：先右键取消当前物品选择，回到纯鼠标状态，再左键点击已放置的物品即可拿起；
    物品会跟随鼠标，DetailsPanel 变为「收纳 / 拆除」，点击拆除会移除该物品（收纳暂未开放）。
    拿起后再点击空地放下；按住拖拽铺设地板 / 区域时不会误拿沿途物品。
    移动 / 拆除完成后不会自动选中任何物品类型，保持纯鼠标状态。
  - **放置冲突**：已选中物品类型准备放置时，如果占地格上已有其他物品，格子会显示红色并禁止放置；
    此时点击不会移动已有物品，需要先右键取消选择再点击物品进行移动。
  - **黑色无地板区域**不能放置墙体、区域或物品；地板只能从已有地板向外连接铺设。
  - **桌子 / 椅子组合**：2×2 桌子会生成 4×4 独占 ZOC（四周各扩 1 格）。
    ZOC 内只能放椅子；普通 2×1 椅子沿桌子的**上 / 下两条相对边**放置，
    镜像后的 1×2 椅子沿**左 / 右两条相对边**放置；
    每张桌子最多 2 把椅子，必须分别位于相对的两条边（不能同侧）。
    点击桌子会连同组合中的椅子一起移动；点击椅子会把椅子从组合中拆出单独移动。
    放置桌子时 ZOC 内不能有任何物品（包括已放置的椅子）。
  - `build_ui` 提供「保存布局 / 恢复初始布局 / 退出建造模式」三个主控按钮。
  - 「保存布局」写入 `user://inn_layout.json`（地板、墙、区域、装备类型）；「恢复初始布局」回到本次进入编辑时的布局。
  - 拜访模式进入的是编辑器里保存 / 当前内存中的布局。
- 客栈内固定 4×2 黄色默认地板与 4×2 红色入口；入口不可编辑，踩上去返回主地图。
- 蓝色可建造区域 24×24 格，玩家最多额外铺设 **500** 块地板，UI 实时显示剩余数量。
- 新地板必须与已有地板（最终与黄色默认地板）四邻相接，避免出现悬空的地板。
- 每铺一块地板，外圈自动生成一圈围墙：背面（屏幕上方）为高墙，正面与内部为矮墙。
  围墙只补齐地板**凸出的外拐角**；凹角 / 不规则缺口不会向外再加一层墙，避免出现两层相邻的墙。
  房间内部的空洞（四周被地板围住）会生成矮墙，并且同样只有一层。
  如果一面高墙的正后方（屏幕上方）有地板或矮墙会被它挡住，这面高墙会自动降为矮墙
  （等轴测视角的切开处理），避免高墙遮挡矮墙或挡住室内。
- 场景节点：`TileMap/InsideGround`（War3 地面层，木地板地形 4）绘制地板，
  `TileMap/KitchenZone` / `OperatingZone`（区域瓦片）绘制逻辑区域，
  `Walls` 下按格生成墙贴图（`original_tileset.tres`，高墙 / 矮墙），
  与 `Objects`、`Player` 一起参与 Y 排序，保证物品、玩家与墙的前后遮挡正确；
  `WallCollision` 负责逐格菱形碰撞。

**坐标约定（等轴测 / 菱形网格）**：本项目所有 `(x, y)` 都是菱形地图格坐标，不是屏幕像素：
- `x` 轴 = 红色方向 = 屏幕右下（+1 格 ≈ 屏幕 `(16, 8)`）；
- `y` 轴 = 蓝色方向 = 屏幕左下（+1 格 ≈ 屏幕 `(-16, 8)`）。
- 因此「上方 / 背面」是 `x` 或 `y` 变小。
- `custom_tilesets.tres` / `original_tileset.tres` 本身使用 Godot 默认的 `STACKED` 布局，
  所以数据层统一用菱形坐标，绘制时通过 `InnManager.diamond_to_map_cell()` /
  `map_cell_to_diamond()` 与 TileMapLayer 格子坐标互转。
- 设计文档中的图示：黄色 `x∈[5,8], y∈[0,1]`，红色入口 `x∈[5,8], y∈[2,3]`，
  蓝色区域在黄色地板的 `-y` 一侧。

### 物品组织架构（可放置 / 非放置）
- 所有物品都继承 `ItemData`（`resources/items/item_data.gd`）：`itemId`、`itemName`、`itemTexture`、
  `maxStack`、`kind`（FOOD / TOOL / SEED / MATERIAL …）等基础字段。
- **非放置类**：直接使用 `ItemData`，放在 `resources/items/`，例如果实、工具、种子。
- **可放置类**：使用 `PlaceableData`（继承 `ItemData`），放在 `resources/placeables/`。
  额外字段：
  - `scene`：放置时实例化的场景（**`.tscn` 需要保留**，负责贴图、脚本、交互表现；
    `.tres` 只是数据配置，不包含美术细节）；
  - `category`：厨房用品 / 经营用品；
  - `requiredZone`：不限 / 厨房区 / 经营区；
  - `footprint: Vector2i`：**占地面积（菱形格，手动填写）**；
  - `visualOffset`：贴图相对占地前角的像素微调；
  - `storageType` / `storageCapacity`：储物类装备的属性与容量。
- 占地约定：锚点 = 占地范围的「后角」格（min x, min y），实际覆盖
  `anchor + (0..footprint.x-1, 0..footprint.y-1)`；放置时整个范围都必须有地板、
  不与已有物品重叠，并且满足区域要求。拆除时点击占地内任意一格都会移除整个物品。
- 碰撞：由 `footprint` 自动生成，每个占地格一个菱形碰撞体；
  场景自带的 `CollisionShape2D` / `CollisionPolygon2D` 会被移除，footprint 是唯一权威。
- 贴图默认对齐：按素材的**可见像素范围**计算，水平中心对齐占地范围外接框中心，
  最底部对齐占地范围前角格的底顶点；个别素材需要微调时再设置 `visualOffset`。
- 编辑模式放置：鼠标所在格视为占地范围的**中心格**，反推后角锚点；
  悬停时显示半透明的真实贴图 ghost + 整个占地范围的高亮。
- 现有数据：Stove 4×2、Counter 4×4、Cupboard 2×1、Table 2×2、Chair 2×1。

### 客栈装备与储物（`resources/placeables/`、`scenes/objects/equipment/`）
- 每类装备由 `PlaceableData` 资源描述：id、名称、图标、场景、所属分类、允许区域、占地、
  储物类型（`storageType`）与容量（`storageCapacity`）。未来同类箱子更换外观 / 名称或调整容量，
  只需新增 / 修改对应 `.tres`，不需要改 UI 和交互逻辑。
- 灶台 `Stove`、储物柜 `Cupboard`（Storage Cabinet）只能放在蓝色厨房区；
  柜台 `Counter`、桌子 `table`、椅子 `chair` 只能放在橙色经营区。
- 拜访模式下靠近灶台 / 储物柜按空格：
  - 储物柜打开 `cupboard_ui`（参考 BagUI 样式）：上方为柜内库存，下方为玩家背包，
    左键整组移动、右键移动一半；不同柜子的库存互不互通。
  - 灶台打开 `stove_ui`：`InventoryPanel` 汇总显示蓝色厨房区内所有储物柜的库存，
    同种物品跨柜子合并到一格并累加数量（超过 99 显示 `99+`），供后续烹饪使用；
    打开 UI 时冻结角色移动，点击「退出灶台」或 Esc 关闭。
- 储物柜库存按柜子容量创建（`InnManager.storage_inventories`）；当前布局存档只保存
  地板 / 墙 / 区域 / 可放置物品类型，柜内物品为本次运行的会话数据。

---

## 5. 架构约定（重要）

为避免早期版本中「按节点名 / 递归扫描场景树」带来的脆弱耦合，当前采用 **场景显式注入** 的方式装配引用：

- `FarmManager` 不再自行扫描场景树。由游戏场景根脚本 **显式调用**
  `FarmManager.configure(plantable_layers, crops_container)` 注入地形层与作物容器。
  重新进入场景时 `configure()` 不会清空作物，而是把已有作物重新挂到新容器上；
  离开种田场景（如进入客栈）时调用 `FarmManager.detach()` 只清引用、保留数据。
- 世界侧的高亮图层由场景协调器交给玩家：
  `player.configure_highlight_layers(highlight, range_highlight)`。
- 收获提示 `HarvestPrompt` 由玩家用已有引用配置：
  `harvest_prompt.configure(player, reference_layer)`。
- 只有一个场景使用某个全局管理器时，由该场景负责装配；`FarmManager.is_configured` 可用于判断是否已经注入。

参考实现：`scenes/test/testworld/testworld.gd`。

**新增地图 / 场景时**：要么在该场景根脚本中调用上述 `configure(...)`，要么沿用 `testworld.gd` 的装配方式。

---

## 6. 数据驱动：如何新增物品 / 作物

### 新增非放置类物品（果实、工具、种子…）
1. 在 `resources/items/` 新建 `ItemData` 资源：
   - `itemId`：**无需手动填写**，编辑器插件会自动分配唯一 ID（见下节）；
   - `itemName`、`itemTexture`（建议用 `AtlasTexture` 从图集裁切）、
     `maxStack`、`kind`（FOOD / TOOL / SEED / MATERIAL…）。
2. （可选）种子物品把 `plantData` 指向作物数据。

### 新增可放置物品（家具、装饰、植物…）
1. 准备放置时实例化的场景（例如 `scenes/objects/equipment/...`），根节点建议用 `StaticBody2D`。
2. 在 `resources/placeables/` 新建 `PlaceableData` 资源：
   - `itemId`：**无需手动填写**，编辑器插件会自动分配唯一 ID（见下节）；
   - `itemName`、`itemTexture`、`scene`；
   - `category`（厨房用品 / 经营用品）、`requiredZone`（不限 / 厨房区 / 经营区）；
   - `footprint`：**手动填写占地面积**（菱形格数，x 向右下、y 向左下）；
   - `visualOffset`：贴图相对占地前角的像素微调；
   - `mirroredTexture`：可选，美术导出的镜像贴图；编辑时中键切换，留空则中键无反应；
   - `useSceneCollision`：默认 `false`，按 `footprint` 自动生成碰撞；设为 `true` 时使用场景里手写的碰撞；
   - 储物类填写 `storageType`（如 `Storage Cabinet`）与 `storageCapacity`。
3. 无需登记：`InnManager` 会自动扫描 `resources/placeables/` 下的所有 `.tres`。
4. 占地规则：锚点为占地后角，实际覆盖 `anchor + (0..footprint-1)`；整个范围必须有地板、
   满足区域要求且不与其它物品重叠。

### itemId 自动分配
编辑器插件 `addons/item_id_assigner` 会自动维护唯一 `itemId`：

- 扫描 `resources/items/` 与 `resources/placeables/`；
- **保留**已有唯一且在合法范围内的 ID（不破坏旧存档）；
- 只修复缺失、越界、重复的 ID，自动分配最小可用值；
- 物品使用 `1–99`，可放置物品使用 `101–999`；
- 新建 / 保存 `.tres` 后自动触发；
- 也可以手动执行：`Project > Tools > 自动分配物品 ID`。

运行时 `InnManager` 还会检测 `PlaceableData` 的重复 ID 并打印警告。

> 当前仍保留数字 `itemId` 以兼容存档；如果以后想彻底去掉数字 ID，可以把存档改为保存资源路径，
> 但需要同时迁移 `inn_layout.json` 和所有按 ID 查找的逻辑。

### 调整已有物品的属性（tscn / tres 分工）
| 要修改的内容 | 位置 | 说明 |
| --- | --- | --- |
| 世界内贴图、精灵偏移、动画、节点结构、交互脚本 | `.tscn` | 改对应物品场景的 `Sprite2D` / `AnimatedSprite2D`；这是实际显示在客栈里的贴图 |
| UI 图标 | `.tres` 的 `itemTexture` | 只影响 DetailsPanel / 背包等界面按钮图标 |
| 镜像贴图 | `.tres` 的 `mirroredTexture` | 美术单独导出的镜像版本；中键切换时替换贴图，不能用 `flip_h`。镜像时占地会同步沿屏幕水平翻转（菱形坐标 x / y 互换），占用格与碰撞一起镜像 |
| `itemId` / 名称 / 分类 / 区域 / 桌子椅子角色 / 占地 / 储物容量 | `.tres` | 纯数据属性 |
| 贴图像素微调 | `.tres` 的 `visualOffset` | 相对占地前角格的像素偏移 |
| 自动碰撞 | `.tres` 的 `footprint` | 默认每格生成一个菱形碰撞体，与占地完全一致 |
| 手写精确碰撞 | `.tscn` 的 `CollisionPolygon2D` / `CollisionShape2D` + `.tres` 的 `useSceneCollision = true` | 大型物品需要非规则碰撞时使用 |

**碰撞规则：**
- 默认 `useSceneCollision = false`：场景里的 `CollisionPolygon2D` / `CollisionShape2D` 会被移除，
  按 `footprint` 自动生成碰撞。只改 `footprint` 就能调整碰撞格数。
- 需要手动微调时：
  1. 在 `.tres` 勾选 `useSceneCollision = true`；
  2. 在 `.tscn` 里编辑根节点下的 `CollisionPolygon2D`（或 `CollisionShape2D`）；
  3. 运行时保留该碰撞，不再自动生成，也不会被 `_strip_collision_shapes()` 删除。
- 修改 `.tscn` / `.tres` 后需要重新进入场景或重启游戏，已实例化的旧物品节点不会自动刷新碰撞。

**注意：** `itemTexture` 是界面图标，不是世界内贴图；世界内贴图以 `.tscn` 的精灵为准。
如果需要镜像版本，请同时更新 `.tres` 的 `mirroredTexture`。

**关于 AtlasTexture：** 一个 `AtlasTexture` 的 `atlas` 必须直接指向原始图集 PNG，
`region` 填这张原始图集里的像素矩形。不要把 `atlas` 再设成另一个 `AtlasTexture`
（嵌套 AtlasTexture 会让外层 `region` 相对内层裁剪后的尺寸计算，导致贴图错位、空白或采样到错误区域）。

### 新增作物
1. 在 `resources/plants/` 新建 `PlantData` 资源：
   - `growthTexture`：完整的生长图集，**横向固定 4 列**（4 个生长阶段）；
   - `frameHeight`：每一行的像素高度；脚本会自动按 `图集高度 / frameHeight` 计算行数；
   - `rowIndex`：该植物实际使用的行号（0 = 第一行），脚本自动把这一行切成 4 帧；
   - `growthDays`：从第 0 阶段长到成熟的天数；
   - `growthMultiplier`：每天推进的生长进度（默认 1）；
   - `harvestType`：`ONE_TIME`（一次性）或 `REGROW`（再生）；
   - `regrowthDays`：再生作物收获后再次成熟需要的天数；
   - `harvestItem` / `harvestCount`：收获产物与单次数量；
   - `witherAfterDays`：成熟后多少天枯萎（0 = 不枯萎），配合 `witheredTexture`；
   - `yOffset`：贴图显示微调。
2. 把种子物品放进玩家库存 / 快捷栏即可在地块上种植；作物会自动保存到 `user://farm_save.json`。

> 示例：`crop_3.png` 为 128×336，`frameHeight = 48` 时自动得到 7 行；
> 其中葱使用第 3 行（`rowIndex = 2`），脚本自动切成 4 个生长阶段。

> 字段定义见 `resources/items/item_data.gd`、`resources/items/placeable_data.gd`、`resources/plants/plant_data.gd`。

---

## 7. 已知限制 / 待办

- **存档 / 读档未实现**：`TimeManager.saveGame()` 为空；主菜单的存档槽逻辑尚未接入。
- 客栈布局存档（`user://inn_layout.json`）只保存地板 / 墙 / 区域 / 装备类型；
  储物柜内的物品目前只保留在本次运行内存中。
- 烹饪逻辑尚未实现：`stove_ui` 只负责打开 / 关闭与汇总显示库存，配方、制作、产出待接入。
- 家具、装饰放置等场景已存在但缺少逻辑。
- `useItem` 目前对任意物品都「消耗 1 个」，尚未区分消耗品 / 工具 / 种子。
- 联机按钮暂时禁用。
- `scenes/objects/furniture/chair/chair.tscn` 引用的贴图 `assets/objects/chair.png` 尚不存在（该场景目前未被使用）。
- `project.godot` 中保留了一段无实际用途的 `[dotnet]` 配置（项目实际为纯 GDScript）。

---

## 8. 代码规范约定

- 数据（`Resource`）/ 逻辑（Manager）/ 表现（UI、节点）分层，避免相互直接持有内部状态。
- 管理器之间优先通过 **信号** 通信；UI 通过 API + 信号刷新。
- 场景内引用使用显式 `@onready` 节点路径或构造注入，**不要**再用 `get_tree().current_scene` + `find_child("...")` 按名字查找。
- GDScript 使用 Tab 缩进（与 `.editorconfig` 保持一致），中文注释保留。
