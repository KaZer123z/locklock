-- FSProtect | discord.gg/fsprotect
--
-- util.lua
-- This file Provides some utility functions

local logger = require("logger");
local bit32  = require("fsprotect.bit").bit32;

-- Déclaration forward de fsprotect pour éviter la récursion
local fsprotect = {
    pipeline = nil
}

-- Fonction pour initialiser fsprotect plus tard
local function init_fsprotect()
    if not fsprotect.pipeline then
        local status, module = pcall(function()
            -- Charger uniquement le pipeline, pas tout le module
            return require("fsprotect.pipeline")
        end)
        
        if status and module then
            fsprotect.pipeline = module
        else
            logger:error("Failed to load pipeline: " .. tostring(module))
        end
    end
end

-- FSProtect | discord.gg/fsprotect
--
-- util.lua
-- This file Provides some utility functions

-- Déclaration forward de nos dépendances
local logger, bit32

-- Fonction d'initialisation sécurisée
local function init_dependencies()
    if not logger then
        logger = require("logger")
    end
    if not bit32 then
        bit32 = require("fsprotect.bit").bit32
    end
end

-- Initialiser les dépendances
init_dependencies()

-- Constantes
local MAX_UNPACK_COUNT = 195;

local function get_escrow_ignore_files(manifest_path)
    local escrow_files = {}
    
    -- Try to open the manifest file
    local f = io.open(manifest_path, "r")
    if not f then return escrow_files end
    
    local content = f:read("*all")
    f:close()
    
    -- Find escrow_ignore block
    local escrow_block = content:match("escrow_ignore%s*{([^}]*)}")
    if escrow_block then
        -- Extract filenames (handling both quote types)
        for filename in escrow_block:gmatch('["\']([^"\']+)["\']') do
            escrow_files[filename] = true
        end
    end
    
    return escrow_files
end

local function should_exclude_file(filepath, manifest_dir)
    -- Always exclude fxmanifest.lua and __resource.lua
    if filepath:match("[/\\]?fxmanifest%.lua$") or filepath:match("[/\\]?__resource%.lua$") then
        return true
    end
    
    -- Look for fxmanifest.lua in the same directory
    local manifest_path = manifest_dir and manifest_dir .. "/fxmanifest.lua" or "fxmanifest.lua"
    local escrow_files = get_escrow_ignore_files(manifest_path)
    
    -- Extract filename from path
    local filename = filepath:match("[/\\]?([^/\\]+)$")
    
    -- Check if file is in escrow_ignore
    return escrow_files[filename] or false
end

