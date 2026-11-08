local RuleChecker = {}
RuleChecker.__index = RuleChecker

function RuleChecker.new(negative_shift_limit)
  local self = setmetatable({}, RuleChecker)
  self.negative_shift_limit = negative_shift_limit or 5
  return self
end

-- Loss when the player shifts down too many times (back to tutorial Hell) or
-- runs out of points. Either way the point table applies: shift down, zero pts.
function RuleChecker:check_loss(negative_shifts, score)
  if negative_shifts > self.negative_shift_limit then
    return true, "Too many negative shifts - returned to tutorial Hell"
  end
  if score ~= nil and score < 0 then
    return true, "Out of points - shift down and start fresh"
  end
  return false, nil
end

function RuleChecker:check_win(book_collected)
  if book_collected then
    return true, "Level complete! Found a good book."
  end
  return false, nil
end

return RuleChecker
