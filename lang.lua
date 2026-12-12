-- Détection de langue + lexique de traduction local (aucun accès réseau en CSM)

local phrasebook = dofile(aio.modpath .. "phrasebook.lua")

local lang = {}
aio.lang = lang

local user_dict = nil

local function load_user_dict()
	if user_dict then
		return user_dict
	end
	local raw = aio.storage:get_string("user_dict")
	user_dict = core.parse_json(raw ~= "" and raw or "{}") or {}
	return user_dict
end

local function dict_for(target)
	return phrasebook[target] or {}
end

local function user_for(target)
	local u = load_user_dict()
	if not u[target] then
		u[target] = {}
	end
	return u[target]
end

function lang.target()
	local ok, locale, code = pcall(core.get_language)
	if ok and code and code ~= "" then
		return code
	end
	return "en"
end

function lang.out_lang()
	return aio.settings.out_lang
end

-- Mots courants par langue pour deviner la langue d'un message
local STOPWORDS = {
	en = {"the", "and", "is", "are", "you", "to", "of", "it", "this", "that", "have",
		"not", "with", "for", "what", "how", "hey", "hi", "ok", "my", "me", "we",
		"can", "don't", "i'm", "it's", "thanks", "please", "guys"},
	fr = {"le", "la", "les", "un", "une", "des", "je", "tu", "il", "elle", "est", "et",
		"pas", "pour", "avec", "ça", "oui", "non", "bonjour", "salut", "mais", "vous",
		"nous", "c'est", "je", "tu", "on", "quoi", "ou", "où", "merci", "ok", "ben"},
	es = {"el", "los", "que", "es", "yo", "no", "con", "para", "pero", "muy", "hola",
		"gracias", "por", "qué", "cómo", "dónde", "está", "una", "uno", "tú"},
	de = {"der", "die", "das", "und", "ist", "nicht", "ich", "du", "mit", "für", "aber",
		"hallo", "danke", "wo", "wie", "ein", "eine", "auch", "noch", "ja", "nein"},
	it = {"il", "lo", "che", "non", "sono", "con", "per", "ma", "ciao", "grazie",
		"dove", "come", "perché", "un", "una", "anche", "più"},
	pt = {"os", "as", "um", "uma", "não", "com", "para", "mas", "olá", "obrigado",
		"onde", "como", "porque", "também", "você"},
}

local function normalize(s)
	return (s:gsub("’", "'"))
end

local WORD_CHARS = "[^%w'\128-\255]"

function lang.tokenize(text)
	local toks = {}
	for tok in normalize(text):lower():gmatch("[^%s]+") do
		toks[#toks + 1] = tok
	end
	return toks
end

local function core_word(tok)
	local prefix = tok:match("^" .. WORD_CHARS .. "*") or ""
	local suffix = tok:match(WORD_CHARS .. "*$") or ""
	local corew = tok:sub(#prefix + 1, #tok - #suffix)
	if corew == "" then
		return nil
	end
	return prefix, corew:lower(), suffix
end

-- Retourne le code de langue deviné, ou nil
function lang.detect(text)
	local scores = {}
	for _, tok in ipairs(lang.tokenize(text)) do
		local _, w = core_word(tok)
		if w and #w > 1 then
			for code, words in pairs(STOPWORDS) do
				for _, sw in ipairs(words) do
					if w == sw then
						scores[code] = (scores[code] or 0) + 1
					end
				end
			end
		end
	end
	local best, best_score
	for code, score in pairs(scores) do
		if not best_score or score > best_score then
			best, best_score = code, score
		end
	end
	return best
end

lang.split_word = core_word

function lang.lookup(word, target)
	if not word or word == "" then
		return nil
	end
	local u = user_for(target)
	return u[word] or dict_for(target)[word]
end

function lang.translate_word(tok, target)
	local prefix, w, suffix = core_word(tok)
	if not w then
		return nil
	end
	local tr = lang.lookup(w, target)
	if not tr then
		return nil
	end
	if tok:sub(#prefix + 1, #prefix + 1):match("%u") then
		tr = tr:sub(1, 1):upper() .. tr:sub(2)
	end
	return prefix .. tr .. suffix
end

-- Traduit mot à mot ce qui existe dans le lexique ; garde le reste tel quel.
-- Retourne (texte, true si au moins un mot a été traduit)
function lang.translate_text(text, target)
	local out = {}
	local changed = false
	for tok in normalize(text):gmatch("[^%s]+") do
		local tr = lang.translate_word(tok, target)
		if tr then
			out[#out + 1] = tr
			changed = true
		else
			out[#out + 1] = tok
		end
	end
	return table.concat(out, " "), changed
end

function lang.add(word, translation, target)
	target = target or lang.target()
	local u = load_user_dict()
	u[target][word:lower()] = translation
	aio.storage:set_string("user_dict", core.write_json(u))
	return target
end

return