local function process_zip(inputPath, outputPath, config)
    -- Create temporary directory with a unique name
    local temp_dir = os.tmpname():gsub("[/\\]", "_") -- Sanitize path
    temp_dir = os.getenv("TEMP") or os.getenv("TMP") or "." -- Use system temp dir
    temp_dir = temp_dir .. "/fsprotect_" .. os.time() .. "_" .. math.random(1000, 9999)
    
    -- Create directory
    if package.config:sub(1,1) == "\\" then
        os.execute(string.format('mkdir "%s" 2>nul', temp_dir))
    else
        os.execute(string.format('mkdir -p "%s"', temp_dir))
    end
    
    -- Extract ZIP using system commands
    if package.config:sub(1,1) == "\\" then
        -- Windows
        local status = os.execute(string.format('powershell -NoProfile -Command "Expand-Archive -LiteralPath \'%s\' -DestinationPath \'%s\' -Force"', inputPath:gsub("/", "\\"), temp_dir:gsub("/", "\\")))
        if not status then
            logger:error("Failed to extract ZIP file. Please check if PowerShell is available and the file is not corrupted.")
            return false
        end
    else
        -- Linux/Unix
        local status = os.execute(string.format('unzip -o "%s" -d "%s"', inputPath, temp_dir))
        if not status then
            logger:error("Failed to extract ZIP file. Please check if unzip is installed and the file is not corrupted.")
            return false
        end
    end
    
    -- Process each .lua file
    local function process_directory(dir)
        local function normalize_path(path)
            -- Remove leading ./ and ensure proper path separators
            path = path:gsub("^%./", ""):gsub("\\", "/")
            -- Ensure the path is absolute
            if not path:match("^/") and not path:match("^%a:") then
                path = dir .. "/" .. path
            end
            return path
        end

        local function list_files(d)
            if package.config:sub(1,1) == "\\" then
                local p = io.popen(string.format('powershell -NoProfile -Command "Get-ChildItem -Path \'%s\' -Recurse -File | Select-Object FullName"', d:gsub("/", "\\")))
                if p then
                    local files = {}
                    for line in p:lines() do
                        if line:match("FullName") then goto continue end
                        table.insert(files, normalize_path(line:gsub("\\", "/")))
                        ::continue::
                    end
                    p:close()
                    return files
                end
            else
                local p = io.popen(string.format('cd "%s" && find . -type f', d))
                if p then
                    local files = {}
                    for line in p:lines() do
                        table.insert(files, normalize_path(line))
                    end
                    p:close()
                    return files
                end
            end
            return {}
        end

        for _, path in ipairs(list_files(dir)) do
            if path:match("%.lua$") and not should_exclude_file(path, dir) then
                -- Skip manifest and resource files
                if path:match("fxmanifest%.lua$") or path:match("__resource%.lua$") then
                    logger:info("Skipping manifest file: " .. path)
                    goto continue
                end

                -- Obfuscate the file
                local f = io.open(path, "r")
                if f then
                    local content = f:read("*all")
                    f:close()
                    
                    -- Check if content is valid Lua
                    local load_status, _ = load(content)
                    if not load_status then
                        logger:error("Invalid Lua syntax in file: " .. path)
                        goto continue
                    end
                    
                    -- Initialiser fsprotect si nécessaire
                    init_fsprotect()

                    -- Vérifier que le pipeline a été chargé correctement
                    if not fsprotect.pipeline then
                        logger:error("Pipeline module not available")
                        goto continue
                    end

                    -- Obfuscate content using Prometheus pipeline with detailed error handling
                    local status, result = pcall(function()
                        -- Vérifier la configuration
                        if not config then
                            error("Configuration is missing")
                        end
                        
                        -- Appeler le pipeline avec la configuration
                        local obfuscated = fsprotect.pipeline.process(content, config)
                        if not obfuscated then
                            error("Pipeline returned no output")
                        end
                        return obfuscated
                    end)

                    if status then
                        -- Save obfuscated content
                        local f = io.open(path, "w")
                        if f then
                            f:write(result)
                            f:close()
                            logger:info("Successfully processed: " .. path)
                        else
                            logger:error("Failed to write to file: " .. path)
                        end
                    else
                        local error_msg = tostring(result)
                        logger:error(string.format("Failed to obfuscate %s: %s", path, error_msg))
                    end
                else
                    logger:error("Failed to open file: " .. path)
                end
                ::continue::
            end
        end
    end
    
    process_directory(temp_dir)
    
    -- Create new ZIP
    if package.config:sub(1,1) == "\\" then
        -- Windows
        if not os.execute(string.format('powershell -NoProfile -Command "Compress-Archive -Path \'%s\\*\' -DestinationPath \'%s\' -Force"', temp_dir:gsub("/", "\\"), outputPath:gsub("/", "\\"))) then
            logger:error("Failed to create ZIP file. Please check if you have write permissions.")
            return false
        end
    else
        -- Linux/Unix
        if not os.execute(string.format('cd "%s" && zip -r "%s" * 2>/dev/null', temp_dir, outputPath)) then
            logger:error("Failed to create ZIP file. Please check if zip is installed and you have write permissions.")
            return false
        end
    end
    
    -- Cleanup
    if package.config:sub(1,1) == "\\" then
        os.execute(string.format('powershell -NoProfile -Command "Remove-Item -Path \'%s\' -Recurse -Force"', temp_dir:gsub("/", "\\")))
    else
        os.execute(string.format('rm -rf "%s"', temp_dir))
    end
    
    return true
