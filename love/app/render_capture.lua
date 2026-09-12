local RenderCapture = {}

local OUTPUT = "scratch/screenshots/love-offscreen.png"

function RenderCapture.refuse(reason)
    io.stderr:write("LÖVE frame capture refused: " .. tostring(reason) .. "\n")
end

function RenderCapture.request()
    love.graphics.captureScreenshot(function(image_data)
        local encoded = image_data:encode("png")
        local file, open_error = io.open(OUTPUT, "wb")
        assert(file, "cannot open " .. OUTPUT .. ": " .. tostring(open_error))
        assert(file:write(encoded:getString()), "cannot write " .. OUTPUT)
        assert(file:close(), "cannot close " .. OUTPUT)
        love.event.quit(0)
    end)
end

return RenderCapture
