-- Calque de construction : enregistrer une zone, puis la reconstruire en survie.
-- Le calque affiche les blocs manquants (waypoints + HUD) et disparaît au fur et à
-- mesure que les bons blocs sont posés. Un CSM ne peut pas poser de blocs : il guide.

local storage = aio.storage
local lang = aio.lang

local ov = {
	pos1 = nil,
	pos2 = nil,
	active = nil,
	timer = 0,
	wp_timer = 0,
}

local overlay = {}
aio.overlay = overlay

local FORMCLOSE = ""

local function can_lookup()
	local r = core.get_csm_restrictions and core.get_csm_restrictions()
	return not (r and r.lookup_nodes)
end

local function get_localplayer()
	return core.localplayer
end

-- Position visée par le joueur (nœud pointé), sinon position du joueur
local function pointed_pos()
	local cam = core.camera
	if cam and core.raycast then
		local ok_p, p1 = pcall(function() return cam:get_pos() end)
		local ok_d, dir = pcall(function() return cam:get_look_dir() end)
		if ok_p and ok_d and p1 and dir then
			local p2 = {
				x = p1.x + dir.x * 40,
				y = p1.y + dir.y * 40,
				z = p1.z + dir.z * 40,
			}
			local ray = core.raycast(p1, p2, false, false)
			local hit = ray and ray:next()
			if hit and hit.type == "node" then
				return hit.under
			end
		end
	end
	local lp = get_localplayer()
	if lp then
		return lp:get_pos()
	end
	return nil
end

local function short_name(node_name)
	return (node_name:gsub("^.*:", ""))
end

local function bp_index()
	local raw = storage:get_string("bp_index")
	local list = core.parse_json(raw ~= "" and raw or "[]") or {}
	return list
end

local function bp_index_save(list)
	storage:set_string("bp_index", core.write_json(list))
end

local function clear_huds(a)
	local lp = get_localplayer()
	if lp and a.stat_id then
		lp:hud_remove(a.stat_id)
		a.stat_id = nil
	end
	if lp then
		for _, id in pairs(a.wp_ids or {}) do
			pcall(function() lp:hud_remove(id) end)
		end
	end
	a.wp_ids = {}
end

function overlay.clear()
	if ov.active then
		clear_huds(ov.active)
		ov.active = nil
	end
end

local function scan(pos1, pos2)
	local nodes = {}
	for x = pos1.x, pos2.x do
		for y = pos1.y, pos2.y do
			for z = pos1.z, pos2.z do
				local n = core.get_node_or_nil({x = x, y = y, z = z})
				if n and n.name ~= "air" and n.name ~= "ignore" then
					nodes[#nodes + 1] = {
						x = x - pos1.x, y = y - pos1.y, z = z - pos1.z,
						n = n.name,
					}
				end
			end
		end
	end
	return nodes
end

