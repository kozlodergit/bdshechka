local baseUrl = "https://raw.githubusercontent.com/kozlodergit/bdshechka/main/"
local HttpService = game:GetService("HttpService")

local files = {
    "аим_дб.luau",
    "дб.luau",
    "дб_сайлент.luau",
    "дб_флай.luau",
}

assert(type(loadstring) == "function", "loadstring is unavailable")

for _, filename in ipairs(files) do
    local name = filename

    task.spawn(function()
        local ok, err = pcall(function()
            local source = game:HttpGet(baseUrl .. HttpService:UrlEncode(name))
            local chunk, compileError = loadstring(source, "@" .. name)
            assert(chunk, tostring(compileError))
            chunk()
        end)

        if not ok then
            warn("[bdshechka] " .. name .. ": " .. tostring(err))
        end
    end)
end
