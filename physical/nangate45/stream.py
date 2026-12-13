"""Merge the routed DEF and cell GDS with the OpenROAD flow's stream writer."""
import sys
from pathlib import Path
import pya

flow = Path("build/orfs/flow").resolve()
sys.path.insert(0, str(flow / "util"))
from def2stream import merge_gds

platform = flow / "platforms/nangate45"
out = Path("build/ng45")
tech = out / "tiny_soc.lyt"
template = (platform / "FreePDK45.lyt").read_text()
lefs = ["NangateOpenCellLibrary.tech.lef", "NangateOpenCellLibrary.macro.mod.lef"]
tech.write_text(template.replace("<lef-files>./NangateOpenCellLibrary.mod.lef</lef-files>",
                                 "".join(f"<lef-files>{platform}/lef/{f}</lef-files>" for f in lefs)))
errors = merge_gds(pya, str(tech), "", str(out / "tiny_soc.def"), "tiny_soc",
                   str(platform / "gds/NangateOpenCellLibrary.gds"), "", str(out / "tiny_soc.gds"))
if errors:
    raise RuntimeError(f"Stream merge failed with {errors} errors")