end

local function lookupify(tb)
	local tb2 = {};
	for _, v in ipairs(tb) do
		tb2[v] = true
	end
	return tb2
end

local function unlookupify(tb)
	local tb2 = {};
	for v, _ in pairs(tb) do
		table.insert(tb2, v);
	end
	return tb2;
end

local function escape(str)
	return str:gsub(".", function(char)
		if char:match("[^ %-~\n\t\a\b\v\r\"\']") then -- Check if non Printable ASCII Character
			return string.format("\\%03d", string.byte(char))
		end
		if(char == "\\") then
			return "\\\\";
		end
		if(char == "\n") then
			return "\\n";
		end
		if(char == "\r") then
			return "\\r";
		end
		if(char == "\t") then
			return "\\t";
		end
		if(char == "\a") then
			return "\\a";
		end
		if(char == "\b") then
			return "\\b";
		end
		if(char == "\v") then
			return "\\v";
		end
		if(char == "\"") then
			return "\\\"";
		end
		if(char == "\'") then
			return "\\\'";
		end
		return char;
	end)
end

local function chararray(str)
	local tb = {};
	for i = 1, str:len(), 1 do
		table.insert(tb, str:sub(i, i));
	end
	return tb;
end

local function keys(tb)
	local keyset={}
	local n=0
	for k,v in pairs(tb) do
		n=n+1
		keyset[n]=k
	end
	return keyset
end

local utf8char;
do
	local string_char = string.char
	function utf8char(cp)
	  if cp < 128 then
		return string_char(cp)
	  end
	  local suffix = cp % 64
	  local c4 = 128 + suffix
	  cp = (cp - suffix) / 64
	  if cp < 32 then
		return string_char(192 + cp, c4)
	  end
	  suffix = cp % 64
	  local c3 = 128 + suffix
	  cp = (cp - suffix) / 64
	  if cp < 16 then
		return string_char(224 + cp, c3, c4)
	  end
	  suffix = cp % 64
	  cp = (cp - suffix) / 64
	  return string_char(240 + cp, 128 + suffix, c3, c4)
	end
  end

local function shuffle(tb)
	for i = #tb, 2, -1 do
		local j = math.random(i)
		tb[i], tb[j] = tb[j], tb[i]
	end
	return tb
end
local function shuffle_string(str)
    local len = #str
    local t = {}
    for i = 1, len do
        t[i] = string.sub(str, i, i)
    end
    for i = 1, len do
        local j = math.random(i, len)
        t[i], t[j] = t[j], t[i]
    end
    return table.concat(t)
end

local function readDouble(bytes) 
	local sign = 1
	local mantissa = bytes[2] % 2^4
	for i = 3, 8 do
		mantissa = mantissa * 256 + bytes[i]
	end
	if bytes[1] > 127 then sign = -1 end
	local exponent = (bytes[1] % 128) * 2^4 + math.floor(bytes[2] / 2^4)

	if exponent == 0 then
		return 0
	end
	mantissa = (math.ldexp(mantissa, -52) + 1) * sign
	return math.ldexp(mantissa, exponent - 1023)
end

local function writeDouble(num)
	local bytes = {0,0,0,0, 0,0,0,0}
	if num == 0 then
		return bytes
	end
	local anum = math.abs(num)

	local mantissa, exponent = math.frexp(anum)
	exponent = exponent - 1
	mantissa = mantissa * 2 - 1
	local sign = num ~= anum and 128 or 0
	exponent = exponent + 1023

	bytes[1] = sign + math.floor(exponent / 2^4)
	mantissa = mantissa * 2^4
	local currentmantissa = math.floor(mantissa)
	mantissa = mantissa - currentmantissa
	bytes[2] = (exponent % 2^4) * 2^4 + currentmantissa
	for i= 3, 8 do
		mantissa = mantissa * 2^8
		currentmantissa = math.floor(mantissa)
		mantissa = mantissa - currentmantissa
		bytes[i] = currentmantissa
	end
	return bytes
