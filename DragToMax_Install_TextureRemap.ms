/*
Max Texture Remap Tool - Native RTT

Mapping direction:
source model material BaseColor -> source surface -> target model UV -> new PNG.

The tool uses temporary scene copies, Projection, and Render To Texture.
Original source/target geometry remains unchanged.
*/

global XxTRM_ShowDialog
global XxTRM_Version
global XxTRM_SourceNode
global XxTRM_TargetNode
global XxTRM_SourceTexturePath
global XxTRM_SourceTextureMap
global XxTRM_BaseAtlasPath
global XxTRM_OutputPath
global XxTRM_LastJobDir
global XxTRM_SilentInstall

XxTRM_Version = "1.1.0_max_native_rtt"
if XxTRM_SourceNode == undefined do XxTRM_SourceNode = undefined
if XxTRM_TargetNode == undefined do XxTRM_TargetNode = undefined
if XxTRM_SourceTexturePath == undefined do XxTRM_SourceTexturePath = ""
if XxTRM_SourceTextureMap == undefined do XxTRM_SourceTextureMap = undefined
if XxTRM_BaseAtlasPath == undefined do XxTRM_BaseAtlasPath = ""
if XxTRM_OutputPath == undefined do XxTRM_OutputPath = ""
if XxTRM_LastJobDir == undefined do XxTRM_LastJobDir = undefined
if XxTRM_SilentInstall == undefined do XxTRM_SilentInstall = false

fn XxTRM_Log message =
(
    format "[Max贴图重映射] %\n" message
)

fn XxTRM_InstallDir =
(
    getDir #userScripts + "\\XxTextureRemapMax"
)

