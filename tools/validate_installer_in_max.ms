global XxTRM_SilentInstall = true

local toolsDir = getFilenamePath (getSourceFileName())
local installerPath = pathConfig.convertPathToAbsolute (toolsDir + "..\\DragToMax_Install_TextureRemap.ms")
local loaded = false

try
(
    fileIn installerPath
    loaded = XxTRM_ShowDialog != undefined and XxTRM_Version == "1.1.0_max_native_rtt"
)
catch
(
    format "MAX_TEXTURE_REMAP_VALIDATION_ERROR=%\n" (getCurrentException())
)

format "MAX_TEXTURE_REMAP_VALIDATION_LOADED=%\n" loaded
if not loaded do throw "Max贴图重映射安装器加载失败。"
