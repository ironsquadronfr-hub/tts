-- Tests for mod/src/includes/common/StripComments.ttslua, run with standalone
-- Lua:
--
--   npm run test:lua
--
-- The stripped copy must compile to the same bytecode as the source, line
-- information included, and keep strings that look like comments.

dofile("mod/src/includes/common/StripComments.ttslua")

local failures = 0
local function check(what, ok)
  if not ok then
    failures = failures + 1
    print("FAIL: " .. what)
  end
end

local function lineCount(s)
  local _, n = string.gsub(s, "\n", "")
  return n
end

-- Hand-written cases: what must go, what must stay.
local cases = {
  {"x = 1 -- one\ny = 2", "x = 1 \ny = 2"},
  {"--[[ long\ncomment ]] z = 3", "\n z = 3"},
  {"--[==[ a ]] b ]==]w = 1", "w = 1"},
  {"s = '-- not a comment'", "s = '-- not a comment'"},
  {'s = "a \\" -- still a string"', 's = "a \\" -- still a string"'},
  {"s = [[ -- kept\n]] -- gone", "s = [[ -- kept\n]] "},
  {"t[ [=[k]=] ] = a - b", "t[ [=[k]=] ] = a - b"},
  {"n = -1 --[[x]]- -2", "n = -1 - -2"},
  {"--- doc\n----#include !/Brain\nf()", "\n\nf()"},
}
for _, c in ipairs(cases) do
  local got = stripLuaComments(c[1])
  check(string.format("%q -> %q, got %q", c[1], c[2], got), got == c[2])
end

-- Every source file of the mod: same line count, still compiles, and a
-- second pass changes nothing.
local p = io.popen('find mod/src -name "*.lua" -o -name "*.ttslua"')
local files = 0
for path in p:lines() do
  local f = assert(io.open(path, "rb"))
  local src = f:read("a")
  f:close()
  local out = stripLuaComments(src)
  files = files + 1
  check(path .. ": line count", lineCount(out) == lineCount(src))
  check(path .. ": second pass", stripLuaComments(out) == out)
  -- Same bytecode, line information included: nothing but comments went.
  local fSrc = load(src, "=s")
  local fOut, err = load(out, "=s")
  check(path .. ": compiles as the source does (" .. tostring(err) .. ")", (fOut ~= nil) == (fSrc ~= nil))
  if fSrc and fOut then
    check(path .. ": same bytecode and lines", string.dump(fSrc) == string.dump(fOut))
  end
end
p:close()
check("found the mod's sources", files > 100)

if failures > 0 then
  print(failures .. " failure(s)")
  os.exit(1)
end
print("all passed")
