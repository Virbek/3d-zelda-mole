class_name RigBoots
extends RefCounted

## Bottes mécaniques posées sur les pieds du rig (une par pied, rangée sous
## la sphère d'origine dont on retire juste le maillage, comme les gantelets).
##
## Un pied posé garde son cap : il ne glisse pas au sol. Pendant un pas, la
## botte pivote vers la direction du joueur, relève la pointe au décollage
## et la rabat à l'atterrissage.
##
## Les réglages restent exportés sur le rig (groupe « Bottes ») : il les
## passe à attach() et update().


class Entry:
	var boot: MechBoot
	var foot: PlayerRig.Foot
	var yaw: float = 0.0             ## cap actuel
	var step_start_yaw: float = 0.0  ## cap au début du pas en cours
	var was_stepping: bool = false


var entries: Array[Entry] = []


static func attach(feet: Array, start_yaw: float, boot_scale: float, outline: float) -> RigBoots:
	var boots := RigBoots.new()
	for f in feet:
		var foot: PlayerRig.Foot = f
		var b := MechBoot.create(foot.side, outline)
		var holder: Node3D = foot.node
		for c in foot.node.get_children():
			if c is MeshInstance3D:
				holder = c
				(c as MeshInstance3D).mesh = null
				break
		holder.add_child(b)
		var sc: Vector3 = holder.scale
		b.scale = Vector3(1.0 / maxf(sc.x, 0.001), 1.0 / maxf(sc.y, 0.001), 1.0 / maxf(sc.z, 0.001)) * boot_scale
		# La sphère est centrée sur le point de contact : la semelle s'y pose
		b.position = Vector3.ZERO

		var e := Entry.new()
		e.boot = b
		e.foot = foot
		e.yaw = start_yaw
		e.step_start_yaw = start_yaw
		boots.entries.append(e)
	return boots


## target_yaw : le cap du joueur. toe_lift / turn_limit en degrés.
func update(target_yaw: float, toe_lift: float, turn_limit: float, delta: float) -> void:
	for e: Entry in entries:
		var yaw: float = e.yaw
		var pitch: float = 0.0

		if e.foot.stepping:
			if not e.was_stepping:
				e.step_start_yaw = yaw   # début du pas : on mémorise le cap de départ
			var k: float = smoothstep(0.0, 1.0, e.foot.t)
			yaw = lerp_angle(e.step_start_yaw, target_yaw, k)
			pitch = sin(e.foot.t * TAU) * deg_to_rad(toe_lift)
		elif absf(angle_difference(yaw, target_yaw)) > deg_to_rad(turn_limit):
			# Le joueur a tourné sans faire de pas : le pied pivote sur place
			yaw = lerp_angle(yaw, target_yaw, 1.0 - exp(-10.0 * delta))

		e.yaw = yaw
		e.was_stepping = e.foot.stepping
		e.boot.rotation = Vector3(pitch, yaw, 0.0)
