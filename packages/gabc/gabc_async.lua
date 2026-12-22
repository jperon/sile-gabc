local lfs = require("lfs")
local gabc_util = require("gabc_util")
local POLL = 0.1
local IDLE_TIMEOUT = 600
local WAIT_TIMEOUT = 600
local PROGRESS_INTERVAL = 30
local sleep
do
  local ok, ffi = pcall(require, "ffi")
  if ok then
    pcall(ffi.cdef, "int usleep(unsigned int);")
    sleep = function(seconds)
      local delay = math.floor(seconds * 1000000)
      if not (ffi.C.usleep(delay)) then
        return os.execute("sleep " .. tostring(seconds))
      end
    end
  else
    sleep = function(seconds)
      return os.execute("sleep " .. tostring(seconds))
    end
  end
end
local execute
execute = function(command)
  local result = os.execute(command)
  if type(result) == "number" then
    return result == 0
  else
    return result == true
  end
end
local file_exists = gabc_util.file_exists
local read_file
read_file = function(path)
  local handle = io.open(path, "rb")
  if not (handle) then
    return nil
  end
  local data = handle:read("*a")
  handle:close()
  return data
end
local write_file
write_file = function(path, data)
  local handle = assert(io.open(path, "wb"))
  handle:write(data)
  handle:close()
  return true
