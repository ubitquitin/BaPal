local M = {}

-- Returns nil when world/source data is temporarily unavailable.
function M.read()
    local ok, result = pcall(function()
        if not World.IsAvailable() then return nil end
        local player = Player.GetEntity()
        if not player then return nil end
        local coord = player.coordGrid
        if not coord then return nil end
        local instanced = World.IsRegion()
        local source = coord
        if instanced then
            source = World.GetRegionSourceForCoordGrid(coord)
            if not source then return nil end
        end
        local x, z, level = source.x, source.z, source.level
        local sx, sz = math.floor(x / 64), math.floor(z / 64)
        return { instanced = instanced, x = x, z = z, level = level,
            squareX = sx, squareZ = sz,
            key = string.format("%d,%d,%d", level, sx, sz),
            zoneX = math.floor(x / 8), zoneZ = math.floor(z / 8) }
    end)
    if ok then return result end
    return nil, tostring(result)
end

function M.classify(location, squares)
    if not location then return nil end
    if not location.instanced then return "outside" end
    return squares[location.key] or "outside"
end

return M
