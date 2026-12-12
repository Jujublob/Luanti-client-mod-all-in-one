-- Interface de chat traduisible :
--  - fenetre deplaceable listant les derniers messages, chaque MOT est un bouton
--    cliquable : un clic affiche sa traduction (lexique local)
--  - petite case d'ecriture rapide + bouton "avion en papier" pour envoyer
--    le message (traduit vers la langue de sortie si possible)

local storage = aio.storage
local lang = aio.lang

local FORM = "aio:chat"
local POPUP = "aio:word"
local WIDTH = 16
local MAX_MSGS = 8
local MAX_TOKENS = 26

local chat = {
	enabled = false,
	trad_out = (function()
		local raw = storage:get_string("trad_out")
		if raw == "" then
			raw = tostring(aio.setting("trad_out", "false"))
		end
		return raw == "true"
	end)(),
	replace_chat = aio.settings.replace_chat,
	pos_x = tonumber(storage:get_string("ui_x")) or 0.5,
	pos_y = tonumber(storage:get_string("ui_y")) or 0.08,
	msgs = {},
	input = "",
	pending = nil,
	sending_internal = false,
}

local chatui = {}
aio.chatui = chatui

local function fs_escape(s)
	s = tostring(s)
	s = s:gsub("\\", "\\\\")
	s = s:gsub("%[", "\\[")
	s = s:gsub("%]", "\\]")
	s = s:gsub(";", "\\;")
	s = s:gsub("%$", "\\$")
	return s
end

local function strip_colors(s)
	s = s:gsub("\27%([cr]%)", "")
	s = s:gsub("\27%([bdf]@[^)]*%)", "")
	s = s:gsub("\27%(.%)", "")
	return s
end

