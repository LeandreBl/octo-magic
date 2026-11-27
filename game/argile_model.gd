class_name ArgileModel
## The models made with the owner's Argile Forge (assets/models/argile/):
## one mesh, one painted material each. Loaded once, baked to a given size
## (its foot at y = 0, centered on x and z), shared by every instance.

static var _cache := {}


## The model `path` (a .glb) as one mesh `size` m on its longest side; `emit`
## > 0 makes its painted texture glow a little (drops that must catch the eye
## at night).
static func mesh(path: String, size: float, emit := 0.0) -> Mesh:
	var key := "%s:%s:%s" % [path, size, emit]
	if _cache.has(key):
		return _cache[key]
	var scene: Node = (load(path) as PackedScene).instantiate()
	var src: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	var box := src.get_aabb()
	var k := size / maxf(box.size.y, maxf(box.size.x, box.size.z))
	var xf := Transform3D(Basis.from_scale(Vector3.ONE * k), -Vector3(box.get_center().x, box.position.y, box.get_center().z) * k)
	var st := SurfaceTool.new()
	st.append_from(src.mesh, 0, xf)
	var m := st.commit()
	var mat: StandardMaterial3D = src.mesh.surface_get_material(0).duplicate()
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.metallic = 0.0  # the shine is painted in: the forge's metal map greys it under the night lights
	mat.metallic_texture = null
	mat.roughness = 0.75
	mat.roughness_texture = null
	if emit > 0.0:
		mat.emission_enabled = true
		mat.emission = Color.WHITE
		mat.emission_texture = mat.albedo_texture
		mat.emission_energy_multiplier = emit
	m.surface_set_material(0, mat)
	scene.free()
	_cache[key] = m
	return m
