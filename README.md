# Max 贴图重映射工具

## 工具定位

在 3ds Max 中把“贴图来源模型”的材质 BaseColor 重映射到“贴图接收模型”的已有 UV，输出新的 BaseColor PNG。来源模型提供正确表面颜色，接收模型提供最终 UV，并最终使用新贴图。

## 当前状态

- 版本：`1.1.0_max_native_rtt`
- Max 入口：`XxTools > 贴图重映射（Max）`
- 安装器：`DragToMax_Install_TextureRemap.ms`
- 实现方式：3ds Max 原生 `Projection` + Render To Texture，不依赖 Blender、FBX、PowerShell 或外部处理底座。
- 9 项静态契约测试通过，Max 2022 实机安装和运行时加载通过。
- 真实模型 RTT 验证未生成原始烘焙 PNG；当前状态为“原生结构完成，待修复 Max 2022 bake element 输出”，暂不可视为可用版本。

## 安装

1. 把 `DragToMax_Install_TextureRemap.ms` 拖入 3ds Max 2022，或通过 `Scripting > Run Script` 运行。
2. 在 `Customize User Interface` 的 `XxTools` 分类中添加 `贴图重映射（Max）`。

安装器会写入：

```text
scripts/XxTextureRemapMax/TextureRemapMaxRuntime.ms
scripts/startup/TextureRemapMaxStartup.ms
usermacros/XxTools-XxTextureRemapMax.mcr
```

## 使用

1. 选择外观正确且材质绑定 BaseColor 位图的模型，点击来源模型的 `设置当前选择`。
2. 选择最终需要新贴图、并已有 UV 的模型，点击接收模型的 `设置当前选择`。
3. 工具自动读取来源模型材质中的唯一 BaseColor，不需要重复选择源贴图。
4. 点击 `选择输出 PNG`，自由指定输出位置，不使用固定目录。
5. 默认不使用目标底图，未覆盖区域为 50% 灰色；需要保留已有图集时才启用自定义底图。
6. 设置分辨率、投射距离和边距，点击 `开始贴图重映射`。
7. 如启用材质回填，工具会在成功输出后把结果写入接收模型材质可识别的 BaseColor 或 Diffuse 贴图槽。

## 安全边界

- 来源模型和接收模型本体不增加投射修改器、不删除、不塌陷、不修改拓扑；原生 RTT 只操作临时副本。
- 临时对象无论成功或失败都会清理，并恢复渲染器、选择和静默模式等状态。
- 执行失败时不回填接收模型材质。
- 自动对齐只处理包围盒中心与等比缩放，不自动旋转。
- 当前版本只支持一张唯一来源 BaseColor；检测到多张时停止并提示。
- 来源位图磁盘文件缺失时可识别 Max 内存中的 `Bitmaptexture`，但真实 RTT 能否采样该缓存尚未验证通过。

## 当前阻塞

Max 2022 实机已进入原生 RTT 流程，但 `render rendertype:#bakeSelected` 没有生成 `DiffuseMap` 原始输出。需要优先使用磁盘文件存在的来源贴图复验，再检查 Max 2022 RTT 宏初始化、Bake Element 文件名刷新和渲染器/材质兼容性。

## 交接文档

`Max贴图重映射工具_详细交接说明_20260723.md`
