-- Minimal tweening: easing curves plus a manager that animates numeric fields.
local Tween = {}
Tween.__index = Tween

local c1 = 1.70158
local c3 = c1 + 1

Tween.ease = {
  linear = function(t) return t end,
  outQuad = function(t) return 1 - (1 - t) * (1 - t) end,
  outCubic = function(t) return 1 - (1 - t) ^ 3 end,
  inOutQuad = function(t) return t < 0.5 and 2 * t * t or 1 - (-2 * t + 2) ^ 2 / 2 end,
  -- Overshoots past 1 before settling: the "pop" used when a tile rises.
  outBack = function(t) return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2 end,
}

function Tween.new()
  return setmetatable({ active = {} }, Tween)
end

-- Animate obj[key] from its current value to `to`.
function Tween:to(obj, key, to, duration, ease, delay)
  for index = #self.active, 1, -1 do
    local other = self.active[index]
    if other.obj == obj and other.key == key then table.remove(self.active, index) end
  end
  self.active[#self.active + 1] = {
    obj = obj,
    key = key,
    from = obj[key],
    to = to,
    duration = duration,
    ease = Tween.ease[ease or "outQuad"],
    delay = delay or 0,
    elapsed = 0,
  }
end

function Tween:update(dt)
  for index = #self.active, 1, -1 do
    local tween = self.active[index]
    if tween.delay > 0 then
      tween.delay = tween.delay - dt
    else
      tween.elapsed = tween.elapsed + dt
      local t = math.min(1, tween.elapsed / tween.duration)
      tween.obj[tween.key] = tween.from + (tween.to - tween.from) * tween.ease(t)
      if t >= 1 then table.remove(self.active, index) end
    end
  end
end

return Tween
