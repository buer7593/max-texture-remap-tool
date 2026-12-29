from __future__ import annotations

import unittest
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
INSTALLER = PROJECT_ROOT / "DragToMax_Install_TextureRemap.ms"


class TextureRemapInstallerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = INSTALLER.read_text(encoding="utf-8-sig")

    def test_has_independent_identity_and_install_paths(self) -> None:
        self.assertRegex(self.source, r'XxTRM_Version\s*=\s*"\d+\.\d+\.\d+[^"]*"')
        self.assertIn("global XxTRM_ShowDialog", self.source)
        self.assertIn("XxTextureRemapMax\\\\TextureRemapMaxRuntime.ms", self.source)
        self.assertIn("TextureRemapMaxStartup.ms", self.source)
        self.assertIn("XxTools-XxTextureRemapMax.mcr", self.source)

    def test_mapping_reads_the_source_material_and_bakes_to_target_uv(self) -> None:
        source = self.source
        rollout = source[source.index("rollout XxTRM_Rollout "):]
        self.assertNotIn("选择源贴图", rollout)
        self.assertNotRegex(rollout, r'(?im)^\s*(?:button|pickbutton|mapbutton|edittext)\s+\w+\s+"[^"]*源贴图')
        find = source.index("fn XxTRM_FindSourceTexture node")
        preferred = source.index("XxTRM_CollectPreferredBaseColorPaths node.material maps", find)
        fallback = source.index("if maps.count == 0 do XxTRM_CollectBitmapPaths node.material maps", preferred)
        run = source.index("fn XxTRM_RunMapping ", fallback)
        mapping = source[run:source.index("on runButton pressed", run)]
        self.assertIn("sourceResult = XxTRM_FindSourceTexture XxTRM_SourceNode", mapping)
        self.assertIn("XxTRM_SourceTextureMap = sourceResult[3]", mapping)
        self.assertIn("sourceMesh = snapshotAsMesh XxTRM_SourceNode", mapping)
        self.assertIn("targetMesh = snapshotAsMesh XxTRM_TargetNode", mapping)
        self.assertIn("tempSource.material = XxTRM_CreateSourceBakeMaterial XxTRM_SourceTextureMap", mapping)

    def test_output_is_user_selected_and_not_fixed(self) -> None:
        self.assertIn("getSaveFileName", self.source)
        self.assertIn("选择输出 PNG", self.source)
        self.assertNotIn("BattleMap", self.source)
        self.assertNotIn("TextureRemapOutput", self.source)

    def test_uses_max_native_projection_and_rtt(self) -> None:
        self.assertIn("Projection()", self.source)
        self.assertIn("projectionModOps.AddObjectNode", self.source)
        self.assertIn("DiffuseMap()", self.source)
        self.assertIn("rendertype:#bakeSelected", self.source)
        self.assertIn("INodeBakeProperties", self.source)
        self.assertIn("INodeBakeProjProperties", self.source)

    def test_has_no_blender_or_fbx_dependency(self) -> None:
        self.assertNotIn("Blender", self.source)
        self.assertNotIn("run_task.ps1", self.source)
        self.assertNotIn("texture_auto_mapping", self.source)
        self.assertNotIn("exportFile", self.source)
        self.assertNotIn("FBX", self.source)
        self.assertNotIn("powershell.exe", self.source)

    def test_default_background_and_optional_base_atlas(self) -> None:
        self.assertIn("默认 50% 灰底", self.source)
        self.assertIn("使用自定义底图", self.source)
        self.assertIn("XxTRM_CompositeBake", self.source)
        self.assertIn("System.Drawing.Graphics", self.source)

    def test_never_modifies_geometry(self) -> None:
        self.assertNotIn("delete XxTRM_SourceNode", self.source)
        self.assertNotIn("delete XxTRM_TargetNode", self.source)
        self.assertNotIn("collapseStack", self.source)
        self.assertIn("snapshotAsMesh XxTRM_SourceNode", self.source)
        self.assertIn("snapshotAsMesh XxTRM_TargetNode", self.source)
        self.assertIn("tempTarget.mesh = copy targetMesh", self.source)
        self.assertIn("delete tempSource", self.source)
        self.assertIn("delete tempTarget", self.source)

    def test_restores_scene_render_state(self) -> None:
        self.assertIn("local oldRenderer = renderers.current", self.source)
        self.assertIn("renderers.current = oldRenderer", self.source)
        self.assertIn("local oldSelection = selection as array", self.source)
        self.assertIn("select oldSelection", self.source)


if __name__ == "__main__":
    unittest.main()
