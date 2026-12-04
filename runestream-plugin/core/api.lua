local M = {}

local json = require("zyklib/json")

local function urlEncode(str)
    return (string.gsub(tostring(str), "[^%w%-%.%_%~]", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

local function query(params)
    local parts = {}
    for _, pair in ipairs(params) do
        parts[#parts + 1] = urlEncode(pair[1]) .. "=" .. urlEncode(pair[2])
    end
    return table.concat(parts, "&")
end

function M.allowed()
    return Plugin.HasPermission(PluginPermissions.httpAccess)
end

local function decode(body)
    if body == nil or body == "" then
        return nil
    end

    local ok, data = pcall(json.decode, body)
    if not ok then
        return nil
    end
    return data
end

local function describe(request)
    if request.cancelled then
        return { ok = false, message = "cancelled" }
    end
    if request.timedOut then
        return { ok = false, message = "the relay did not answer in time" }
    end
    if not request.successful or request.responseCode == nil
        or request.responseCode < 200 or request.responseCode >= 300 then
        local detail = request.errorInfo
        if detail == nil or detail == "" then
            detail = "could not reach the relay"
        end
        return { ok = false, status = request.responseCode, message = detail }
    end
    return { ok = true, status = request.responseCode, message = "ok" }
end

local function call(path, method, bodyTable, done)
    if not M.allowed() then
        done({ ok = false, message = "httpAccess permission is not enabled" }, nil)
        return nil
    end

    local ok, request = pcall(function()
        return HTTPRequest.new(Plugin.urls.relay, path)
    end)

    if not ok then
        done({ ok = false, message = tostring(request) }, nil)
        return nil
    end

    local function finish()
        local result = describe(request)
        done(result, decode(request.data))
    end

    if method == "POST" then
        request:AddHeader("Content-Type", "application/json")
        request:Post(json.encode(bodyTable or {}), finish, finish)
    else
        request:Get(finish, finish)
    end

    return request
end

function M.check(channels, done)
    return call("/check", "POST", { channels = channels }, function(result, data)
        done(result, (result.ok and data and data.channels) or {})
    end)
end

function M.chat(platform, channel, since, done)
    local path = "/chat?" .. query({
        { "platform", platform },
        { "channel", channel },
        { "since", tostring(since or 0) },
    })
    return call(path, "GET", nil, function(result, data)
        done(result, result.ok and data or { messages = {}, next_cursor = since or 0 })
    end)
end

return M
