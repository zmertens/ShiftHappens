-- Audio cues: soft synthesized chimes (no extra asset files) plus music.
local Audio = {}
Audio.__index = Audio

local RATE = 22050
-- C major pentatonic, two octaves: every combo step stays pleasant.
local SCALE = { 261.63, 293.66, 329.63, 392.00, 440.00, 523.25, 587.33, 659.25, 783.99, 880.00 }

local function chime(frequency, duration, volume)
  local samples = math.floor(RATE * duration)
  local data = love.sound.newSoundData(samples, RATE, 16, 1)
  for i = 0, samples - 1 do
    local t = i / RATE
    local envelope = math.min(1, t * 200) * math.exp(-t * 6 / duration)
    local wave = math.sin(2 * math.pi * frequency * t)
        + 0.35 * math.sin(4 * math.pi * frequency * t)
        + 0.12 * math.sin(6 * math.pi * frequency * t)
    data:setSample(i, wave * envelope * volume * 0.5)
  end
  return love.audio.newSource(data, "static")
end

function Audio.new(config)
  local self = setmetatable({}, Audio)
  self.volume = (config.audio_volume or 50) / 100
  self.notes, self.queue = {}, {}
  for index, frequency in ipairs(SCALE) do
    self.notes[index] = chime(frequency, 0.6, self.volume)
  end
  self.boink = config.boink and love.audio.newSource(config.boink, "static") or nil
  if config.music then
    self.music = love.audio.newSource(config.music, "stream")
    self.music:setLooping(true)
    self.music:setVolume(self.volume * 0.4)
    self.music:play()
  end
  return self
end

function Audio:note(index, pitch)
  local source = self.notes[math.max(1, math.min(#self.notes, index))]:clone()
  source:setPitch(pitch or 1)
  source:play()
end

function Audio:arpeggio(first, count, step)
  for i = 0, count - 1 do
    local index = first + i * (step or 1)
    local source = self.notes[math.max(1, math.min(#self.notes, index))]:clone()
    source:setVolume(self.volume)
    -- LÖVE has no scheduler; stagger starts with a tiny queue drained in update().
    self.queue[#self.queue + 1] = { source = source, delay = i * 0.08 }
  end
end

function Audio:update(dt)
  for index = #self.queue, 1, -1 do
    local entry = self.queue[index]
    entry.delay = entry.delay - dt
    if entry.delay <= 0 then
      entry.source:play()
      table.remove(self.queue, index)
    end
  end
end

-- Maps a game event to a sound. `combo` climbs the scale on rapid completions.
function Audio:play(event, combo)
  if event == "tile" then
    self:note(1 + ((combo or 1) - 1) % #self.notes)
  elseif event == "book" then
    self:arpeggio(4, 3)
  elseif event == "snake" then
    if self.boink then
      local source = self.boink:clone()
      source:setPitch(0.8 + math.random() * 0.4)
      source:play()
    else
      self:note(2, 0.5)
    end
  elseif event == "cheese" then
    self:arpeggio(3, 4, 2)
  elseif event == "level" then
    self:arpeggio(1, 8)
  elseif event == "shift" then
    self:note(3 + (combo or 1) * 2, 1)
  end
end

return Audio
