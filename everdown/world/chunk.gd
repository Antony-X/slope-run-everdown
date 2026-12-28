extends RefCounted
## A block of the world: its ramps as data, and the buffer its MultiMesh draws. generate() runs on a worker thread.
const Gen := preload("res://world/gen.gd")
var key := Vector3i.ZERO
var base := Vector3i.ZERO            ## true position in whole metres
var ramps: Array[Ramp] = []
var local := PackedVector3Array()    ## ramp origins relative to base
var mids := PackedVector3Array()     ## ramp centres relative to base
var buffer := PackedFloat32Array()
var aabb := AABB()
var task := -1
var keep := false                    ## near the start: stays in memory, so a restart is instant
var node: MultiMeshInstance3D
var lod := -1
var at := Vector3.INF                ## render position the ramps are expressed in


func _init(k: Vector3i) -> void:
	key = k
	base = Vector3i(k.x * Gen.W, k.y * Gen.H, k.z * Gen.W)


func generate() -> void:
	var c0 := Vector3i(key.x * Gen.NX, key.y * Gen.NY, key.z * Gen.NX)
	var cache := {}
	for x in Gen.NX:
		for y in Gen.NY:
			for z in Gen.NX:
				if ramps.size() < Gen.MAX - 1:
					Gen.cell_ramps(c0 + Vector3i(x, y, z), c0, cache, ramps)
	for i in ramps.size():
		var r := ramps[i]
		local.append(r.origin)
		mids.append(r.centre())
		buffer.append_array(r.pack())
		for s in 5:
			for side in 3:
				var p := r.point(r.length * s / 4.0, r.half_width * (side - 1))
				if i + s + side == 0: aabb = AABB(p, Vector3.ZERO)
				aabb = aabb.expand(p)
	aabb = aabb.grow(8.0)
	buffer.resize(Gen.MAX * 20)


## Move the ramps to where this chunk is drawn now.
func place(p: Vector3) -> void:
	if p == at: return
	at = p
	for i in ramps.size():
		ramps[i].origin = p + local[i]
