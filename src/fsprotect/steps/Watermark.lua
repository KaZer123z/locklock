-- FSProtect | discord.gg/fsprotect
--
-- Watermark.lua
--
-- This Script provides a Step that will add a watermark to the script

local Step = require("fsprotect.step");
local Ast = require("fsprotect.ast");
local Scope = require("fsprotect.scope");

local Watermark = Step:extend();
Watermark.Description = "This Step will add a watermark to the script";
Watermark.Name = "Watermark";

Watermark.SettingsDescriptor = {
  Content = {
    name = "Content",
    description = "The Content of the Watermark",
    type = "string",
    default = "FSProtect | discord.gg/fsprotect",
  },
  CustomVariable = {
    name = "Custom Variable",
    description = "The Variable that will be used for the Watermark",
    type = "string",
    default = "_WATERMARK",
  }
}

function Watermark:init(settings)
	
end

function Watermark:apply(ast)
  -- Add watermark as a comment at the beginning of the file
  local watermarkComment = Ast.CommentStatement(self.Content);
  table.insert(ast.body.statements, 1, watermarkComment);

  -- Also add it as a hidden variable for additional protection
  local body = ast.body;
  if string.len(self.Content) > 0 then
    local scope, variable = ast.globalScope:resolve(self.CustomVariable);
    local watermark = Ast.AssignmentVariable(ast.globalScope, variable);

    local functionScope = Scope:new(body.scope);
    functionScope:addReferenceToHigherScope(ast.globalScope, variable);
    
    local arg = functionScope:addVariable();
    local statement = Ast.AssignmentStatement({
      watermark
    }, {
      Ast.StringExpression(self.Content)
    });

    table.insert(ast.body.statements, 2, statement);
  end
  
  return ast;
end

return Watermark;