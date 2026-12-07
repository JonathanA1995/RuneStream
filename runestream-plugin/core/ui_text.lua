local M = {}

function M.componentText(component)
    if type(component.text) == "string" then
        return component.text
    end
    if type(component.content) == "string" then
        return component.content
    end
    return nil
end

return M