local function msg_tokens(text)
	local toks = {}
	for tok in text:gmatch("[^%s]+") do
		toks[#toks + 1] = tok
		if #toks >= MAX_TOKENS then
			break
		end
	end
	return toks
end

local function push_msg(name, text)
	table.insert(chat.msgs, 1, {name = name, text = text})
	while #chat.msgs > MAX_MSGS do
		table.remove(chat.msgs)
	end
end

local function build_formspec()
	local parts = {}
	local y = 1.05
	for mi, msg in ipairs(chat.msgs) do
		local label = msg.name
		if #label > 14 then
			label = label:sub(1, 13) .. ".."
		end
		if msg.foreign then
			label = label .. " [?]"
		end
		parts[#parts + 1] = string.format("label[0.2,%f;%s]", y + 0.4, fs_escape(label))
		local x = 2.1
		for wi, tok in ipairs(msg_tokens(msg.text)) do
			local w = 0.5 + 0.16 * #tok
			if w < 0.6 then w = 0.6 end
			if w > 3.2 then w = 3.2 end
			if x + w > WIDTH - 0.3 then
				x = 2.1
				y = y + 0.72
			end
			parts[#parts + 1] = string.format(
				"button[%f,%f;%f,0.55;w#%d_%d;%s]",
				x, y, w, mi, wi, fs_escape(tok))
			x = x + w + 0.08
		end
		y = y + 0.78
	end
	local input_y = y + 0.15
	local H = input_y + 1.15

	table.insert(parts, 1, string.format("size[%d,%f]", WIDTH, H))
	table.insert(parts, 2, string.format("position[%f,%f]", chat.pos_x, chat.pos_y))
	table.insert(parts, 3, "anchor[0.5,0]")
	table.insert(parts, 4, "label[0.2,0.6;Traduction du chat]")
	table.insert(parts, 5, "button[" .. (WIDTH - 1.2) .. ",0.2;1,0.5;close;X]")
	table.insert(parts, 6, "button[" .. (WIDTH - 2.2) .. ",0.2;1,0.5;left;<]")
	table.insert(parts, 7, "button[" .. (WIDTH - 3.2) .. ",0.2;1,0.5;right;>]")
	table.insert(parts, 8, "button[" .. (WIDTH - 4.2) .. ",0.2;1,0.5;up;^]")
	table.insert(parts, 9, "button[" .. (WIDTH - 5.2) .. ",0.2;1,0.5;down;v]")

	parts[#parts + 1] = string.format(
		"field[0.2,%f;%f,0.9;quick;Ecrire (vers %s);%s]",
		input_y, WIDTH - 3.0, fs_escape(lang.out_lang()), fs_escape(chat.input))
	parts[#parts + 1] = "field_close_on_enter[quick;false]"
	parts[#parts + 1] = string.format(
		"button[%f,%f;1.0,0.9;send;%s]",
		WIDTH - 2.7, input_y, "\226\156\136") -- avion en papier (unicode)
	parts[#parts + 1] = string.format(
		"button[%f,%f;1.6,0.9;out;Sortie:%s]",
		WIDTH - 1.6, input_y, chat.trad_out and "ON" or "off")

	return table.concat(parts)
end

local function show()
	if not chat.enabled then
		return
	end
	core.show_formspec(FORM, build_formspec())
end

local function open_word_popup(mi, wi)
	local msg = chat.msgs[mi]
	if not msg then
		return
	end
	local tok = msg_tokens(msg.text)[wi]
	if not tok then
		return
	end
	local _, cw = lang.split_word(tok)
	local word = cw ~= "" and cw or tok:lower()
	local target = lang.target()
	local detected = lang.detect(msg.text)
	local tr = lang.lookup(word, target)
	chat.pending = {tok = tok, word = word, target = target}
	local fs = table.concat({
		"size[9,3.4]",
		string.format("position[%f,%f]", chat.pos_x, chat.pos_y),
		"anchor[0.5,0]",
		"label[0.4,0.6;Mot : " .. fs_escape(tok) .. "]",
		string.format("label[0.4,1.1;Langue du message : %s (cible %s)]",
			fs_escape(detected or "?"), fs_escape(target)),
		tr and ("label[0.4,1.7;Traduction : " .. fs_escape(tr) .. "]")
			or "label[0.4,1.7;Pas encore de traduction pour ce mot.]",
		"field[0.4,2.1;5.2,0.9;addtr;Traduction a ajouter;",
			tr and fs_escape(tr) or "", "]",
		"button[5.9,2.1;2.6,0.9;add;Ajouter]",
		"button[0.4,3.0;2.2,0.9;close2;Fermer]",
	})
	core.show_formspec(POPUP, fs)
end

local function send_quick()
	local text = aio.trim(chat.input)
	if text == "" then
		return
	end
	chat.input = ""
	local out = text
	if chat.trad_out then
		local tr, changed = lang.translate_text(text, lang.out_lang())
		if changed then
			out = tr
		end
	end
	chat.sending_internal = true
	core.send_chat_message(out)
	chat.sending_internal = false
	if out ~= text then
		core.display_chat_message("[trad] envoye : " .. out)
	end
	show()
end

local function move_ui(dx, dy)
	chat.pos_x = math.max(0, math.min(1, chat.pos_x + dx))
	chat.pos_y = math.max(0, math.min(1, chat.pos_y + dy))
	storage:set_string("ui_x", tostring(chat.pos_x))
	storage:set_string("ui_y", tostring(chat.pos_y))
	show()
end

core.register_on_formspec_input(FORM, function(fields)
	if fields.quick ~= nil then
		chat.input = fields.quick
	end
	if fields.close then
		chat.enabled = false
		core.show_formspec(FORM, "")
		return true
	end
	if fields.left then
		move_ui(-0.02, 0)
		return true
	end
	if fields.right then
		move_ui(0.02, 0)
		return true
	end
	if fields.up then
		move_ui(0, -0.02)
		return true
	end
	if fields.down then
		move_ui(0, 0.02)
		return true
	end
	if fields.out then
		chat.trad_out = not chat.trad_out
		storage:set_string("trad_out", chat.trad_out and "true" or "false")
		show()
		return true
	end
	if fields.send or fields.key_enter_field == "quick" then
		send_quick()
		return true
	end
	for k in pairs(fields) do
		local mi, wi = k:match("^w#(%d+)_(%d+)$")
		if mi and wi then
			open_word_popup(tonumber(mi), tonumber(wi))
			return true
		end
	end
	show()
	return true
end)

core.register_on_formspec_input(POPUP, function(fields)
	if fields.close2 then
		core.show_formspec(POPUP, "")
		if chat.enabled then
			show()
		end
		return true
	end
	if fields.add then
		local tr = aio.trim(fields.addtr or "")
		if chat.pending and tr ~= "" then
			local target = lang.add(chat.pending.word, tr, chat.pending.target)
			core.display_chat_message("[trad] '" .. chat.pending.word .. "' -> "
				.. tr .. " (langue " .. target .. ")")
		end
		core.show_formspec(POPUP, "")
		if chat.enabled then
			show()
		end
		return true
	end
	return false
end)

core.register_on_receiving_chat_message(function(message)
	local clean = strip_colors(message)
	local name, text = clean:match("^<([^>]+)>%s*(.+)$")
	if not name then
		name, text = clean:match("^([^%s:]+):%s*(.+)$")
	end
	text = text or clean
	local target = lang.target()
	local detected = lang.detect(text)
	local foreign = (detected ~= nil and detected ~= target)
	push_msg(name or "?", text)
	if chat.enabled then
		show()
	end
	if chat.enabled and chat.replace_chat then
		return true
	end
	return false
end)

core.register_on_sending_chat_message(function(message)
	if chat.sending_internal then
		return false
	end
	if not chat.trad_out then
		return false
	end
	if message:sub(1, 1) == "/" then
		return false
	end
	local tr, changed = lang.translate_text(message, lang.out_lang())
	if not changed then
		return false
	end
	chat.sending_internal = true
	core.send_chat_message(tr)
	chat.sending_internal = false
	core.display_chat_message("[trad] envoye : " .. tr)
	return true
end)

core.register_chatcommand("trad", {
	params = "[add <mot> = <traduction>] | [out] | [off]",
	description = "Traduction du chat : ouvrir la fenetre / ajouter un mot",
	func = function(param)
		param = aio.trim(param)
		if param == "" then
			chat.enabled = not chat.enabled
			if chat.enabled then
				show()
			else
				core.show_formspec(FORM, "")
			end
			return true
		end
		local cmd, rest = param:match("^(%S*)%s*(.*)$")
		rest = aio.trim(rest or "")
		if cmd == "off" then
			chat.enabled = false
			core.show_formspec(FORM, "")
			core.display_chat_message("[trad] fenetre fermee.")
			return true
		elseif cmd == "out" then
			chat.trad_out = not chat.trad_out
			storage:set_string("trad_out", chat.trad_out and "true" or "false")
			core.display_chat_message("[trad] traduction de sortie : "
				.. (chat.trad_out and "ON" or "off"))
			if chat.enabled then
				show()
			end
			return true
		elseif cmd == "add" then
			local w, tr = rest:match("^(.-)%s*=%s*(.+)$")
			if not w then
				w, tr = rest:match("^(%S+)%s+(.+)$")
			end
			w = aio.trim(w or "")
			tr = aio.trim(tr or "")
			if w ~= "" and tr ~= "" then
				local target = lang.add(w, tr)
				core.display_chat_message("[trad] '" .. w .. "' -> " .. tr
					.. " (langue " .. target .. ")")
				if chat.enabled then
					show()
				end
			else
				core.display_chat_message("[trad] Usage : /trad add <mot> = <traduction>")
			end
			return true
		end
		core.display_chat_message("[trad] Usage : /trad | /trad add <mot> = <traduction> "
			.. "| /trad out | /trad off")
		return true
	end,
})

return
