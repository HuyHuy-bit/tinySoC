"""Read back the exported layout with KLayout in batch mode."""
import os
import pya

layout = pya.Layout()
layout.read(os.environ["GDS"])
tops = layout.top_cells()
if len(tops) != 1 or tops[0].name != "tiny_soc":
    raise RuntimeError(f"Unexpected top cells: {[c.name for c in tops]}")
top = tops[0]
if top.bbox().empty() or top.is_leaf():
    raise RuntimeError("Expected a hierarchical SoC layout")
print(f"{top.name}   {layout.cells()} cells   {layout.layers()} layers")
print(f"Bounding box in micrometres: {top.dbbox()}")
