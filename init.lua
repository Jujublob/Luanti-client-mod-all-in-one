-- all_in_one : client-side mod tout-en-un
--  1) Traduction cliquable des messages du chat (lexique local, sans réseau)
--  2) Calque de construction : enregistrer une construction et la reconstruire en survie

aio = {}

aio.storage = core.get_mod_storage()
aio.modpath = core.get_modpath(core.get_current_modname())

function aio.setting(name, default)
	local raw = core.settings:get("aio_" .. name)
	if raw == nil or raw == "" then
		return default
	end
	return raw
end

aio.settings = {
	replace_chat = aio.setting("replace_chat", "false") == "true",
	out_lang = tostring(aio.setting("out_lang", "en")),
	calque_max = tonumber(aio.setting("calque_max", "65536")) or 65536,
	calque_waypoints = tonumber(aio.setting("calque_waypoints", "24")) or 24,
}

aio.trim = function(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

dofile(aio.modpath .. "lang.lua")
dofile(aio.modpath .. "overlay.lua")
dofile(aio.modpath .. "chatui.lua")

core.log("action", "[all_in_one] client-side mod charge")
