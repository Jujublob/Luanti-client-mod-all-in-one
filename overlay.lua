-- Calque de construction : enregistrer une zone, puis la reconstruire en survie.
-- Le calque affiche les blocs manquants (waypoints + HUD) et disparaît au fur et à
-- mesure que les bons blocs sont posés. Un CSM ne peut pas poser de blocs : il guide.

local storage = aio.storage
local lang = aio.lang

local CHANNEL = "aio_build"
local build_channel = nil
if core.mod_channel_join then
	build_channel = core.mod_channel_join(CHANNEL)
end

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
		auto = false,
		attempts = {},
		blocked = {},
		idle_msg_shown = false,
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

local function channel_writable()
	return build_channel ~= nil
		and build_channel.is_writeable ~= nil
		and build_channel:is_writeable()
end

-- Mode auto : demande au mod serveur compagnon de poser le bloc manquant le plus
-- proche, un par tick. Le serveur vérifie l'inventaire réel du joueur.
local function auto_step(a, missing)
	if not a.auto or #missing == 0 or not channel_writable() then
		return
	end
	local lp = get_localplayer()
	local lp_pos = lp and lp:get_pos() or a.origin
	local best, best_d, best_key, best_name
	for _, i in ipairs(missing) do
		local nd = a.nodes[i]
		local key = nd.x .. "," .. nd.y .. "," .. nd.z
		if not a.blocked[nd.n] and (a.attempts[key] or 0) < 3 then
			local p = {
				x = a.origin.x + nd.x, y = a.origin.y + nd.y, z = a.origin.z + nd.z,
			}
			local d = (p.x - lp_pos.x) ^ 2 + (p.y - lp_pos.y) ^ 2 + (p.z - lp_pos.z) ^ 2
			if not best_d or d < best_d then
				best_d, best, best_key, best_name = d, i, key, nd.n
			end
		end
	end
	if not best then
		if not a.idle_msg_shown then
			a.idle_msg_shown = true
			local names = {}
			for n in pairs(a.blocked) do
				names[#names + 1] = n
			end
			core.display_chat_message("[calque] Auto en pause, bloc(s) absent(s) de "
				.. "l'inventaire ou inaccessibles : " .. table.concat(names, ", "))
		end
		return
	end
	a.attempts[best_key] = (a.attempts[best_key] or 0) + 1
	local nd = a.nodes[best]
	local p = {
		x = a.origin.x + nd.x, y = a.origin.y + nd.y, z = a.origin.z + nd.z,
	}
	build_channel:send_all("build " .. p.x .. " " .. p.y .. " " .. p.z .. " " .. nd.n)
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
		"Calque '%s'%s : %d/%d | reste %d | prochain : %s",
		a.name, a.auto and " AUTO" or "", placed, a.total, #missing, next_name or "?")
	auto_step(a, missing)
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

-- Réponses du mod serveur compagnon (sender == "" = serveur)
core.register_on_modchannel_message(function(chan, sender, msg)
	if chan ~= CHANNEL or sender ~= "" or ov.active == nil then
		return
	end
	local op, x, y, z, status, name =
		msg:match("^(%S+) (-?%d+) (-?%d+) (-?%d+) (%S+) (.*)$")
	if op ~= "reply" or not status then
		return
	end
	local a = ov.active
	if status == "no_item" and name ~= "" then
		a.blocked[name] = true
		core.display_chat_message("[calque] Bloc absent de l'inventaire : " .. name)
	elseif status == "protected" then
		a.blocked[name] = true
		core.display_chat_message("[calque] Zone protégée, bloc ignoré : " .. name)
	end
end)

core.register_chatcommand("calque", {
	params = "pos1 | pos2 | save <nom> | load <nom> | ici | auto | list | info | off | del <nom>",
	description = "Calque de construction : enregistrer/reconstruire une construction",
	func = function(param)
		param = aio.trim(param)
		local cmd, rest = param:match("^(%S*)%s*(.*)$")
		rest = aio.trim(rest or "")
		local msg

		if cmd == "" or cmd == "help" then
			msg = "Calque : /calque pos1 | pos2 (coin vise) ; /calque save <nom> ; "
				.. "/calque load <nom> (origine = bloc vise) ; /calque ici (origine = toi) ; "
				.. "/calque auto (construction auto, necessite all_in_one_server cote serveur) ; "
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
		elseif cmd == "auto" then
			if ov.active then
				ov.active.auto = not ov.active.auto
				ov.active.idle_msg_shown = false
				msg = ov.active.auto
					and "Mode AUTO active : le mod serveur compagnon pose les blocs depuis ton inventaire."
					or "Mode AUTO desactive."
			else
				msg = "Aucun calque actif (utilise /calque load d'abord)."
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
