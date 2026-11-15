-- Simple module load test to catch syntax errors without running full game
-- This validates that all new modules can be loaded without errors

print("Testing module loads...")

local function safe_require(name)
  local ok, result = pcall(require, name)
  if ok then
    print("✓ " .. name .. " loaded successfully")
    return result
  else
    print("✗ " .. name .. " failed to load:")
    print("  " .. tostring(result))
    return nil
  end
end

-- Test each new/modified module
print("\n[Loading new modules]")
local Physics = safe_require("physics")
local Shaders = safe_require("shaders")

print("\n[Loading modified modules]")
local RuleChecker = safe_require("rule_checker")
local Grader = safe_require("grader")
local Scoring = safe_require("scoring")
local Level = safe_require("level")
local Entities = safe_require("entities")
local Effects = safe_require("effects")

-- Quick structural checks
print("\n[Verifying module structure]")

if Physics then
  local functions = {"new", "spawn", "update", "steer", "cell", "offset", "remove", "snap_to_grid",
    "enable_platformer", "place_on_platform", "drive", "jump", "platform_cell"}
  for _, fn in ipairs(functions) do
    if type(Physics[fn]) == "function" then
      print("✓ Physics." .. fn)
    else
      print("✗ Physics." .. fn .. " missing or not a function")
    end
  end
end

if Shaders then
  local functions = {"new", "load", "set_active", "update_uniforms", "composite_with_effect"}
  for _, fn in ipairs(functions) do
    if type(Shaders[fn]) == "function" then
      print("✓ Shaders." .. fn)
    else
      print("✗ Shaders." .. fn .. " missing or not a function")
    end
  end
end

print("\n✓ Module load test complete")
