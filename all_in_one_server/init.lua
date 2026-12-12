-- all_in_one_server : mod SERVEUR compagnon du client-side mod all_in_one.
--
-- Le CSM ne peut pas poser de blocs. En mode AUTO (/calque auto), le CSM envoie
-- ses demandes sur le mod channel "aio_build" ; ce mod vérifie que le joueur
-- possède bien l'objet dans son inventaire (survie !), le retire, puis pose le
-- bloc, avec vérification de protection et de distance.
--
-- Canal : "aio_build"
--   CSM  -> serveur : "build <x> <y> <z> <nodename>"
--   serveur -> CSM : "reply <x> <y> <z> <ok|no_item|protected|occupied|far|invalid> <nodename>"

local CHANNEL = "aio_build"
local MAX_DISTANCE = 25
local MAX_PER_SECOND = 3

local channel = core.mod_channel_join(CHANNEL)
local budget = {}

local function reply(x, y, z, status, name)
	if channel and channel.is_writeable and channel:is_writeable() then
		channel:send_all("reply " .. x .. " " .. y .. " " .. z .. " " .. status .. " " .. name)
	end
end

local function take_item(player, node_name)
	local inv = player:get_inventory()
	if not inv then
		return false
	end
	for listname, list in pairs(inv:get_lists()) do
		for i, stack in ipairs(list) do
			if not stack:is_empty() and stack:get_name() == node_name then
				local new_stack = stack:take_item(1)
				inv:set_stack(listname, i, new_stack)
				return true
			end
		end
	end
	return false
end

local function handle_build(sender, x, y, z, node_name)
	if not core.registered_nodes[node_name] then
		reply(x, y, z, "invalid", node_name)
		return
	end
	local player = core.get_player_by_name(sender)
	if not player then
		reply(x, y, z, "far", node_name)
		return
	end
	local pos = {x = tonumber(x), y = tonumber(y), z = tonumber(z)}
	if vector.distance(player:get_pos(), pos) > MAX_DISTANCE then
		reply(x, y, z, "far", node_name)
		return
	end
	if core.is_protected(pos, sender)
			and not core.check_player_privs(sender, {protection_bypass = true}) then
		reply(x, y, z, "protected", node_name)
		return
	end
	local current = core.get_node_or_nil(pos)
	if not current or (current.name ~= "air" and not core.registered_nodes[current.name].buildable_to) then
		reply(x, y, z, "occupied", node_name)
		return
	end
	if not take_item(player, node_name) then
		reply(x, y, z, "no_item", node_name)
		return
	end
	core.place_node(pos, {name = node_name, param1 = 0, param2 = 0}, player)
	reply(x, y, z, "ok", node_name)
end

core.register_on_modchannel_message(function(channel_name, sender, message)
	if channel_name ~= CHANNEL or sender == "" then
		return
	end
	local now = core.get_us_time() / 1000000
	local last = budget[sender] or 0
	if now - last < 1 / MAX_PER_SECOND then
		return
	end
	budget[sender] = now

	local op, x, y, z, node_name = message:match("^(%S+) (-?%d+) (-?%d+) (-?%d+) ([%w_:]+)$")
	if op ~= "build" then
		return
	end
	return handle_build(sender, x, y, z, node_name)
end)

core.log("action", "[all_in_one_server] pret sur le canal " .. CHANNEL)
