class_name GSBotNavGeometry
extends RefCounted

## Pure mesh geometry for [GSBotNav], read once a bake.


## Appends each polygon's running area total (square metres, polygon order) to [param out]; returns the total.
static func add_areas(mesh: NavigationMesh, out: PackedFloat32Array) -> float:
	var total := 0.0
	var vertices := mesh.get_vertices()
	for i in range(mesh.get_polygon_count()):
		var polygon := mesh.get_polygon(i)
		var area := 0.0
		for k in range(1, polygon.size() - 1):
			area += (vertices[polygon[k]] - vertices[polygon[0]]).cross(vertices[polygon[k + 1]] - vertices[polygon[0]]).length() * 0.5
		total += area
		out.append(total)
	return total
