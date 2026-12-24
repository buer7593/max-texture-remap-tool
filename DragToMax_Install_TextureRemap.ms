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
global XxTRM_SourceTextureTiles
global XxTRM_BaseAtlasPath
global XxTRM_OutputPath
global XxTRM_LastJobDir
global XxTRM_SilentInstall
global XxTRM_LibraryOnly
global XxTRM_CompositeError
global XxTRM_SkippedTargetFaces
global XxTRM_SkippedSourceFaces
global XxTRM_UseNearestSurface
global XxTRM_PreserveSourceAlpha
global XxTRM_ActiveJobDir
global XxTRM_TempRgbFiles
global XxTRM_PublicRoot = (try(getFilenamePath (getSourceFileName()))catch(""))
global XxTRM_TgaMergeScriptPath

XxTRM_Version = "1.4.12_face_correspondence"
if XxTRM_SourceNode == undefined do XxTRM_SourceNode = undefined
if XxTRM_TargetNode == undefined do XxTRM_TargetNode = undefined
if XxTRM_SourceTexturePath == undefined do XxTRM_SourceTexturePath = ""
if XxTRM_SourceTextureMap == undefined do XxTRM_SourceTextureMap = undefined
if XxTRM_SourceTextureTiles == undefined do XxTRM_SourceTextureTiles = #()
if XxTRM_SkippedTargetFaces == undefined do XxTRM_SkippedTargetFaces = #()
if XxTRM_SkippedSourceFaces == undefined do XxTRM_SkippedSourceFaces = #()
if XxTRM_UseNearestSurface == undefined do XxTRM_UseNearestSurface = true
if XxTRM_PreserveSourceAlpha == undefined do XxTRM_PreserveSourceAlpha = false
if XxTRM_BaseAtlasPath == undefined do XxTRM_BaseAtlasPath = ""
if XxTRM_OutputPath == undefined do XxTRM_OutputPath = ""
if XxTRM_LastJobDir == undefined do XxTRM_LastJobDir = undefined
if XxTRM_ActiveJobDir == undefined do XxTRM_ActiveJobDir = ""
if XxTRM_TempRgbFiles == undefined do XxTRM_TempRgbFiles = #()
if XxTRM_TgaMergeScriptPath == undefined do XxTRM_TgaMergeScriptPath = (getDir #userScripts + "\\XxTextureRemapMax\\merge_rgba_tga.py")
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

-- Max's DiffuseMap RTT composites a bitmap's alpha into RGB.  Build opaque
-- true-color inputs for two independent passes so RGB and Alpha never affect
-- each other before the final channel merge.
fn XxTRM_PrepareChannelBitmap sourcePath alphaPass:false =
(
    local ext = toLower (getFilenameType sourcePath)
    if ext != ".tga" and ext != ".tif" and ext != ".tiff" do return sourcePath
    if XxTRM_ActiveJobDir == undefined or XxTRM_ActiveJobDir == "" do throw "通道临时贴图目录未初始化。"
    local passName = if alphaPass then "alpha24_" else "rgb24_"
    local tempPath = XxTRM_ActiveJobDir + "\\source_" + passName + (XxTRM_SafeName (getFilenameFile sourcePath)) + ".png"
    if doesFileExist tempPath do deleteFile tempPath
    local oldPngType = pngio.getType()
    local oldPngAlpha = pngio.getAlpha()
    local sourceBitmap = undefined
    local rgbBitmap = undefined
    local rgbError = undefined
    try
    (
        pngio.setType #true24
        pngio.setAlpha false
        sourceBitmap = openBitmap sourcePath gamma:#default
        rgbBitmap = bitmap sourceBitmap.width sourceBitmap.height filename:tempPath color:(color 0 0 0 255)
        for y = 0 to (sourceBitmap.height - 1) do
        (
            local row = getPixels sourceBitmap [0,y] sourceBitmap.width linear:false
            local rgbRow = if alphaPass then
                (for c in row collect (color c.a c.a c.a 255))
            else
                (for c in row collect (color c.r c.g c.b 255))
            setPixels rgbBitmap [0,y] rgbRow
        )
        save rgbBitmap quiet:true
        close sourceBitmap
        sourceBitmap = undefined
        close rgbBitmap
        rgbBitmap = undefined
        if not (doesFileExist tempPath) do throw "RGB 临时贴图未生成。"
        append XxTRM_TempRgbFiles tempPath
    )
    catch
    (
        rgbError = getCurrentException()
        try(if sourceBitmap != undefined do close sourceBitmap)catch()
        try(if rgbBitmap != undefined do close rgbBitmap)catch()
        try(if doesFileExist tempPath do deleteFile tempPath)catch()
        try(pngio.setType oldPngType)catch()
        try(pngio.setAlpha oldPngAlpha)catch()
    )
    if rgbError != undefined do throw rgbError
    try(pngio.setType oldPngType)catch()
    try(pngio.setAlpha oldPngAlpha)catch()
    tempPath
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

fn XxTRM_ParseUdimLabel path =
(
    local text = XxTRM_NormalizeBitmapPath path
    -- Parse only the filename. Folder names may contain years such as 2026,
    -- which are not UDIM labels and must never win over _1001/_1002 in the
    -- bitmap filename.
    local fileText = getFilenameFile text
    -- Generated asset UUIDs contain numeric groups which are not tile labels.
    local uuidPattern = dotNetObject "System.Text.RegularExpressions.Regex" "(?i)[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
    fileText = uuidPattern.Replace fileText "uuid"
    local re = dotNetObject "System.Text.RegularExpressions.Regex" "(^|[^0-9])([1-9][0-9]{3})(?=($|[^0-9]))"
    local match = undefined
    try(match = re.Match fileText)catch(match = undefined)
    if match == undefined or not match.Success then 0 else (match.Groups.Item[2].Value as integer)
)

fn XxTRM_UdimToTile label =
(
    if label < 1001 do return undefined
    local n = label - 1001
    #(mod n 10, floor (n / 10.0) as integer)
)

fn XxTRM_SourceMapRecord bitmap =
(
    local path = XxTRM_NormalizeBitmapPath bitmap.filename
    local label = XxTRM_ParseUdimLabel path
    local token = ""
    local lower = toLower path
    if findString lower "<udim>" != undefined do token = "<UDIM>"
    if findString lower "####" != undefined do token = "####"
    #(label, path, bitmap, token)
)

fn XxTRM_SourceRecordsHaveAlpha records =
(
    for record in records do
    (
        local ext = toLower (getFilenameType record[2])
        if ext == ".tga" or ext == ".tif" or ext == ".tiff" do return true
    )
    false
)

fn XxTRM_ResolveSourceMapForTile records tile =
(
    local label = (XxTRM_TileLabel tile) as integer
    for record in records where record[1] == label do return record
    for record in records where record[4] != "" do
    (
        local candidate = substituteString record[2] record[4] (label as string)
        if doesFileExist candidate do
        (
            local map = Bitmaptexture filename:candidate
            return #(label, candidate, map, record[4])
        )
    )
    undefined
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
    else
    (
        local records = #()
        for map in maps do append records (XxTRM_SourceMapRecord map)
        -- A single unnumbered bitmap is the ordinary 0-1 source, not a
        -- missing UDIM. Do not apply this fallback to tokens or multiple maps.
        if records.count == 1 and records[1][1] == 0 and records[1][4] == "" do records[1][1] = 1001
        local unresolved = #()
        for record in records where record[1] == 0 and record[4] == "" do append unresolved record[2]
        if unresolved.count > 0 and records.count > 1 then
            #("", "检测到多个来源 BaseColor，但无法从文件名解析 UDIM 编号。请使用 .1001、.1002 或 <UDIM> 命名。")
        else
        (
            local path = XxTRM_NormalizeBitmapPath maps[1].filename
            local message = if records.count > 1 then ("已读取来源模型的 " + (records.count as string) + " 个 UDIM BaseColor。") else (if doesFileExist path then "已从来源模型材质自动读取 BaseColor。" else "已读取来源模型内存中的 BaseColor；原磁盘文件缺失。")
            XxTRM_SourceTextureTiles = records
            #(path, message, maps[1], records)
        )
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

-- Keep this helper above every caller so a cold Max start does not depend on
-- a stale function left in the previous session's global namespace.
fn XxTRM_TileLabel tile =
(
    if tile[1] >= 0 and tile[1] <= 9 and tile[2] >= 0 then
        ((1001 + tile[1] + 10*tile[2]) as string)
    else
        ("u" + (tile[1] as string) + "_v" + (tile[2] as string))
)

fn XxTRM_CreateSourceBakeMaterial sourceMap mapChannel alphaPass:false =
(
    local bakeMap = undefined
    local sourcePath = try(XxTRM_NormalizeBitmapPath sourceMap.filename)catch("")
    if (toLower (getFilenameType sourcePath)) == ".tga" or (toLower (getFilenameType sourcePath)) == ".tif" or (toLower (getFilenameType sourcePath)) == ".tiff" then
        try(bakeMap = Bitmaptexture filename:(XxTRM_PrepareChannelBitmap sourcePath alphaPass:alphaPass))catch(bakeMap = undefined)
    if bakeMap == undefined do try(bakeMap = copy sourceMap)catch(bakeMap = sourceMap)
    -- Data textures must sample RGB directly.  A source Bitmaptexture may carry
    -- mask-oriented alpha settings from the user's material; leaving those on
    -- the RTT copy makes DiffuseMap render the image alpha into RGB.
    try(bakeMap.monoOutput = 0)catch()
    try(bakeMap.rgbOutput = 0)catch()
    try(bakeMap.alphaSource = 2)catch()
    try(bakeMap.preMultAlpha = false)catch()
    local bakeMaterial = StandardMaterial name:"XxTRM_Temp_Source_Material"
    bakeMaterial.diffuse = white
    bakeMaterial.specularLevel = 0
    bakeMaterial.glossiness = 0
    bakeMaterial.selfIllumAmount = 100
    bakeMaterial.diffuseMap = bakeMap
    bakeMaterial.diffuseMapEnable = true
    bakeMaterial
)

fn XxTRM_CreateSourceMultiBakeMaterial records mapChannel alphaPass:false =
(
    local multi = multimaterial numsubs:records.count
    for index = 1 to records.count do
    (
        local record = records[index]
        local bakeMap = undefined
        local sourcePath = record[2]
        if (toLower (getFilenameType sourcePath)) == ".tga" or (toLower (getFilenameType sourcePath)) == ".tif" or (toLower (getFilenameType sourcePath)) == ".tiff" then
            try(bakeMap = Bitmaptexture filename:(XxTRM_PrepareChannelBitmap sourcePath alphaPass:alphaPass))catch(bakeMap = undefined)
        if bakeMap == undefined do try(bakeMap = copy record[3])catch(bakeMap = record[3])
        try(bakeMap.monoOutput = 0)catch()
        try(bakeMap.rgbOutput = 0)catch()
        try(bakeMap.alphaSource = 2)catch()
        try(bakeMap.preMultAlpha = false)catch()
        local tile = XxTRM_UdimToTile record[1]
        if tile != undefined do
        (
            try(bakeMap.coords.mapChannel = mapChannel)catch()
            try(bakeMap.coords.U_Offset = -tile[1])catch()
            try(bakeMap.coords.V_Offset = -tile[2])catch()
        )
        local bakeMaterial = StandardMaterial name:("XxTRM_Temp_Source_Material_" + (record[1] as string))
        bakeMaterial.diffuse = white
        bakeMaterial.specularLevel = 0
        bakeMaterial.glossiness = 0
        bakeMaterial.selfIllumAmount = 100
        bakeMaterial.diffuseMap = bakeMap
        bakeMaterial.diffuseMapEnable = true
        multi.materialList[index] = bakeMaterial
    )
    multi
)

fn XxTRM_AssignSourceMaterialIds tempSource sourceTiles records =
(
    for tile in sourceTiles do
    (
        local label = (XxTRM_TileLabel tile) as integer
        local materialIndex = 0
        for index = 1 to records.count where records[index][1] == label do materialIndex = index
        if materialIndex > 0 do
            for faceIndex in tile[3] do setFaceMatID tempSource faceIndex materialIndex
    )
    update tempSource
    tempSource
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
    projectionModifier.ignoreBackfacing = true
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
    -- Direct ray projection avoids autowrap cage gaps on nearby parts.
    projectionInterface.useCage = false
    projectionInterface.rayOffset = rayDistance
    -- A target ray can intersect several nested/overlapping source parts.  Max's
    -- default is #furthest, which pulls colors from a back-side component and
    -- creates the large triangular color swaps seen on thin ship surfaces.
    -- The closest surface is the one corresponding to the target shell.
    projectionInterface.hitResolveMode = #closest
    projectionInterface.hitWorkingModel = false
    projectionInterface.hitMatchMtlID = false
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
    -- Max 2022 RTT_methods.UpdateBitmapFilenames stores the actual path here.
    element.fileType = rawBakePath
    element.backgroundColor = (color 128 128 128 0)
    element.autoSzOn = false
    element.outputSzX = resolution
    element.outputSzY = resolution
    bakeInterface.addBakeElement element
    element
)

-- Tile records: #(integer U, integer V, original triangle face BitArray).
-- Evaluate once, then use exactly that mesh for grouping and temporary copies.
fn XxTRM_CollectTiles targetMesh mapChannel skipDegenerate:false skipList:#target =
(
    if not (meshop.getMapSupport targetMesh mapChannel) do throw "接收模型缺少指定 UV 通道。"
    if getNumFaces targetMesh == 0 do throw "接收模型没有可烘焙的面。"
    local tiles = #()
    local epsilon = 0.00001
    for faceIndex = 1 to (getNumFaces targetMesh) do
    (
        local mapFace = meshop.getMapFace targetMesh mapChannel faceIndex
        local a = meshop.getMapVert targetMesh mapChannel (mapFace.x as integer)
        local b = meshop.getMapVert targetMesh mapChannel (mapFace.y as integer)
        local c = meshop.getMapVert targetMesh mapChannel (mapFace.z as integer)
        local area = abs ((b.x-a.x)*(c.y-a.y) - (b.y-a.y)*(c.x-a.x))
        if area < 0.0000000001 do
        (
            if skipDegenerate then
            (
                if skipList == #source then append XxTRM_SkippedSourceFaces faceIndex else append XxTRM_SkippedTargetFaces faceIndex
                continue
            )
            else throw ("UV 退化面，三角面编号: " + (faceIndex as string))
        )
        -- Centroid chooses the interior tile; exact upper-edge vertices stay in it.
        local u = floor ((a.x+b.x+c.x)/3.0) as integer
        local v = floor ((a.y+b.y+c.y)/3.0) as integer
        for p in #(a,b,c) do
        (
            if p.x < u-epsilon or p.x > u+1+epsilon or p.y < v-epsilon or p.y > v+1+epsilon do
                throw ("UV 面跨越象限边界，请先沿边界切开 UV。三角面编号: " + (faceIndex as string))
        )
        local tileIndex = 0
        for index = 1 to tiles.count where tiles[index][1] == u and tiles[index][2] == v do tileIndex = index
        if tileIndex == 0 do
        (
            append tiles #(u,v,#{})
            tileIndex = tiles.count
        )
        tiles[tileIndex][3][faceIndex] = true
    )
    fn compareTiles a b = if a[2] == b[2] then (a[1]-b[1]) else (a[2]-b[2])
    qsort tiles compareTiles
    tiles
)

fn XxTRM_TilePath outputPath tile =
(
    local ext = toLower (getFilenameType outputPath)
    if ext == "" do ext = ".png"
    (getFilenamePath outputPath) + (getFilenameFile outputPath) + "." + (XxTRM_TileLabel tile) + ext
)

fn XxTRM_IsolateTile tempTarget tile mapChannel =
(
    local discardFaces = #{1..(getNumFaces tempTarget)} - tile[3]
    if discardFaces.numberSet > 0 do meshop.deleteFaces tempTarget discardFaces delIsoVerts:true
    for index = 1 to (meshop.getNumMapVerts tempTarget mapChannel) do
    (
        local uv = meshop.getMapVert tempTarget mapChannel index
        meshop.setMapVert tempTarget mapChannel index (uv - [tile[1],tile[2],0])
    )
    update tempTarget
    tempTarget
)

fn XxTRM_IsolateSourceTile tempSource tile mapChannel =
(
    local discardFaces = #{1..(getNumFaces tempSource)} - tile[3]
    if discardFaces.numberSet > 0 do meshop.deleteFaces tempSource discardFaces delIsoVerts:true
    for index = 1 to (meshop.getNumMapVerts tempSource mapChannel) do
    (
        local uv = meshop.getMapVert tempSource mapChannel index
        meshop.setMapVert tempSource mapChannel index (uv - [tile[1],tile[2],0])
    )
    update tempSource
    tempSource
)

-- Prefer corner-to-corner transfer when the meshes differ only in UV layout.
-- Match world-space triangles, not vertex/face indices; exports can reorder them.
-- Ambiguous, reversed or unmatched faces leave the original fallback untouched.
fn XxTRM_TryTransferMatchingFaces tempSource tempTarget mapChannel =
(
    local sm = snapshotAsMesh tempSource
    local tm = snapshotAsMesh tempTarget
    local bounds = nodeGetBoundingBox tempSource (matrix3 1)
    local tolerance = amax 0.00001 ((distance bounds[1] bounds[2]) * 0.00001)
    local heads = dotNetObject "System.Collections.Hashtable"
    local nextFaces = for i=1 to sm.numfaces collect 0
    local sourcePoints = for i=1 to sm.numverts collect (getVert sm i)
    local assignments = #()
    fn cellOf p step = #((floor (p.x/step) as integer),(floor (p.y/step) as integer),(floor (p.z/step) as integer))
    fn cellKey x y z = (x as string)+":"+(y as string)+":"+(z as string)
    for fi=1 to sm.numfaces do
    (
        local f = getFace sm fi
        local center = (sourcePoints[f.x as integer]+sourcePoints[f.y as integer]+sourcePoints[f.z as integer])/3.0
        local cell = cellOf center tolerance
        local key = cellKey cell[1] cell[2] cell[3]
        if heads.ContainsKey key do
        (
            nextFaces[fi] = heads.Item[key] as integer
            heads.Remove key
        )
        heads.Add key fi
    )
    for fi=1 to tm.numfaces do
    (
        local f = getFace tm fi
        local points = for corner=1 to 3 collect (getVert tm (f[corner] as integer))
        local cell = cellOf ((points[1]+points[2]+points[3])/3.0) tolerance
        local matched = 0
        local matchedShift = 0
        for dx=-1 to 1 do for dy=-1 to 1 do for dz=-1 to 1 do
        (
            local key = cellKey (cell[1]+dx) (cell[2]+dy) (cell[3]+dz)
            local candidate = if heads.ContainsKey key then heads.Item[key] as integer else 0
            while candidate > 0 do
            (
                local sf = getFace sm candidate
                for shift=0 to 2 do
                (
                    local fits = true
                    for corner=1 to 3 while fits do
                    (
                        local sourceCorner = (mod (corner-1+shift) 3)+1
                        if distance points[corner] sourcePoints[sf[sourceCorner] as integer] > tolerance do fits = false
                    )
                    if fits do
                    (
                        if matched != 0 do return false
                        matched = candidate
                        matchedShift = shift
                    )
                )
                candidate = nextFaces[candidate]
            )
        )
        if matched == 0 do return false
        append assignments #(matched,matchedShift)
    )
    local sampleChannel = if mapChannel == 2 then 3 else 2
    meshop.setNumMaps tm (amax (meshop.getNumMaps tm) (sampleChannel+1)) keep:true
    meshop.setMapSupport tm sampleChannel true
    meshop.setNumMapVerts tm sampleChannel (tm.numfaces*3) keep:false
    meshop.setNumMapFaces tm sampleChannel tm.numfaces keep:false
    for fi=1 to tm.numfaces do
    (
        local matched = assignments[fi][1]
        local shift = assignments[fi][2]
        local uf = meshop.getMapFace sm mapChannel matched
        for corner=1 to 3 do
        (
            local sourceCorner = (mod (corner-1+shift) 3)+1
            meshop.setMapVert tm sampleChannel ((fi-1)*3+corner) (meshop.getMapVert sm mapChannel (uf[sourceCorner] as integer))
        )
        meshop.setMapFace tm sampleChannel fi [(fi-1)*3+1,(fi-1)*3+2,(fi-1)*3+3]
        setFaceMatID tm fi (getFaceMatID sm matched)
    )
    -- tm is a world-space snapshot. Preserve the temporary node transform.
    local inverseTm = inverse tempTarget.objectTransform
    for vi=1 to tm.numverts do setVert tm vi ((getVert tm vi)*inverseTm)
    tempTarget.mesh = tm
    update tempTarget
    tempTarget.material = copy tempSource.material
    for bitmap in (getClassInstances Bitmaptexture target:tempTarget.material) do bitmap.coords.mapChannel = sampleChannel
    true
)

-- Sample continuous source UV charts on a separate temporary channel.
-- Keep the selected bake layout and real source material/UV seams intact.
fn XxTRM_ApplyNearestSurfaceMapping tempSource tempTarget mapChannel =
(
    if XxTRM_TryTransferMatchingFaces tempSource tempTarget mapChannel do return tempTarget
    local sm = tempSource.mesh
    local tm = copy tempTarget.mesh
    for iteration = 1 to 2 do meshop.edgeTessellate tm #all 0.0
    local sampleChannel = if mapChannel == 2 then 3 else 2
    meshop.setNumMaps tm (amax (meshop.getNumMaps tm) (sampleChannel+1)) keep:true
    meshop.setMapSupport tm sampleChannel true
    meshop.setNumMapVerts tm sampleChannel (tm.numfaces*3) keep:false
    meshop.setNumMapFaces tm sampleChannel tm.numfaces keep:false

    -- UV islands join only across a shared geometric edge with equal UVs
    -- and the same source material. Never weld separate texture islands.
    local parents = for i=1 to sm.numfaces collect i
    local edges = dotNetObject "System.Collections.Hashtable"
    local edgeRecords = #()
    fn rootOf parents index =
    (
        while parents[index] != index do
        (
            parents[index] = parents[parents[index]]
            index = parents[index]
        )
        index
    )
    for fi=1 to sm.numfaces do
    (
        local gf = getFace sm fi
        local uf = meshop.getMapFace sm mapChannel fi
        local matId = getFaceMatID sm fi
        for corner=1 to 3 do
        (
            local nextCorner = if corner==3 then 1 else corner+1
            local ga=gf[corner] as integer
            local gb=gf[nextCorner] as integer
            local ua=meshop.getMapVert sm mapChannel (uf[corner] as integer)
            local ub=meshop.getMapVert sm mapChannel (uf[nextCorner] as integer)
            if ga>gb do
            (
                local swap=ga; ga=gb; gb=swap
                swap=ua; ua=ub; ub=swap
            )
            local key=(ga as string)+":"+(gb as string)+":"+(matId as string)
            local head=if edges.ContainsKey key then edges.Item[key] as integer else 0
            local cursor=head
            while cursor>0 do
            (
                local record=edgeRecords[cursor]
                if ua==record[2] and ub==record[3] do parents[rootOf parents fi]=rootOf parents record[1]
                cursor=record[4]
            )
            append edgeRecords #(fi,ua,ub,head)
            if edges.ContainsKey key do edges.Remove key
            edges.Add key edgeRecords.count
        )
    )
    local sourceGroups = for i=1 to sm.numfaces collect #{}
    local targetGroups = for i=1 to sm.numfaces collect #{}
    for fi=1 to sm.numfaces do
    (
        parents[fi]=rootOf parents fi
        sourceGroups[parents[fi]][fi]=true
    )
    local intersector=undefined
    local chartNode=undefined
    local failure=undefined
    try
    (
        intersector=MeshProjIntersect()
        intersector.SetNode tempSource
        intersector.Build()
        intersector.IntersectRay ((getVert sm 1)*tempSource.transform) [0,0,1] doubleSided:true
        -- A face chooses one source chart; corners may cross triangles inside
        -- that chart but cannot interpolate across an unrelated UV seam.
        for fi=1 to tm.numfaces do
        (
            local f=getFace tm fi
            local center=((getVert tm (f.x as integer))+(getVert tm (f.y as integer))+(getVert tm (f.z as integer)))/3.0
            if not (intersector.ClosestFace (center*tempTarget.transform) doubleSided:true) do throw "Nearest source chart was not found."
            local hit=intersector.GetHitFace()+1
            targetGroups[parents[hit]][fi]=true
            setFaceMatID tm fi (getFaceMatID sm hit)
        )
        intersector.Free()
        intersector=undefined
        for groupIndex=1 to sourceGroups.count where targetGroups[groupIndex].numberSet>0 do
        (
            chartNode=Editable_Mesh name:(uniqueName "XxTRM_TEMP_CHART")
            chartNode.mesh=copy sm
            chartNode.transform=tempSource.transform
            meshop.deleteFaces chartNode (#{1..sm.numfaces}-sourceGroups[groupIndex]) delIsoVerts:true
            update chartNode
            local chartMesh=chartNode.mesh
            intersector=MeshProjIntersect()
            intersector.SetNode chartNode
            intersector.Build()
            intersector.IntersectRay ((getVert chartMesh 1)*chartNode.transform) [0,0,1] doubleSided:true
            local vertexUv=for i=1 to tm.numverts collect undefined
            for fi in targetGroups[groupIndex] do
            (
                local f=getFace tm fi
                for corner=1 to 3 do
                (
                    local vi=f[corner] as integer
                    if vertexUv[vi]==undefined do
                    (
                        local p=(getVert tm vi)*tempTarget.transform
                        if not (intersector.ClosestFace p doubleSided:true) do throw "Nearest chart UV was not found."
                        local hit=intersector.GetHitFace()+1
                        local bary=intersector.GetHitBary()
                        local uf=meshop.getMapFace chartMesh mapChannel hit
                        local ua=meshop.getMapVert chartMesh mapChannel (uf.x as integer)
                        local ub=meshop.getMapVert chartMesh mapChannel (uf.y as integer)
                        local uc=meshop.getMapVert chartMesh mapChannel (uf.z as integer)
                        vertexUv[vi]=ua*bary.x+ub*bary.y+uc*bary.z
                    )
                    meshop.setMapVert tm sampleChannel ((fi-1)*3+corner) vertexUv[vi]
                )
                meshop.setMapFace tm sampleChannel fi [(fi-1)*3+1,(fi-1)*3+2,(fi-1)*3+3]
            )
            intersector.Free()
            intersector=undefined
            delete chartNode
            chartNode=undefined
        )
    )catch(failure=getCurrentException())
    try(if intersector!=undefined do intersector.Free())catch()
    try(if chartNode!=undefined and isValidNode chartNode do delete chartNode)catch()
    if failure!=undefined do throw failure
    tempTarget.mesh=tm
    update tempTarget
    tempTarget.material=copy tempSource.material
    for bitmap in (getClassInstances Bitmaptexture target:tempTarget.material) do bitmap.coords.mapChannel=sampleChannel
    tempTarget
)

fn XxTRM_CompositeBake rawBakePath outputPath resolution baseAtlasPath preserveAlpha:false =
(
    XxTRM_CompositeError = ""
    if not (doesFileExist rawBakePath) do return false
    if toLower (getFilenameType rawBakePath) == ".tga" do
    (
        if baseAtlasPath != "" do
        (
            XxTRM_CompositeError = "TGA 输出不能与自定义底图合成；请关闭自定义底图以保留 Alpha。"
            return false
        )
        try
        (
            local fileClass = dotNetClass "System.IO.File"
            if fileClass.Exists outputPath do fileClass.Delete outputPath
            fileClass.Copy rawBakePath outputPath false
            return fileClass.Exists outputPath
        )
        catch
        (
            XxTRM_CompositeError = getCurrentException()
            return false
        )
    )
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
        if preserveAlpha and baseAtlasPath == "" then
            graphics.Clear (colorClass.FromArgb 0 0 0 0)
        else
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
        XxTRM_CompositeError = getCurrentException()
        try(if baseImage != undefined do baseImage.Dispose())catch()
        try(if bakeImage != undefined do bakeImage.Dispose())catch()
        try(if graphics != undefined do graphics.Dispose())catch()
        try(if canvas != undefined do canvas.Dispose())catch()
        success = false
    )
    success
)

fn XxTRM_CombineRgbAlpha rgbPath alphaPath outputPath resolution =
(
    XxTRM_CompositeError = ""
    if (toLower (getFilenameType outputPath)) == ".tga" do
    (
        local ok = false
        local process = undefined
        try
        (
            local scriptPath = XxTRM_TgaMergeScriptPath
            if scriptPath == undefined or not (doesFileExist scriptPath) do scriptPath = (XxTRM_PublicRoot + "tools\\merge_rgba_tga.py")
            if not (doesFileExist scriptPath) do throw "TGA 通道合成脚本不存在。"
            local startInfo = dotNetObject "System.Diagnostics.ProcessStartInfo"
            startInfo.FileName = "python"
            startInfo.Arguments = (XxTRM_Quote scriptPath) + " " + (XxTRM_Quote rgbPath) + " " + (XxTRM_Quote alphaPath) + " " + (XxTRM_Quote outputPath)
            startInfo.UseShellExecute = false
            startInfo.CreateNoWindow = true
            process = dotNetObject "System.Diagnostics.Process"
            process.StartInfo = startInfo
            process.Start()
            process.WaitForExit()
            if process.ExitCode != 0 do throw ("TGA 通道合成失败，Python 退出码=" + (process.ExitCode as string))
            ok = doesFileExist outputPath
        )
        catch(XxTRM_CompositeError = getCurrentException(); ok = false)
        return ok
    )
    local rgbBitmap = undefined
    local alphaBitmap = undefined
    local outputBitmap = undefined
    local ok = false
    try
    (
        if not (doesFileExist rgbPath) do throw "RGB RTT 文件不存在。"
        if not (doesFileExist alphaPath) do throw "Alpha RTT 文件不存在。"
        rgbBitmap = openBitmap rgbPath gamma:#default
        alphaBitmap = openBitmap alphaPath gamma:#default
        if rgbBitmap.width != resolution or rgbBitmap.height != resolution do throw "RGB RTT 尺寸不一致。"
        if alphaBitmap.width != resolution or alphaBitmap.height != resolution do throw "Alpha RTT 尺寸不一致。"
        outputBitmap = bitmap resolution resolution filename:outputPath color:(color 0 0 0 0)
        for y = 0 to (resolution - 1) do
        (
            local rgbRow = getPixels rgbBitmap [0,y] resolution linear:false
            local alphaRow = getPixels alphaBitmap [0,y] resolution linear:false
            local mergedRow = for index = 1 to resolution collect
                (color rgbRow[index].r rgbRow[index].g rgbRow[index].b alphaRow[index].r)
            setPixels outputBitmap [0,y] mergedRow
        )
        save outputBitmap quiet:true
        ok = doesFileExist outputPath
    )
    catch(XxTRM_CompositeError = getCurrentException(); ok = false)
    try(if rgbBitmap != undefined do close rgbBitmap)catch()
    try(if alphaBitmap != undefined do close alphaBitmap)catch()
    try(if outputBitmap != undefined do close outputBitmap)catch()
    ok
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

fn XxTRM_RunMapping outputPath resolution rayDistance margin mapChannel autoAlign useBaseAtlas applyToMaterial perTile:true nearestSurface:false =
(
    if not (XxTRM_IsGeometryNode XxTRM_SourceNode) do return "请先设置贴图来源模型。"
    if not (XxTRM_IsGeometryNode XxTRM_TargetNode) do return "请先设置贴图接收模型。"
    if XxTRM_SourceNode == XxTRM_TargetNode do return "贴图来源模型和接收模型不能是同一个对象。"

    local sourceResult = XxTRM_FindSourceTexture XxTRM_SourceNode
    if sourceResult[1] == "" do return sourceResult[2]
    XxTRM_SourceTexturePath = sourceResult[1]
    XxTRM_SourceTextureMap = sourceResult[3]
    XxTRM_SourceTextureTiles = if sourceResult.count >= 4 then sourceResult[4] else #()
    if XxTRM_SourceTextureTiles.count == 0 do XxTRM_SourceTextureTiles = #(XxTRM_SourceMapRecord XxTRM_SourceTextureMap)
    XxTRM_PreserveSourceAlpha = XxTRM_SourceRecordsHaveAlpha XxTRM_SourceTextureTiles

    if outputPath == "" do return "请先选择输出 PNG 或 TGA。"
    local outputExt = toLower (getFilenameType outputPath)
    if outputExt != ".png" and outputExt != ".tga" do return "输出文件必须是 PNG 或 TGA。"
    if useBaseAtlas and (XxTRM_BaseAtlasPath == "" or not (doesFileExist XxTRM_BaseAtlasPath)) do return "已启用自定义底图，但底图文件无效。"
    if useBaseAtlas and XxTRM_PreserveSourceAlpha do return "带 Alpha 通道的数据贴图暂不支持与自定义底图合成；请关闭自定义底图以保留原始 RGBA。"

    local targetMesh = undefined
    local sourceMesh = undefined
    local tiles = #()
    local sourceTiles = #()
    XxTRM_SkippedTargetFaces = #()
    XxTRM_SkippedSourceFaces = #()
    try
    (
        targetMesh = snapshotAsMesh XxTRM_TargetNode
        tiles = XxTRM_CollectTiles targetMesh mapChannel skipDegenerate:true
        sourceMesh = snapshotAsMesh XxTRM_SourceNode
        sourceTiles = XxTRM_CollectTiles sourceMesh mapChannel skipDegenerate:true skipList:#source
    )
    catch(return ("UV 检查失败，原模型未修改。\n" + getCurrentException()))
    local singleOriginTile = tiles.count == 1 and tiles[1][1] == 0 and tiles[1][2] == 0
    if not perTile and not singleOriginTile do return "接收 UV 位于多个象限或 0-1 之外，请启用保留多象限分别出图。"
    local outputPaths = for tile in tiles collect (if perTile then XxTRM_TilePath outputPath tile else outputPath)
    for sourceTile in sourceTiles do
    (
        local sourceLabel = (XxTRM_TileLabel sourceTile) as integer
        local hasSourceMap = false
        for record in XxTRM_SourceTextureTiles where record[1] == sourceLabel do hasSourceMap = true
        if not hasSourceMap do return ("来源模型缺少自身象限 " + (XxTRM_TileLabel sourceTile) + " 的 BaseColor 贴图；请补齐来源 UDIM 文件。")
    )
    for path in outputPaths do
    (
        if doesFileExist path do return ("输出已存在，请更换输出名称，避免覆盖: " + path)
        if toLower path == toLower XxTRM_SourceTexturePath do return "输出不能覆盖来源贴图。"
    )

    local outputDir = getFilenamePath outputPath
    if outputDir == undefined or outputDir == "" do return "输出目录无效。"
    XxTRM_EnsureDir outputDir

    local jobId = "max_native_rtt_" + XxTRM_NowStamp()
    local jobDir = outputDir + "贴图重映射诊断\\" + jobId
    XxTRM_EnsureDir jobDir
    XxTRM_LastJobDir = jobDir
    XxTRM_ActiveJobDir = jobDir
    XxTRM_TempRgbFiles = #()
    local reportPath = jobDir + "\\native_rtt_report.txt"
    local manifestPath = jobDir + "\\tiles.tsv"
    local manifest = "tile\tu\tv\tfaces\tfile\n"
    local tileLog = ""
    if XxTRM_SkippedTargetFaces.count > 0 do tileLog += "skipped_degenerate_target_faces=" + (XxTRM_SkippedTargetFaces as string) + "\n"
    if XxTRM_SkippedSourceFaces.count > 0 do tileLog += "skipped_degenerate_source_faces=" + (XxTRM_SkippedSourceFaces as string) + "\n"

    local oldSelection = selection as array
    local oldRenderer = renderers.current
    local oldPngType = pngio.getType()
    local oldPngAlpha = pngio.getAlpha()
    local oldTgaDepth = tgaio.getColorDepth()
    local oldTgaAlphaSplit = tgaio.getAlphaSplit()
    local oldTgaPremult = tgaio.getPreMultAlpha()
    local oldSilentMode = setSilentMode true
    local tempSource = undefined
    local tempTarget = undefined
    local renderBitmap = undefined
    local success = false
    local wasCancelled = false
    local activeTile = "preflight"
    local errorMessage = ""

    try
    (
        -- RTT writes through the global PNG encoder before compositing.
        -- Paletted output quantizes gradients to 256 colors and bakes dithering
        -- into the image; converting that PNG to RGBA later cannot undo it.
        if outputExt == ".png" do
        (
            pngio.setType #true24
            pngio.setAlpha true
            if pngio.getType() != #true24 or not (pngio.getAlpha()) do
                throw "无法启用 RTT 真彩色 PNG，已停止烘焙。"
            tileLog += "rtt_png_type=true24; alpha=true\n"
        )
        if outputExt == ".tga" do tileLog += "rtt_output=tga; alpha_preserved=true\n"
        if outputExt == ".tga" do
        (
            tgaio.setColorDepth 32
            tgaio.setAlphaSplit false
            tgaio.setPreMultAlpha false
            if tgaio.getColorDepth() != 32 do throw "无法启用 32 位 TGA Alpha 输出，已停止烘焙。"
        )
        renderers.current = Default_Scanline_Renderer()
        for tileIndex = 1 to tiles.count do
        (
            local tile = tiles[tileIndex]
            activeTile = XxTRM_TileLabel tile
            with undo off
            (
                -- Build a real Editable_Mesh from the snapshot.  The source may be
                -- Editable_Poly (or another mesh class), while meshop isolation
                -- requires a mesh object; never run meshop on the user's node.
                tempSource = Editable_Mesh name:(uniqueName "XxTRM_TEMP_SOURCE")
                tempSource.mesh = copy sourceMesh
                -- snapshotAsMesh already contains world-space positions.
                -- Applying objectTransform again offsets/rotates the bake proxy.
                tempSource.transform = matrix3 1
                update tempSource
            )
            tempSource.isHidden = false
            tempSource.renderable = true
            if XxTRM_SourceTextureTiles.count > 1 then
                tempSource.material = XxTRM_CreateSourceMultiBakeMaterial XxTRM_SourceTextureTiles mapChannel alphaPass:false
            else
            (
                tempSource.material = XxTRM_CreateSourceBakeMaterial XxTRM_SourceTextureMap mapChannel alphaPass:false
                if sourceTiles.count == 1 do XxTRM_IsolateSourceTile tempSource sourceTiles[1] mapChannel
            )
            if XxTRM_SourceTextureTiles.count > 1 do XxTRM_AssignSourceMaterialIds tempSource sourceTiles XxTRM_SourceTextureTiles
            if autoAlign do XxTRM_AlignSourceCopy tempSource XxTRM_TargetNode
            local rawBakePath = jobDir + "\\native_rtt_raw." + activeTile + outputExt
            local rawAlphaPath = jobDir + "\\native_rtt_alpha." + activeTile + outputExt
            local stagedPath = jobDir + "\\BaseColor." + activeTile + outputExt
            with undo off
            (
                tempTarget = Editable_Mesh name:(uniqueName "XxTRM_TEMP_TARGET")
                tempTarget.mesh = copy targetMesh
                tempTarget.transform = matrix3 1
                update tempTarget
                XxTRM_IsolateTile tempTarget tile mapChannel
            )
            tempTarget.isHidden = false
            tempTarget.renderable = true
            if nearestSurface then
                XxTRM_ApplyNearestSurfaceMapping tempSource tempTarget mapChannel
            if not nearestSurface do XxTRM_ConfigureProjection tempSource tempTarget rayDistance mapChannel
            local element = XxTRM_ConfigureBake tempTarget rawBakePath resolution margin mapChannel
            tileLog += "tile=" + activeTile + "; fileType=" + element.fileType + "\n"
            XxTRM_Log ("正在烘焙象限 " + activeTile + " (" + (tileIndex as string) + "/" + (tiles.count as string) + ")")
            select tempTarget
            wasCancelled = false
            renderBitmap = bitmap resolution resolution color:(color 128 128 128 0)
            render rendertype:#bakeSelected frame:currentTime to:renderBitmap vfb:false cancelled:&wasCancelled disableBitmapProxies:true
            close renderBitmap
            renderBitmap = undefined
            if wasCancelled do throw ("用户取消了象限 " + activeTile + " 的烘焙。")
            if not (doesFileExist rawBakePath) do throw ("象限 " + activeTile + " 未生成原始 RTT 文件；请查看诊断中的 fileType、来源贴图和 UV 通道。")
            local baseAtlas = if useBaseAtlas then XxTRM_BaseAtlasPath else ""
            if XxTRM_PreserveSourceAlpha then
            (
                -- Bake Alpha as an opaque grayscale diffuse pass.  It never
                -- enters the RGB pass as opacity, so black Mask pixels stay black.
                if XxTRM_SourceTextureTiles.count > 1 then
                    tempSource.material = XxTRM_CreateSourceMultiBakeMaterial XxTRM_SourceTextureTiles mapChannel alphaPass:true
                else
                (
                    tempSource.material = XxTRM_CreateSourceBakeMaterial XxTRM_SourceTextureMap mapChannel alphaPass:true
                    if sourceTiles.count == 1 do XxTRM_IsolateSourceTile tempSource sourceTiles[1] mapChannel
                )
                if XxTRM_SourceTextureTiles.count > 1 do XxTRM_AssignSourceMaterialIds tempSource sourceTiles XxTRM_SourceTextureTiles
                if nearestSurface do
                (
                    local sampleChannel = if mapChannel == 2 then 3 else 2
                    tempTarget.material = copy tempSource.material
                    for bitmap in (getClassInstances Bitmaptexture target:tempTarget.material) do bitmap.coords.mapChannel = sampleChannel
                )
                local alphaElement = XxTRM_ConfigureBake tempTarget rawAlphaPath resolution margin mapChannel
                tileLog += "tile=" + activeTile + "; alphaFileType=" + alphaElement.fileType + "\n"
                select tempTarget
                wasCancelled = false
                renderBitmap = bitmap resolution resolution color:(color 0 0 0 0)
                render rendertype:#bakeSelected frame:currentTime to:renderBitmap vfb:false cancelled:&wasCancelled disableBitmapProxies:true
                close renderBitmap
                renderBitmap = undefined
                if wasCancelled do throw ("用户取消了象限 " + activeTile + " 的 Alpha 烘焙。")
                if not (doesFileExist rawAlphaPath) do throw ("象限 " + activeTile + " 未生成 Alpha RTT 文件。")
                if baseAtlas != "" do throw "带 Alpha 通道的数据贴图不能与自定义底图合成。"
                if not (XxTRM_CombineRgbAlpha rawBakePath rawAlphaPath stagedPath resolution) do throw ("RGB/Alpha RTT 合成失败: " + XxTRM_CompositeError)
                tileLog += "tile=" + activeTile + "; rgbaMerged=true\n"
            )
            else if not (XxTRM_CompositeBake rawBakePath stagedPath resolution baseAtlas preserveAlpha:false) do throw ("RTT 文件存在，但图像读取/合成失败: " + XxTRM_CompositeError)
            manifest += activeTile + "\t" + (tile[1] as string) + "\t" + (tile[2] as string) + "\t" + (tile[3].numberSet as string) + "\t" + outputPaths[tileIndex] + "\n"
            tileLog += "tile=" + activeTile + "; staged=true\n"
            with undo off (delete tempTarget)
            tempTarget = undefined
            with undo off (delete tempSource)
            tempSource = undefined
        )
        -- Publish only after every tile baked; never overwrite existing user files.
        for path in outputPaths where doesFileExist path do throw ("输出已存在，停止发布: " + path)
        for tileIndex = 1 to tiles.count do
        (
            local stagedPath = jobDir + "\\BaseColor." + (XxTRM_TileLabel tiles[tileIndex]) + outputExt
            (dotNetClass "System.IO.File").Copy stagedPath outputPaths[tileIndex] false
            tileLog += "published=" + outputPaths[tileIndex] + "\n"
        )
        if not (XxTRM_WriteText manifestPath manifest) do throw "贴图已输出，但象限清单写入失败；请查看诊断目录。"
        success = true
    )
    catch
    (
        success = false
        errorMessage = getCurrentException()
    )

    try(if renderBitmap != undefined do close renderBitmap)catch()
    try(pngio.setType oldPngType)catch()
    try(pngio.setAlpha oldPngAlpha)catch()
    try(tgaio.setColorDepth oldTgaDepth)catch()
    try(tgaio.setAlphaSplit oldTgaAlphaSplit)catch()
    try(tgaio.setPreMultAlpha oldTgaPremult)catch()
    try(setSilentMode oldSilentMode)catch()
    try(renderers.current = oldRenderer)catch()
    with undo off
    (
        try(if tempSource != undefined and isValidNode tempSource do delete tempSource)catch()
        try(if tempTarget != undefined and isValidNode tempTarget do delete tempTarget)catch()
    )
    for tempPath in XxTRM_TempRgbFiles do try(if doesFileExist tempPath do deleteFile tempPath)catch()
    XxTRM_TempRgbFiles = #()
    XxTRM_ActiveJobDir = ""
    try(if oldSelection.count > 0 then select oldSelection else clearSelection())catch()
    try(redrawViews())catch()

    XxTRM_WriteText reportPath (
        "version=" + XxTRM_Version + "\n" +
        "source=" + XxTRM_SourceNode.name + "\n" +
        "target=" + XxTRM_TargetNode.name + "\n" +
        "source_texture=" + XxTRM_SourceTexturePath + "\n" +
        "output=" + outputPath + "\n" +
        "uv_channel=" + (mapChannel as string) + "\n" +
        "tile_count=" + (tiles.count as string) + "\n" +
        "active_tile=" + activeTile + "\n" +
        "preserve_source_alpha=" + (XxTRM_PreserveSourceAlpha as string) + "\n" +
        "output_extension=" + outputExt + "\n" +
        "channel_mode=split_rgb_alpha_temp_png; channel_exact=true\n" +
        "skipped_degenerate_target_faces=" + (XxTRM_SkippedTargetFaces as string) + "\n" +
        "skipped_degenerate_source_faces=" + (XxTRM_SkippedSourceFaces as string) + "\n" +
        tileLog +
        "success=" + (success as string) + "\n" +
        "error=" + errorMessage + "\n"
    )

    if not success do return ("映射失败，原模型未修改。\n" + errorMessage + "\n已烘焙结果保留在诊断目录；发布阶段失败可能已输出部分文件。\n诊断: " + reportPath)

    local materialMessage = "未回填材质。"
    if not singleOriginTile then
        materialMessage = "多象限仅输出文件；请按象限绑定贴图，不将一张 PNG 回填到整个模型。"
    else if applyToMaterial do
    (
        local assigned = XxTRM_ApplyTextureToTarget XxTRM_TargetNode outputPaths[1]
        materialMessage = if assigned > 0 then ("已回填 " + (assigned as string) + " 个材质 BaseColor。") else "输出成功，但目标材质没有可识别的 BaseColor 贴图槽。"
    )

    "映射完成（Max 原生 RTT），已输出 " + (tiles.count as string) + " 张贴图。\n来源: " + XxTRM_SourceNode.name +
    "\n接收: " + XxTRM_TargetNode.name +
    "\n来源 BaseColor: " + XxTRM_SourceTexturePath +
    "\n象限清单: " + manifestPath +
    (if XxTRM_SkippedTargetFaces.count > 0 then ("\n已跳过接收模型退化 UV 面: " + (XxTRM_SkippedTargetFaces as string)) else "") +
    (if XxTRM_SkippedSourceFaces.count > 0 then ("\n已跳过来源模型退化 UV 面: " + (XxTRM_SkippedSourceFaces as string)) else "") +
    "\n" + materialMessage
)

fn XxTRM_ShowDialog =
(
    try(destroyDialog XxTRM_Rollout)catch()

    rollout XxTRM_Rollout ("Max贴图重映射 " + XxTRM_Version) width:570 height:620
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
        editText outputText "输出 PNG/TGA" pos:[22,228] width:400 height:20 readOnly:true
        button outputButton "选择输出 PNG/TGA" pos:[430,224] width:112 height:26
        checkbox useBaseCheck "使用自定义底图" pos:[22,260] width:130 height:20 checked:false
        editText baseText "底图" pos:[155,260] width:267 height:20 readOnly:true enabled:false
        button baseButton "选择底图" pos:[430,256] width:112 height:26 enabled:false
        checkbox tileCheck "保留多象限分别出图（默认 50% 灰底；共用可选底图）" pos:[22,288] width:520 height:18 checked:true

        groupBox optionGroup "Max 原生 RTT 参数" pos:[10,322] width:550 height:110
        dropdownList resolutionDrop "分辨率" items:#("1024", "2048", "4096") selection:2 pos:[22,346] width:135 height:42
        spinner raySpin "投射距离" range:[0.0001,100000,1.0] type:#float fieldwidth:70 pos:[180,346] width:140
        spinner marginSpin "边距" range:[0,128,8] type:#integer fieldwidth:50 pos:[340,346] width:105
        spinner channelSpin "UV 通道" range:[1,99,1] type:#integer fieldwidth:35 pos:[455,346] width:90
        checkbox alignCheck "自动对齐来源临时副本（仅来源/接收不在同一空间时启用）" pos:[22,382] width:500 height:20 checked:false
        checkbox applyCheck "仅单个 0-1 象限时回填材质；多象限仅输出文件" pos:[22,406] width:510 height:20 checked:false
        checkbox nearestCheck "优先匹配对应面（形体不同则使用近邻表面）" pos:[22,430] width:510 height:20 checked:true

        label nativeLabel "执行链路：临时副本 -> 近邻表面/Projection -> Render To Texture；不启动外部程序。" pos:[20,458] width:530 height:18
        button runButton "开始 Max 原生贴图重映射" pos:[20,484] width:530 height:36
        button openJobButton "打开最近诊断目录" pos:[20,530] width:250 height:28
        button openOutputButton "打开输出目录" pos:[300,530] width:250 height:28
        editText statusText "" pos:[20,566] width:530 height:40 readOnly:true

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
            local selected = getSaveFileName caption:"选择输出 PNG 或 TGA" filename:suggestedName types:"PNG (*.png)|*.png|Targa (*.tga)|*.tga|"
            if selected != undefined do
            (
                local selectedExt = toLower (getFilenameType selected)
                if selectedExt != ".png" and selectedExt != ".tga" do selected += ".png"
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
            if alignCheck.checked then statusText.text = "警告：将按包围盒重定位来源，适合不同空间，不适合已对齐模型。" else statusText.text = "正在执行 Max 原生 Projection + RTT（保留原始空间对应）..."
            local summary = XxTRM_RunMapping outputText.text resolution raySpin.value marginSpin.value channelSpin.value alignCheck.checked useBaseCheck.checked applyCheck.checked perTile:tileCheck.checked nearestSurface:nearestCheck.checked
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
    local helperSource = (getFilenamePath sourcePath) + "tools\\merge_rgba_tga.py"
    local helperPath = installDir + "\\merge_rgba_tga.py"
    if doesFileExist helperSource do
        if not (XxTRM_WriteText helperPath (XxTRM_ReadText helperSource)) do throw "TGA 通道脚本安装失败。"
    XxTRM_TgaMergeScriptPath = helperPath
    local startup = "-- Auto-generated by Max Texture Remap Tool.\ntry(fileIn @\"" + runtimePath + "\")catch(format \"[MaxTextureRemap] startup failed\\n\")\n"
    if not (XxTRM_WriteText startupPath startup) do throw "启动脚本写入失败。"
    -- Max 2022 rewrites usermacros in ANSI when evaluating macroScript.
    -- Load/register first, then restore our explicit UTF-8 BOM macro file.
    fileIn runtimePath
    if not (XxTRM_WriteText macroPath (XxTRM_BuildUserMacro runtimePath) useBom:true) do throw "工具栏宏写入失败。"
    if not XxTRM_SilentInstall do
    (
        messageBox ("Max贴图重映射已安装。\n版本: " + XxTRM_Version + "\n入口: XxTools > 贴图重映射（Max）\n当前版本使用 Max 原生 Projection + RTT。") title:"Max贴图重映射"
    )
    true
)

currentSource = ""
try(currentSource = getSourceFileName())catch()
if XxTRM_LibraryOnly != true and not (matchPattern currentSource pattern:"*TextureRemapMaxRuntime.ms") do XxTRM_Install()
