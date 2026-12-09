local shquote
shquote = function(s)
  return "'" .. (tostring(s)):gsub("'", "'\\''") .. "'"
end
local sql_quote
sql_quote = function(value)
  if value == nil then
    return "NULL"
  end
  if type(value) == "number" then
    return tostring(value)
  end
  return "'" .. (tostring(value)):gsub("'", "''") .. "'"
end
local escape_off = nil
local has_escape_off
has_escape_off = function()
  if not (escape_off == nil) then
    return escape_off
  end
  escape_off = false
  local pipe = io.popen("sqlite3 -escape off :memory: 'select 1' 2>/dev/null", "r")
  if pipe then
    local out = pipe:read("*a")
    pipe:close()
    escape_off = (out:match("^%s*1%s*$")) and true or false
  end
  return escape_off
end
local parse_quote
parse_quote = function(out)
  local rows = { }
  local row = { }
  local column = 0
  local i = 1
  local n = #out
  while i <= n do
    local c = out:sub(i, i)
    if c == "'" then
      i = i + 1
      local buf = { }
      while i <= n do
        if out:sub(i, i + 1) == "''" then
          buf[#buf + 1] = "'"
          i = i + 2
        elseif out:sub(i, i) == "'" then
          i = i + 1
          break
        else
          buf[#buf + 1] = out:sub(i, i)
          i = i + 1
        end
      end
      column = column + 1
      row[column] = table.concat(buf)
    else
      local j = i
      while j <= n and out:sub(j, j) ~= "," and out:sub(j, j) ~= "\n" and out:sub(j, j) ~= "\r" do
        j = j + 1
      end
      local token = out:sub(i, j - 1)
      column = column + 1
      if (token:upper()) == "NULL" then
        row[column] = nil
      else
        row[column] = (tonumber(token) or token)
      end
      i = j
    end
    c = out:sub(i, i)
    if c == "," then
      i = i + 1
    elseif c == "\n" or c == "\r" then
      i = i + 1
      if c == "\r" and out:sub(i, i) == "\n" then
        i = i + 1
      end
      if column > 0 then
        rows[#rows + 1] = row
      end
      row = { }
      column = 0
    end
  end
  if column > 0 then
    rows[#rows + 1] = row
  end
  return rows
end
local open
open = function(path)
  local escape
  if has_escape_off() then
    escape = "-escape off "
  else
    escape = ""
  end
  local run
  run = function(sql)
    local cmd = "sqlite3 -readonly -noheader " .. escape .. "-cmd '.mode quote' " .. shquote(path) .. " " .. shquote(sql)
    local pipe = io.popen(cmd, "r")
    if not (pipe) then
      return nil, "sqlite3 indisponible"
    end
    local out = pipe:read("*a")
    pipe:close()
    return out, nil
  end
  return {
    prepare = function(_, sql)
      local args = { }
      local rows = nil
      local index = 0
      local stmt = { }
      stmt.reset = function()
        rows = nil
        index = 0
        return true
      end
      stmt.bind = function(_, ...)
        args = {
          ...
        }
        return true
      end
      stmt.step = function()
        if not (rows) then
          local arg_i = 0
          local query
          query, _ = (sql:gsub("%?", function()
            arg_i = arg_i + 1
            return sql_quote(args[arg_i])
          end))
          local out, err = run(query)
          if not (out) then
            return nil, err
          end
          rows = parse_quote(out)
        end
        index = index + 1
        return rows[index]
      end
      stmt.close = function()
        return true
      end
      return stmt
    end,
    close = function()
      return true
    end
  }
end
local M = {
  open = open
}
return M