end

local function writeU16(u16)
	if (u16 < 0 or u16 > 65535) then
		logger:error(string.format("u16 out of bounds: %d", u16));
	end
	local lower = bit32.band(u16, 255);
	local upper = bit32.rshift(u16, 8);
	return {lower, upper}
end

local function readU16(arr)
	return bit32.bor(arr[1], bit32.lshift(arr[2], 8));
end

local function writeU24(u24)
	if(u24 < 0 or u24 > 16777215) then
		logger:error(string.format("u24 out of bounds: %d", u24));
	end
	
	local arr = {};
	for i = 0, 2 do
		arr[i + 1] = bit32.band(bit32.rshift(u24, 8 * i), 255);
	end
	return arr;
end

local function readU24(arr)
	local val = 0;

	for i = 0, 2 do
		val = bit32.bor(val, bit32.lshift(arr[i + 1], 8 * i));
	end

	return val;
end

local function writeU32(u32)
	if(u32 < 0 or u32 > 4294967295) then
		logger:error(string.format("u32 out of bounds: %d", u32));
	end

	local arr = {};
	for i = 0, 3 do
		arr[i + 1] = bit32.band(bit32.rshift(u32, 8 * i), 255);
	end
	return arr;
end

local function readU32(arr)
	local val = 0;

	for i = 0, 3 do
		val = bit32.bor(val, bit32.lshift(arr[i + 1], 8 * i));
	end

	return val;
end

local function bytesToString(arr)
	local length = arr.n or #arr;

	if length < MAX_UNPACK_COUNT then
		return string.char(table.unpack(arr))
	end

	local str = "";
	local overflow = length % MAX_UNPACK_COUNT;

	for i = 1, (#arr - overflow) / MAX_UNPACK_COUNT do
		str = str .. string.char(table.unpack(arr, (i - 1) * MAX_UNPACK_COUNT + 1, i * MAX_UNPACK_COUNT));
	end

	return str..(overflow > 0 and string.char(table.unpack(arr, length - overflow + 1, length)) or "");
end

local function isNaN(n)
	return type(n) == "number" and n ~= n;
end

local function isInt(n)
	return math.floor(n) == n;
end

local function isU32(n)
	return n >= 0 and n <= 4294967295 and isInt(n);
end

local function toBits(num)
    -- returns a table of bits, least significant first.
    local t={} -- will contain the bits
	local rest;
    while num>0 do
        rest=math.fmod(num,2)
        t[#t+1]=rest
        num=(num-rest)/2
    end
    return t
end


local function readonly(obj)
	local r = newproxy(true);
	getmetatable(r).__index = obj;
	return r;
end

-- Initialiser fsprotect avant l'export
init_fsprotect()

return {
	lookupify = lookupify,
	unlookupify = unlookupify,
	escape = escape,
	chararray = chararray,
	keys = keys,
	shuffle = shuffle,
	shuffle_string = shuffle_string,
	readDouble = readDouble,
	writeDouble = writeDouble,
	readU16 = readU16,
	writeU16 = writeU16,
	readU32 = readU32,
	writeU32 = writeU32,
	readU24 = readU24,
	writeU24 = writeU24,
	isNaN = isNaN,
	isU32 = isU32,
	isInt = isInt,
	utf8char = utf8char,
	toBits = toBits,
	bytesToString = bytesToString,
	readonly = readonly,
	should_exclude_file = should_exclude_file,
	get_escrow_ignore_files = get_escrow_ignore_files,
	process_zip = process_zip,
    -- Ajouter le pipeline à l'export
    pipeline = fsprotect.pipeline
}
