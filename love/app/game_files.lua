-- The files the game ships with, read through LOVE; a selftest hands App its own reader instead.
local GameFiles = {}

function GameFiles.new()
    return {
        read = function(_, path)
            local data, error_message = love.filesystem.read(path)
            assert(data, error_message or ("cannot read " .. path))
            return data
        end,
        list = function(_, path)
            return love.filesystem.getDirectoryItems(path)
        end,
        exists = function(_, path)
            return love.filesystem.getInfo(path) ~= nil
        end,
    }
end

return GameFiles