fn XxTRM_StartupDir =
(
    local dir = undefined
    try(dir = getDir #userStartupScripts)catch()
    if dir == undefined do try(dir = getDir #startupScripts)catch()
    if dir == undefined do dir = getDir #userScripts + "\\startup"
    dir
)

fn XxTRM_EnsureDir dir =
(
    if not ((dotNetClass "System.IO.Directory").Exists dir) do makeDir dir all:true
)

fn XxTRM_ReadText filePath =
(
    local text = undefined
    try
    (
        text = (dotNetClass "System.IO.File").ReadAllText filePath (dotNetClass "System.Text.Encoding").UTF8
    )
    catch(text = undefined)
    text
)

fn XxTRM_WriteText filePath content useBom:false =
(
    local ok = false
    try
    (
        local dir = getFilenamePath filePath
        if dir != undefined and dir != "" do XxTRM_EnsureDir dir
        local encoding = dotNetObject "System.Text.UTF8Encoding" useBom
        (dotNetClass "System.IO.File").WriteAllText filePath content encoding
        ok = true
    )
    catch(ok = false)
    ok
)

fn XxTRM_IsGeometryNode node =
(
    node != undefined and isValidNode node and superclassof node == GeometryClass
)

fn XxTRM_Quote value =
(
    "\"" + value + "\""
)

fn XxTRM_NowStamp =
(
    (dotNetClass "System.DateTime").Now.ToString "yyyyMMdd_HHmmss_fff"
)

fn XxTRM_SafeName value =
(
    local text = value as string
    for token in #( "\\", "/", ":", "*", "?", "\"", "<", ">", "|", " " ) do text = substituteString text token "_"
    text
)

fn XxTRM_NormalizeBitmapPath value =
(
    local path = ""
    if value != undefined do try(path = value as string)catch(path = "")
    trimRight path " \t\r\n"
)

fn XxTRM_AddUniqueMap maps value =
(
    if value == undefined or not (isKindOf value Bitmaptexture) do return false
    local path = XxTRM_NormalizeBitmapPath value.filename
    if path == "" do return false
    local key = toLower path
    for existing in maps where toLower (XxTRM_NormalizeBitmapPath existing.filename) == key do return false
    append maps value
    true
)

fn XxTRM_CollectBitmapPaths value maps depth:0 =
(
    if value == undefined or depth > 10 do return maps

    try
    (
        if isKindOf value Bitmaptexture then
        (
            XxTRM_AddUniqueMap maps value
            return maps
        )
    )
    catch()

    local texCount = 0
    try(texCount = getNumSubTexmaps value)catch(texCount = 0)
    for index = 1 to texCount do
    (
        local tex = undefined
        try(tex = getSubTexmap value index)catch(tex = undefined)
        if tex != undefined do XxTRM_CollectBitmapPaths tex maps depth:(depth + 1)
    )

    local materialCount = 0
    try(materialCount = getNumSubMtls value)catch(materialCount = 0)
    for index = 1 to materialCount do
    (
        local subMaterial = undefined
        try(subMaterial = getSubMtl value index)catch(subMaterial = undefined)
        if subMaterial != undefined do XxTRM_CollectBitmapPaths subMaterial maps depth:(depth + 1)
    )
    maps
)

fn XxTRM_CollectPreferredBaseColorPaths material maps =
(
    if material == undefined do return maps
    local propertyNames = #(
        #base_color_map,
        #baseColorMap,
        #base_color_shader,
        #baseColor_shader,
        #diffuseMap,
        #albedoMap,
        #base_color_texture
    )
    for propertyName in propertyNames do
    (
        if isProperty material propertyName do
        (
            local value = undefined
            try(value = getProperty material propertyName)catch(value = undefined)
            if value != undefined do XxTRM_CollectBitmapPaths value maps
        )
    )

    local materialCount = 0
    try(materialCount = getNumSubMtls material)catch(materialCount = 0)
    for index = 1 to materialCount do
    (
        local subMaterial = undefined
        try(subMaterial = getSubMtl material index)catch(subMaterial = undefined)
        if subMaterial != undefined do XxTRM_CollectPreferredBaseColorPaths subMaterial maps
    )
    maps
)

fn XxTRM_FindSourceTexture node =
(
    if not (XxTRM_IsGeometryNode node) or node.material == undefined do return #("", "来源模型没有可读取的材质。")

    local maps = #()
    XxTRM_CollectPreferredBaseColorPaths node.material maps
    if maps.count == 0 do XxTRM_CollectBitmapPaths node.material maps

    if maps.count == 0 then
        #("", "来源模型材质中没有找到有效位图。")
    else if maps.count > 1 then
        #("", "来源模型检测到多个 BaseColor 位图，当前版本只支持一张来源贴图。")
    else
    (
        local path = XxTRM_NormalizeBitmapPath maps[1].filename
        local message = if doesFileExist path then "已从来源模型材质自动读取 BaseColor。" else "已读取来源模型内存中的 BaseColor；原磁盘文件缺失。"
        #(path, message, maps[1])
    )
)

fn XxTRM_SetSelectedAsSource =
(
    if selection.count != 1 do
    (
        messageBox "请选择一个贴图来源模型。" title:"Max贴图重映射"
        return false
    )
    if not (XxTRM_IsGeometryNode selection[1]) do
    (
        messageBox "贴图来源模型必须是几何体对象。" title:"Max贴图重映射"
        return false
    )

    local result = XxTRM_FindSourceTexture selection[1]
    if result[1] == "" do
    (
        messageBox result[2] title:"Max贴图重映射"
        return false
    )

    XxTRM_SourceNode = selection[1]
    XxTRM_SourceTexturePath = result[1]
    XxTRM_SourceTextureMap = result[3]
    true
)

fn XxTRM_SetSelectedAsTarget =
(
    if selection.count != 1 do
    (
        messageBox "请选择一个贴图接收模型。" title:"Max贴图重映射"
        return false
    )
    if not (XxTRM_IsGeometryNode selection[1]) do
    (
        messageBox "贴图接收模型必须是几何体对象。" title:"Max贴图重映射"
        return false
    )
    XxTRM_TargetNode = selection[1]
    true
)

fn XxTRM_NodeBounds node =
(
    local bounds = undefined
    try(bounds = nodeGetBoundingBox node (matrix3 1))catch(bounds = undefined)
    bounds
)

fn XxTRM_AlignSourceCopy sourceCopy targetCopy =
(
    local sourceBounds = XxTRM_NodeBounds sourceCopy
    local targetBounds = XxTRM_NodeBounds targetCopy
    if sourceBounds == undefined or targetBounds == undefined do return false

    local sourceSize = sourceBounds[2] - sourceBounds[1]
    local targetSize = targetBounds[2] - targetBounds[1]
    local sourceMax = amax sourceSize.x (amax sourceSize.y sourceSize.z)
    local targetMax = amax targetSize.x (amax targetSize.y targetSize.z)
    if sourceMax <= 0.000001 or targetMax <= 0.000001 do return false

    local uniformScale = targetMax / sourceMax
    scale sourceCopy [uniformScale, uniformScale, uniformScale]

    sourceBounds = XxTRM_NodeBounds sourceCopy
    targetBounds = XxTRM_NodeBounds targetCopy
    local sourceCenter = (sourceBounds[1] + sourceBounds[2]) * 0.5
    local targetCenter = (targetBounds[1] + targetBounds[2]) * 0.5
    move sourceCopy (targetCenter - sourceCenter)
    true
)

fn XxTRM_CreateSourceBakeMaterial sourceMap mapChannel =
(
    local bakeMap = undefined
    try(bakeMap = copy sourceMap)catch(bakeMap = sourceMap)
    local bakeMaterial = StandardMaterial name:"XxTRM_Temp_Source_Material"
    bakeMaterial.diffuse = white
    bakeMaterial.specularLevel = 0
    bakeMaterial.glossiness = 0
    bakeMaterial.selfIllumAmount = 100
    bakeMaterial.diffuseMap = bakeMap
    bakeMaterial.diffuseMapEnable = true
    bakeMaterial
)

fn XxTRM_ClearBakeElements bakeInterface =
(
    local count = 0
    try(count = bakeInterface.NumBakeElements())catch(count = 0)
    for index = count to 1 by -1 do try(bakeInterface.removeBakeElementByIndex index)catch()
)

fn XxTRM_ConfigureProjection tempSource tempTarget rayDistance mapChannel =
(
    local projectionModifier = Projection()
    projectionModifier.autoWrapAlwaysUpdate = false
    projectionModifier.ignoreBackfacing = false
    projectionModifier.mapChannel = mapChannel
    addModifier tempTarget projectionModifier
    projectionModifier.projectionModOps.AddObjectNode tempSource
    projectionModifier.projectionModOps.autowrapCage()
    projectionModifier.pushValue = rayDistance
    projectionModifier.displayCage = false

    local projectionInterface = tempTarget.INodeBakeProjProperties
    projectionInterface.enabled = true
    projectionInterface.projectionMod = projectionModifier
    projectionInterface.BakeObjectLevel = true
    projectionInterface.BakeSubObjLevels = false
    projectionInterface.useObjectBakeForMtl = true
    projectionInterface.useCage = true
    projectionInterface.rayOffset = rayDistance
    projectionInterface.warnRayMiss = false
    projectionInterface.rayMissColor = (color 128 128 128 0)
    projectionModifier
)

fn XxTRM_ConfigureBake tempTarget rawBakePath resolution margin mapChannel =
(
    local bakeInterface = tempTarget.INodeBakeProperties
    XxTRM_ClearBakeElements bakeInterface
    bakeInterface.bakeEnabled = true
    bakeInterface.bakeChannel = mapChannel
    bakeInterface.nDilations = margin

    local element = DiffuseMap()
    element.enabled = true
    element.elementName = "BaseColor"
    element.filename = rawBakePath
    element.backgroundColor = (color 128 128 128 0)
    element.autoSzOn = false
    element.outputSzX = resolution
    element.outputSzY = resolution
    bakeInterface.addBakeElement element
    element
)

fn XxTRM_CompositeBake rawBakePath outputPath resolution baseAtlasPath =
(
    if not (doesFileExist rawBakePath) do return false
    local success = false
    local canvas = undefined
    local graphics = undefined
    local baseImage = undefined
    local bakeImage = undefined
    try
    (
        local bitmapClass = dotNetClass "System.Drawing.Bitmap"
        local imageClass = dotNetClass "System.Drawing.Image"
        local graphicsClass = dotNetClass "System.Drawing.Graphics"
        local colorClass = dotNetClass "System.Drawing.Color"
        local rectangle = dotNetObject "System.Drawing.Rectangle" 0 0 resolution resolution

        canvas = dotNetObject "System.Drawing.Bitmap" resolution resolution
        graphics = graphicsClass.FromImage canvas
        graphics.Clear (colorClass.FromArgb 255 128 128 128)

        if baseAtlasPath != "" and doesFileExist baseAtlasPath do
        (
            baseImage = imageClass.FromFile baseAtlasPath
            graphics.DrawImage baseImage rectangle
            baseImage.Dispose()
            baseImage = undefined
        )

        bakeImage = imageClass.FromFile rawBakePath
        graphics.DrawImage bakeImage rectangle
        bakeImage.Dispose()
        bakeImage = undefined
        graphics.Dispose()
        graphics = undefined

        local fileClass = dotNetClass "System.IO.File"
        if fileClass.Exists outputPath do fileClass.Delete outputPath
        canvas.Save outputPath (dotNetClass "System.Drawing.Imaging.ImageFormat").Png
        canvas.Dispose()
        canvas = undefined
        success = doesFileExist outputPath
    )
    catch
    (
        try(if baseImage != undefined do baseImage.Dispose())catch()
        try(if bakeImage != undefined do bakeImage.Dispose())catch()
        try(if graphics != undefined do graphics.Dispose())catch()
        try(if canvas != undefined do canvas.Dispose())catch()
        success = false
    )
    success
)

fn XxTRM_SetMapProperty material propertyName bitmapMap =
(
    if material == undefined or not (isProperty material propertyName) do return false
    local ok = false
    try
    (
        setProperty material propertyName bitmapMap
        ok = true
    )
    catch(ok = false)
    ok
)

fn XxTRM_ApplyTextureToMaterial material bitmapPath =
(
    if material == undefined do return 0
    local assigned = 0
    local materialCount = 0
    try(materialCount = getNumSubMtls material)catch(materialCount = 0)
    if materialCount > 0 then
    (
        for index = 1 to materialCount do
        (
            local subMaterial = undefined
            try(subMaterial = getSubMtl material index)catch(subMaterial = undefined)
            assigned += XxTRM_ApplyTextureToMaterial subMaterial bitmapPath
        )
    )
    else
    (
        local bitmapMap = Bitmaptexture filename:bitmapPath
        local candidates = #(#base_color_map, #baseColorMap, #base_color_shader, #diffuseMap, #albedoMap)
        for propertyName in candidates while assigned == 0 do
        (
            if XxTRM_SetMapProperty material propertyName bitmapMap do assigned = 1
        )
        if assigned > 0 do try(showTextureMap material bitmapMap true)catch()
    )
    assigned
)

fn XxTRM_ApplyTextureToTarget target bitmapPath =
(
    if not (XxTRM_IsGeometryNode target) or not (doesFileExist bitmapPath) do return 0
    if target.material == undefined do target.material = StandardMaterial name:(target.name + "_Mapped")
    local assigned = XxTRM_ApplyTextureToMaterial target.material bitmapPath
    try(redrawViews())catch()
    assigned
)

fn XxTRM_OpenPath path =
(
    if path != undefined and path != "" do shellLaunch "explorer.exe" (XxTRM_Quote path)
)

fn XxTRM_RunMapping outputPath resolution rayDistance margin mapChannel autoAlign useBaseAtlas applyToMaterial =
(
    if not (XxTRM_IsGeometryNode XxTRM_SourceNode) do return "请先设置贴图来源模型。"
    if not (XxTRM_IsGeometryNode XxTRM_TargetNode) do return "请先设置贴图接收模型。"
    if XxTRM_SourceNode == XxTRM_TargetNode do return "贴图来源模型和接收模型不能是同一个对象。"

    local sourceResult = XxTRM_FindSourceTexture XxTRM_SourceNode
    if sourceResult[1] == "" do return sourceResult[2]
    XxTRM_SourceTexturePath = sourceResult[1]
    XxTRM_SourceTextureMap = sourceResult[3]

    if outputPath == "" do return "请先选择输出 PNG。"
    if toLower (getFilenameType outputPath) != ".png" do return "输出文件必须是 PNG。"
    if useBaseAtlas and (XxTRM_BaseAtlasPath == "" or not (doesFileExist XxTRM_BaseAtlasPath)) do return "已启用自定义底图，但底图文件无效。"

    local outputDir = getFilenamePath outputPath
    if outputDir == undefined or outputDir == "" do return "输出目录无效。"
    XxTRM_EnsureDir outputDir

    local jobId = "max_native_rtt_" + XxTRM_NowStamp()
    local jobDir = (getDir #temp) + "\\XxTextureRemapMax\\" + jobId
    XxTRM_EnsureDir jobDir
    XxTRM_LastJobDir = jobDir
    local rawBakePath = jobDir + "\\native_rtt_raw.png"
    local reportPath = jobDir + "\\native_rtt_report.txt"

    local oldSelection = selection as array
    local oldRenderer = renderers.current
    local oldSilentMode = setSilentMode true
    local tempSource = undefined
    local tempTarget = undefined
    local renderBitmap = undefined
    local success = false
    local errorMessage = ""

    try
    (
        with undo off
        (
            tempSource = copy XxTRM_SourceNode
            tempTarget = copy XxTRM_TargetNode
        )
        tempSource.name = uniqueName "XxTRM_TEMP_SOURCE"
        tempTarget.name = uniqueName "XxTRM_TEMP_TARGET"
        tempSource.isHidden = false
        tempTarget.isHidden = false
        tempSource.renderable = true
        tempTarget.renderable = true
        tempSource.material = XxTRM_CreateSourceBakeMaterial XxTRM_SourceTextureMap mapChannel

        if autoAlign do XxTRM_AlignSourceCopy tempSource tempTarget
        XxTRM_ConfigureProjection tempSource tempTarget rayDistance mapChannel
        XxTRM_ConfigureBake tempTarget rawBakePath resolution margin mapChannel

        renderers.current = Default_Scanline_Renderer()
        select tempTarget
        renderBitmap = bitmap resolution resolution color:(color 128 128 128 0)
        render rendertype:#bakeSelected frame:currentTime to:renderBitmap vfb:false cancelled:&success disableBitmapProxies:true
        close renderBitmap
        renderBitmap = undefined

        if doesFileExist rawBakePath then
        (
            local baseAtlas = if useBaseAtlas then XxTRM_BaseAtlasPath else ""
            success = XxTRM_CompositeBake rawBakePath outputPath resolution baseAtlas
            if not success do errorMessage = "原生 RTT 已生成临时贴图，但灰底/底图合成失败。"
        )
        else
        (
            success = false
            errorMessage = "Max 原生 RTT 未生成贴图，请增大投射距离并确认接收模型 UV 通道。"
        )
    )
    catch
    (
        success = false
        errorMessage = getCurrentException()
    )

    try(if renderBitmap != undefined do close renderBitmap)catch()
    try(setSilentMode oldSilentMode)catch()
    try(renderers.current = oldRenderer)catch()
    with undo off
    (
        try(if tempSource != undefined and isValidNode tempSource do delete tempSource)catch()
        try(if tempTarget != undefined and isValidNode tempTarget do delete tempTarget)catch()
    )
    try(if oldSelection.count > 0 then select oldSelection else clearSelection())catch()
    try(redrawViews())catch()

    XxTRM_WriteText reportPath (
        "version=" + XxTRM_Version + "\n" +
        "source=" + XxTRM_SourceNode.name + "\n" +
        "target=" + XxTRM_TargetNode.name + "\n" +
        "source_texture=" + XxTRM_SourceTexturePath + "\n" +
        "output=" + outputPath + "\n" +
        "success=" + (success as string) + "\n" +
        "error=" + errorMessage + "\n"
    )

    if not success do return ("映射失败，原模型未修改。\n" + errorMessage + "\n诊断: " + reportPath)

    local materialMessage = "未回填材质。"
    if applyToMaterial do
    (
        local assigned = XxTRM_ApplyTextureToTarget XxTRM_TargetNode outputPath
        materialMessage = if assigned > 0 then ("已回填 " + (assigned as string) + " 个材质 BaseColor。") else "输出成功，但目标材质没有可识别的 BaseColor 贴图槽。"
    )

    "映射完成（Max 原生 RTT）。\n来源: " + XxTRM_SourceNode.name +
    "\n接收: " + XxTRM_TargetNode.name +
    "\n来源 BaseColor: " + XxTRM_SourceTexturePath +
    "\n输出: " + outputPath +
    "\n" + materialMessage
)

fn XxTRM_ShowDialog =
(
    try(destroyDialog XxTRM_Rollout)catch()

    rollout XxTRM_Rollout ("Max贴图重映射 " + XxTRM_Version) width:570 height:590
    (
        groupBox directionGroup "映射方向" pos:[10,10] width:550 height:52
        label directionLabel "来源表面颜色 -> 接收模型 UV -> 新 BaseColor PNG；最终使用新贴图的是接收模型。" pos:[22,32] width:525 height:18

        groupBox objectGroup "对象" pos:[10,70] width:550 height:126
        label sourceLabel "贴图来源模型: 未设置" pos:[22,94] width:390 height:18
        button sourceButton "设置当前选择" pos:[430,88] width:112 height:26
        label targetLabel "贴图接收模型: 未设置" pos:[22,124] width:390 height:18
        button targetButton "设置当前选择" pos:[430,118] width:112 height:26
        editText sourceTextureText "自动读取 BaseColor" pos:[22,154] width:520 height:20 readOnly:true

        groupBox outputGroup "输出" pos:[10,204] width:550 height:110
        editText outputText "输出 PNG" pos:[22,228] width:400 height:20 readOnly:true
        button outputButton "选择输出 PNG" pos:[430,224] width:112 height:26
        checkbox useBaseCheck "使用自定义底图" pos:[22,260] width:130 height:20 checked:false
        editText baseText "底图" pos:[155,260] width:267 height:20 readOnly:true enabled:false
        button baseButton "选择底图" pos:[430,256] width:112 height:26 enabled:false
        label grayLabel "不启用自定义底图时，未烘焙区域默认使用 50% 灰底。" pos:[22,288] width:500 height:18

        groupBox optionGroup "Max 原生 RTT 参数" pos:[10,322] width:550 height:110
        dropdownList resolutionDrop "分辨率" items:#("1024", "2048", "4096") selection:2 pos:[22,346] width:135 height:42
        spinner raySpin "投射距离" range:[0.0001,100000,1.0] type:#float fieldwidth:70 pos:[180,346] width:140
        spinner marginSpin "边距" range:[0,128,16] type:#integer fieldwidth:50 pos:[340,346] width:105
        spinner channelSpin "UV 通道" range:[1,99,1] type:#integer fieldwidth:35 pos:[455,346] width:90
        checkbox alignCheck "自动对齐来源临时副本到接收临时副本（中心和等比缩放，不旋转）" pos:[22,382] width:430 height:20 checked:true
        checkbox applyCheck "输出后回填到接收模型材质" pos:[22,406] width:230 height:20 checked:true

        label nativeLabel "执行链路：临时副本 -> Projection -> Render To Texture；不启动外部程序。" pos:[20,444] width:530 height:18
        button runButton "开始 Max 原生贴图重映射" pos:[20,470] width:530 height:36
        button openJobButton "打开最近诊断目录" pos:[20,516] width:250 height:28
        button openOutputButton "打开输出目录" pos:[300,516] width:250 height:28
        editText statusText "" pos:[20,552] width:530 height:28 readOnly:true

        fn refreshObjectLabels =
        (
            sourceLabel.text = "贴图来源模型: " + (if XxTRM_IsGeometryNode XxTRM_SourceNode then XxTRM_SourceNode.name else "未设置")
            targetLabel.text = "贴图接收模型: " + (if XxTRM_IsGeometryNode XxTRM_TargetNode then XxTRM_TargetNode.name else "未设置")
            sourceTextureText.text = XxTRM_SourceTexturePath
        )

        on XxTRM_Rollout open do
        (
            outputText.text = XxTRM_OutputPath
            baseText.text = XxTRM_BaseAtlasPath
            statusText.text = "Max 原生 RTT；默认 50% 灰底。"
            refreshObjectLabels()
        )

        on sourceButton pressed do if XxTRM_SetSelectedAsSource() do refreshObjectLabels()
        on targetButton pressed do if XxTRM_SetSelectedAsTarget() do refreshObjectLabels()

        on outputButton pressed do
        (
            local suggestedName = if XxTRM_IsGeometryNode XxTRM_TargetNode then (XxTRM_SafeName XxTRM_TargetNode.name + "_BaseColor_Remapped.png") else "BaseColor_Remapped.png"
            local selected = getSaveFileName caption:"选择输出 PNG" filename:suggestedName types:"PNG (*.png)|*.png|"
            if selected != undefined do
            (
                if toLower (getFilenameType selected) != ".png" do selected += ".png"
                XxTRM_OutputPath = selected
                outputText.text = selected
            )
        )

        on useBaseCheck changed state do
        (
            baseText.enabled = state
            baseButton.enabled = state
        )

        on baseButton pressed do
        (
            local selected = getOpenFileName caption:"选择自定义目标底图" types:"图片 (*.png;*.jpg;*.jpeg;*.tga;*.tif;*.tiff)|*.png;*.jpg;*.jpeg;*.tga;*.tif;*.tiff|"
            if selected != undefined do
            (
                XxTRM_BaseAtlasPath = selected
                baseText.text = selected
            )
        )

        on runButton pressed do
        (
            local resolution = (resolutionDrop.items[resolutionDrop.selection]) as integer
            statusText.text = "正在执行 Max 原生 Projection + RTT..."
            local summary = XxTRM_RunMapping outputText.text resolution raySpin.value marginSpin.value channelSpin.value alignCheck.checked useBaseCheck.checked applyCheck.checked
            statusText.text = summary
            XxTRM_Log summary
        )

        on openJobButton pressed do
        (
            if XxTRM_LastJobDir != undefined then XxTRM_OpenPath XxTRM_LastJobDir else messageBox "还没有诊断目录。" title:"Max贴图重映射"
        )

        on openOutputButton pressed do
        (
            if XxTRM_OutputPath != "" then XxTRM_OpenPath (getFilenamePath XxTRM_OutputPath) else messageBox "还没有选择输出路径。" title:"Max贴图重映射"
        )
    )

    createDialog XxTRM_Rollout
)

macroScript XxTextureRemapMax
category:"XxTools"
toolTip:"贴图重映射（Max）"
buttonText:"贴图重映射（Max）"
(
    global XxTRM_ShowDialog
    on execute do
    (
        local runtimePath = getDir #userScripts + "\\XxTextureRemapMax\\TextureRemapMaxRuntime.ms"
        if XxTRM_ShowDialog == undefined and doesFileExist runtimePath do try(fileIn runtimePath)catch()
        if XxTRM_ShowDialog != undefined then XxTRM_ShowDialog() else messageBox "插件 runtime 未加载，请重新运行安装脚本。" title:"Max贴图重映射"
    )
)

fn XxTRM_BuildUserMacro runtimePath =
(
    local text = "macroScript XxTextureRemapMax\n"
    text += "category:\"XxTools\"\n"
    text += "toolTip:\"贴图重映射（Max）\"\n"
    text += "buttonText:\"贴图重映射（Max）\"\n"
    text += "(\n"
    text += "    global XxTRM_ShowDialog\n"
    text += "    on execute do\n"
    text += "    (\n"
    text += "        local runtimePath = @\"" + runtimePath + "\"\n"
    text += "        if XxTRM_ShowDialog == undefined and doesFileExist runtimePath do try(fileIn runtimePath)catch()\n"
    text += "        if XxTRM_ShowDialog != undefined then XxTRM_ShowDialog() else messageBox \"插件 runtime 未加载，请重新运行安装脚本。\" title:\"Max贴图重映射\"\n"
    text += "    )\n"
    text += ")\n"
    text
)

fn XxTRM_Install =
(
    local sourcePath = getSourceFileName()
    local installDir = XxTRM_InstallDir()
    local startupDir = XxTRM_StartupDir()
    XxTRM_EnsureDir installDir
    XxTRM_EnsureDir startupDir

    local runtimePath = installDir + "\\TextureRemapMaxRuntime.ms"
    local startupPath = startupDir + "\\TextureRemapMaxStartup.ms"
    local macroPath = getDir #userMacros + "\\XxTools-XxTextureRemapMax.mcr"
    local sourceText = XxTRM_ReadText sourcePath
    if sourceText == undefined do
    (
        messageBox "无法读取安装脚本。" title:"Max贴图重映射"
        return false
    )

    if not (XxTRM_WriteText runtimePath sourceText useBom:true) do return false
    local startup = "-- Auto-generated by Max Texture Remap Tool.\ntry(fileIn @\"" + runtimePath + "\")catch(format \"[MaxTextureRemap] startup failed\\n\")\n"
    XxTRM_WriteText startupPath startup
    XxTRM_WriteText macroPath (XxTRM_BuildUserMacro runtimePath) useBom:true

    try(fileIn runtimePath)catch()
    if not XxTRM_SilentInstall do
    (
        messageBox ("Max贴图重映射已安装。\n版本: " + XxTRM_Version + "\n入口: XxTools > 贴图重映射（Max）\n当前版本使用 Max 原生 Projection + RTT。") title:"Max贴图重映射"
    )
    true
)

currentSource = ""
try(currentSource = getSourceFileName())catch()
if not (matchPattern currentSource pattern:"*TextureRemapMaxRuntime.ms") do XxTRM_Install()