function overlay.save(name)
	if not ov.pos1 or not ov.pos2 then
		return "Définis d'abord les coins : /calque pos1 et /calque pos2"
	end
	if not can_lookup() then
		return "Le serveur interdit la lecture des blocs (csm_restriction_flags)."
	end
	local p1, p2 = ov.pos1, ov.pos2
	local volume = (p2.x - p1.x + 1) * (p2.y - p1.y + 1) * (p2.z - p1.z + 1)
	local maxn = aio.settings.calque_max
	if volume > maxn then
		return string.format("Zone trop grande (%d noeuds, max %d).", volume, maxn)
	end
	local nodes = scan(p1, p2)
	local data = core.compress(core.serialize({pos1 = p1, nodes = nodes}), "deflate")
	storage:set_string("bp_" .. name, data)
	local index = bp_index()
	local found = false
	for _, n in ipairs(index) do
		if n == name then
			found = true
		end
	end
	if not found then
		index[#index + 1] = name
		bp_index_save(index)
	end
	return string.format("Calque '%s' enregistre : %d blocs (zone %s).",
		name, #nodes, core.pos_to_string(p1) .. " -> " .. core.pos_to_string(p2))
end

function overlay.load(name, origin)
	if not can_lookup() then
		return "Le serveur interdit la lecture des blocs (csm_restriction_flags)."
	end
	local raw = storage:get_string("bp_" .. name)
	if raw == "" then
		return "Calque inconnu : " .. name .. " (voir /calque list)"
	end
	local data = core.decompress(raw, "deflate")
	local bp = data and core.deserialize(data)
	if not bp or not bp.nodes or #bp.nodes == 0 then
		return "Calque illisible : " .. name
	end
	origin = origin or pointed_pos()
	if not origin then
		return "Impossible de trouver une origine."
	end
	overlay.clear()
	ov.active = {
		name = name,
		origin = {x = math.floor(origin.x), y = math.floor(origin.y), z = math.floor(origin.z)},
		nodes = bp.nodes,
		total = #bp.nodes,
		wp_ids = {},
		last_count = -1,
	}
	local lp = get_localplayer()
	if lp then
		ov.active.stat_id = lp:hud_add({
			hud_elem_type = "text",
			type = "text",
			position = {x = 0.5, y = 0.03},
			alignment = {x = 0, y = 0},
			offset = {x = 0, y = 20},
			number = 0x9BFF9B,
			size = {x = 1.2, y = 1.2},
			name = "Calque " .. name,
			text = "Calque " .. name,
		})
	end
	return string.format("Calque '%s' charge a l'origine %s : %d blocs a replacer.",
		name, core.pos_to_string(ov.active.origin), #bp.nodes)
end

local function add_waypoint(lp, a, pos, node_name)
	local id = lp:hud_add({
		hud_elem_type = "waypoint",
		type = "waypoint",
		name = short_name(node_name),
		text = "m",
		precision = 1,
		number = 0x40FF40,
		world_pos = pos,
	})
	if id then
		a.wp_ids[id] = true
	end
end

local function refresh_waypoints(a, missing)
	local lp = get_localplayer()
	if not lp then
		return
	end
	clear_huds(a)
	if a.stat_id then
		-- le HUD texte est recree ci-dessous (hud_remove a tout supprime)
		a.stat_id = nil
	end
	local maxwp = aio.settings.calque_waypoints
	local shown = missing
	if #missing > maxwp then
		local lp_pos = lp:get_pos() or a.origin
		local dists = {}
		for k, i in ipairs(missing) do
			local nd = a.nodes[i]
			local p = {
				x = a.origin.x + nd.x, y = a.origin.y + nd.y, z = a.origin.z + nd.z,
			}
			dists[k] = {i = i, d = (p.x - lp_pos.x) ^ 2 + (p.y - lp_pos.y) ^ 2 + (p.z - lp_pos.z) ^ 2}
		end
		table.sort(dists, function(m, n) return m.d < n.d end)
		shown = {}
		for k = 1, maxwp do
			shown[k] = dists[k].i
		end
	end
	for _, i in ipairs(shown) do
		local nd = a.nodes[i]
		add_waypoint(lp, a, {
			x = a.origin.x + nd.x, y = a.origin.y + nd.y, z = a.origin.z + nd.z,
		}, nd.n)
	end
	a.stat_id = lp:hud_add({
		hud_elem_type = "text",
		type = "text",
		position = {x = 0.5, y = 0.03},
		alignment = {x = 0, y = 0},
		offset = {x = 0, y = 20},
		number = 0x9BFF9B,
		size = {x = 1.2, y = 1.2},
		name = a.stat_text or ("Calque " .. a.name),
		text = a.stat_text or ("Calque " .. a.name),
	})
end

local function tick(dtime)
	local a = ov.active
	if not a then
		return
	end
	ov.timer = ov.timer + dtime
	ov.wp_timer = ov.wp_timer + dtime
	if ov.timer < 0.4 then
		return
	end
	ov.timer = 0
	local placed = 0
	local missing = {}
	local next_name
	for i, nd in ipairs(a.nodes) do
		local cur = core.get_node_or_nil({
			x = a.origin.x + nd.x, y = a.origin.y + nd.y, z = a.origin.z + nd.z,
		})
		if cur and cur.name == nd.n then
			placed = placed + 1
		else
			missing[#missing + 1] = i
			if not next_name then
				next_name = short_name(nd.n)
			end
		end
	end
	if #missing == 0 then
		core.display_chat_message("[calque] Construction terminee, calque retire !")
		overlay.clear()
		return
	end
	a.stat_text = string.format(
		"Calque '%s' : %d/%d | reste %d | prochain : %s",
		a.name, placed, a.total, #missing, next_name or "?")
	if #missing ~= a.last_count or ov.wp_timer > 3 then
		a.last_count = #missing
		ov.wp_timer = 0
		refresh_waypoints(a, missing)
	elseif a.stat_id then
		local lp = get_localplayer()
		if lp then
			pcall(function() lp:hud_change(a.stat_id, "name", a.stat_text) end)
			pcall(function() lp:hud_change(a.stat_id, "text", a.stat_text) end)
		end
	end
end

core.register_globalstep(tick)

core.register_chatcommand("calque", {
	params = "pos1 | pos2 | save <nom> | load <nom> | ici | list | info | off | del <nom>",
	description = "Calque de construction : enregistrer/reconstruire une construction",
	func = function(param)
		param = aio.trim(param)
		local cmd, rest = param:match("^(%S*)%s*(.*)$")
		rest = aio.trim(rest or "")
		local msg

		if cmd == "" or cmd == "help" then
			msg = "Calque : /calque pos1 | pos2 (coin vise) ; /calque save <nom> ; "
				.. "/calque load <nom> (origine = bloc vise) ; /calque ici (origine = toi) ; "
				.. "/calque list | info | off | del <nom>"
		elseif cmd == "pos1" then
			ov.pos1 = pointed_pos()
			msg = "Coin 1 : " .. (ov.pos1 and core.pos_to_string(ov.pos1) or "?")
		elseif cmd == "pos2" then
			ov.pos2 = pointed_pos()
			msg = "Coin 2 : " .. (ov.pos2 and core.pos_to_string(ov.pos2) or "?")
		elseif cmd == "save" then
			if rest == "" then
				msg = "Usage : /calque save <nom>"
			else
				msg = overlay.save(rest)
			end
		elseif cmd == "load" then
			if rest == "" then
				msg = "Usage : /calque load <nom>"
			else
				msg = overlay.load(rest)
			end
		elseif cmd == "ici" then
			if ov.active then
				local lp = get_localplayer()
				local p = lp and lp:get_pos() or nil
				if p then
					ov.active.origin = {x = math.floor(p.x), y = math.floor(p.y), z = math.floor(p.z)}
					ov.active.last_count = -1
					msg = "Origine deplacee sur ta position."
				else
					msg = "Joueur pas encore pret."
				end
			else
				msg = "Aucun calque actif."
			end
		elseif cmd == "list" then
			local index = bp_index()
			if #index == 0 then
				msg = "Aucun calque enregistre."
			else
				msg = "Calques : " .. table.concat(index, ", ")
			end
		elseif cmd == "info" then
			if ov.active then
				msg = string.format("Calque '%s' actif, origine %s, %d blocs.",
					ov.active.name, core.pos_to_string(ov.active.origin), ov.active.total)
			else
				msg = "Aucun calque actif."
			end
		elseif cmd == "off" then
			overlay.clear()
			msg = "Calque desactive."
		elseif cmd == "del" then
			if rest == "" then
				msg = "Usage : /calque del <nom>"
			else
				storage:set_string("bp_" .. rest, "")
				local index = bp_index()
				local out = {}
				for _, n in ipairs(index) do
					if n ~= rest then
						out[#out + 1] = n
					end
				end
				bp_index_save(out)
				msg = "Calque supprime : " .. rest
			end
		else
			msg = "Sous-commande inconnue : " .. cmd
		end

		core.display_chat_message("[calque] " .. msg)
		return true
	end,
})

return