end
local ensure_directory = gabc_util.ensure_directory
local entries
entries = function(directory)
  local list = { }
  local ok, iterator, state = pcall(lfs.dir, directory)
  if not (ok) then
    return list
  end
  for entry in iterator,state do
    if entry ~= "." and entry ~= ".." then
      list[#list + 1] = entry
    end
  end
  return list
end
local encode
encode = function(value)
  local kind = type(value)
  if kind == "table" then
    local keys = { }
    for key in pairs(value) do
      keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b)
      return tostring(a) < tostring(b)
    end)
    local parts = { }
    for _index_0 = 1, #keys do
      local key = keys[_index_0]
      parts[#parts + 1] = "[" .. encode(key) .. "]=" .. encode(value[key])
    end
    return "{" .. table.concat(parts, ",") .. "}"
  elseif kind == "string" then
    return string.format("%q", value)
  elseif kind == "number" or kind == "boolean" then
    return tostring(value)
  else
    return "nil"
  end
end
local decode
decode = function(text)
  local chunk = assert((loadstring or load)("return " .. text))
  return chunk()
end
local parse_variants
parse_variants = function(value)
  if value == nil or value == "" then
    return { }
  end
  local sets = { }
  local add
  add = function(lo, hi, passes)
    lo, hi = tonumber(lo), tonumber(hi)
    if not (lo and hi and lo > 0 and hi > 0) then
      error("gabc: invalid asyncvariants bounds '" .. tostring(tostring(lo)) .. ":" .. tostring(tostring(hi)) .. "'")
    end
    if lo > hi then
      lo, hi = hi, lo
    end
    local set = {
      min = lo,
      max = hi
    }
    local budget = tonumber(passes)
    if budget then
      set.passes = math.floor(budget)
    end
    sets[#sets + 1] = set
  end
  if type(value) == "table" then
    local liste = value
    if value.min ~= nil or value.max ~= nil then
      liste = {
        value
      }
    end
    for _index_0 = 1, #liste do
      local entry = liste[_index_0]
      if type(entry) == "table" then
        add(entry.min, entry.max, entry.passes)
      else
        error("gabc: asyncvariants entry must be a { min, max } table")
      end
    end
  else
    for part in tostring(value):gmatch("[^%s,;]+") do
      local lo, hi, passes = part:match("^([%d%.]+):([%d%.]+):?([%d]*)$")
      if not (lo) then
        error("gabc: invalid asyncvariants entry '" .. tostring(part) .. "' (min:max[:passes])")
      end
      add(lo, hi, passes ~= "" and passes or nil)
    end
  end
  return sets
end
local sequence = 0
local task_key
task_key = function(key)
  return tostring(key):gsub("[^%w%-_%.]", "_")
end
local task_path
task_path = function(directory, key)
  return directory .. "/" .. task_key(key)
end
local enqueue
enqueue = function(directory, task)
  ensure_directory(directory)
  local base = task_path(directory, task.key)
  if file_exists(base .. ".task") or file_exists(base .. ".done") or file_exists(base .. ".error") then
    return false
  end
  sequence = sequence + 1
  local temporary = base .. ".tmp-" .. tostring(sequence)
  write_file(temporary, encode(task))
  if not (os.rename(temporary, base .. ".task")) then
    os.remove(temporary)
    return false
  end
  return true
end
local take
take = function(directory, id)
  local _list_0 = entries(directory)
  for _index_0 = 1, #_list_0 do
    local entry = _list_0[_index_0]
    if entry:match("%.task$") then
      local path = directory .. "/" .. entry
      local taken = (path:gsub("%.task$", "")) .. ".taken-" .. tostring(id)
      if os.rename(path, taken) then
        local text = read_file(taken)
        local ok, task = pcall(decode, text or "")
        if ok then
          return task, path, taken
        end
        os.remove(taken)
        complete(path, false, task)
        return nil, nil
      end
    end
  end
  return nil, nil
end
local complete
complete = function(path, ok, err)
  local base = path:gsub("%.task$", "")
  if ok then
    write_file(base .. ".done", "")
  else
    write_file(base .. ".error", tostring(err))
  end
  return os.remove(base .. ".requeued")
end
local settled
settled = function(directory, key)
  local base = task_path(directory, key)
  return file_exists(base .. ".done") or file_exists(base .. ".error")
end
local errors
errors = function(directory)
  local list = { }
  local _list_0 = entries(directory)
  for _index_0 = 1, #_list_0 do
    local entry = _list_0[_index_0]
    if entry:match("%.error$") then
      list[#list + 1] = {
        key = entry:gsub("%.error$", ""),
        message = read_file(directory .. "/" .. entry) or "worker error"
      }
    end
  end
  table.sort(list, function(a, b)
    return a.key < b.key
  end)
  return list
end
local pending
pending = function(directory)
  local count = 0
  local _list_0 = entries(directory)
  for _index_0 = 1, #_list_0 do
    local entry = _list_0[_index_0]
    if entry:match("%.task$") or entry:match("%.taken%-") then
      count = count + 1
    end
  end
  return count
end
local mark_stop
mark_stop = function(directory)
  return write_file(directory .. "/stop", "")
end
local stopped
stopped = function(directory)
  return file_exists(directory .. "/stop")
end
local process_alive
process_alive = function(pid)
  if not (pid) then
    return false
  end
  pid = tostring(pid)
  if lfs.attributes("/proc") then
    return lfs.attributes("/proc/" .. pid) ~= nil
  end
  return execute("kill -0 " .. pid .. " >/dev/null 2>&1")
end
local worker_pids
worker_pids = function(directory)
  local pids = { }
  local _list_0 = entries(directory)
  for _index_0 = 1, #_list_0 do
    local entry = _list_0[_index_0]
    if entry:match("^worker%-%d+%.pid$") then
      local pid = tonumber(read_file(directory .. "/" .. entry))
      if pid then
        pids[#pids + 1] = pid
      end
    end
  end
  return pids
end
local live_workers
live_workers = function(directory)
  local live = { }
  local _list_0 = entries(directory)
  for _index_0 = 1, #_list_0 do
    local entry = _list_0[_index_0]
    local id, pid = entry:match("^worker%-(%d+)%.pid$")
    if id then
      pid = tonumber(read_file(directory .. "/" .. entry))
      if pid and process_alive(pid) then
        live[id] = true
      end
    end
  end
  return live
end
local requeue_dead
requeue_dead = function(directory)
  local live = live_workers(directory)
  local requeued = 0
  local _list_0 = entries(directory)
  for _index_0 = 1, #_list_0 do
    local entry = _list_0[_index_0]
    local key, id = entry:match("^(.-)%.taken%-(%d+)$")
    if key and not live[id] then
      local path = directory .. "/" .. entry
      if file_exists(directory .. "/" .. key .. ".done") or file_exists(directory .. "/" .. key .. ".error") then
        os.remove(path)
      elseif file_exists(directory .. "/" .. key .. ".requeued") then
        write_file(directory .. "/" .. key .. ".error", "gabc: worker died twice on " .. key)
        os.remove(path)
      elseif os.rename(path, directory .. "/" .. key .. ".task") then
        write_file(directory .. "/" .. key .. ".requeued", "")
        requeued = requeued + 1
      end
    end
  end
  return requeued
end
local wait_for
wait_for = function(directory, keys, timeout, report, interval, clock)
  if timeout == nil then
    timeout = WAIT_TIMEOUT
  end
  if report == nil then
    report = nil
  end
  if interval == nil then
    interval = PROGRESS_INTERVAL
  end
  if clock == nil then
    clock = os.time
  end
  local started = clock()
  local last_progress = started
  local last_report = started
  local settled_count = 0
  local total = 0
  local remaining = { }
  for key in pairs(keys) do
    total = total + 1
    remaining[key] = true
  end
  local probe
  probe = function(now)
    for key in pairs(remaining) do
      if file_exists(directory .. "/" .. task_key(key) .. ".done") then
        remaining[key] = nil
        settled_count = settled_count + 1
        last_progress = now
      end
    end
    return settled_count == total
  end
  local last_scan = started - 1
  while true do
    local now = clock()
    local scanned = now ~= last_scan
    if scanned then
      last_scan = now
      local failed = errors(directory)
      if #failed > 0 then
        return false, failed[1].message
      end
    end
    if probe(now) then
      return true
    end
    if scanned then
      requeue_dead(directory)
      local alive = false
      local _list_0 = worker_pids(directory)
      for _index_0 = 1, #_list_0 do
        local pid = _list_0[_index_0]
        if process_alive(pid) then
          alive = true
        end
      end
      if not (alive) then
        if probe(now) then
          return true
        end
        if now - started > 10 then
          return false, "gabc: async workers exited with " .. (total - settled_count) .. " pieces unfinished"
        end
      end
    end
    if report and now - last_report >= interval then
      report(settled_count, total)
      last_report = now
    end
    if now - last_progress >= timeout then
      return false, "gabc: async pool timed out after " .. timeout .. "s without progress (" .. settled_count .. "/" .. total .. " pieces settled)"
    end
    sleep(POLL)
  end
end
local stop_workers
stop_workers = function(directory, timeout)
  if timeout == nil then
    timeout = 10
  end
  mark_stop(directory)
  local deadline = os.time() + timeout
  while os.time() < deadline do
    local alive = false
    local _list_0 = worker_pids(directory)
    for _index_0 = 1, #_list_0 do
      local pid = _list_0[_index_0]
      if process_alive(pid) then
        alive = true
      end
    end
    if not (alive) then
      break
    end
    sleep(POLL)
  end
  local _list_0 = worker_pids(directory)
  for _index_0 = 1, #_list_0 do
    local pid = _list_0[_index_0]
    if process_alive(pid) then
      execute("kill " .. tostring(pid) .. " >/dev/null 2>&1")
    end
  end
  return true
end
local worker
worker = function(directory, id, render)
  if not (directory and id) then
    return false
  end
  local last = os.time()
  while true do
    local task, path, taken = take(directory, id)
    if task then
      local ok, err = pcall(render, task)
      complete(path, ok, err)
      os.remove(taken)
      last = os.time()
    else
      if stopped(directory) then
        break
      end
      local main = tonumber(read_file(directory .. "/main.pid"))
      if main and not process_alive(main) then
        break
      end
      if os.time() - last > IDLE_TIMEOUT then
        break
      end
      sleep(POLL)
    end
  end
  return true
end
return {
  POLL = POLL,
  encode = encode,
  decode = decode,
  parse_variants = parse_variants,
  ensure_directory = ensure_directory,
  enqueue = enqueue,
  take = take,
  complete = complete,
  settled = settled,
  errors = errors,
  pending = pending,
  mark_stop = mark_stop,
  stopped = stopped,
  process_alive = process_alive,
  worker_pids = worker_pids,
  requeue_dead = requeue_dead,
  wait_for = wait_for,
  stop_workers = stop_workers,
  worker = worker,
  sleep = sleep
}
