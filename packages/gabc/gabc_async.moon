-- Task queue of the asynchronous engraving pool, shared by the main SILE
-- process and its workers. Pure Lua/MoonScript (lfs, io, os): the specs load
-- it under bare LuaJIT, without SILE.
--
-- One file per task in a run directory: <key>.task, written under a temporary
-- name then renamed, so a reader never sees a half-written task. A worker
-- takes a task by renaming it to <key>.taken-<id>: rename is atomic on POSIX,
-- so exactly one worker wins. It then writes <key>.done, or <key>.error with
-- the message. The main process enqueues, waits for every key it sent to be
-- settled, writes `stop`, and reaps the workers.

lfs = require "lfs"
gabc_util = require "gabc_util"

POLL = 0.1
-- Give up when the main process is gone and nothing happens for this long.
IDLE_TIMEOUT = 600
-- The pool wait: 12 pieces take seconds; this only guards a wedged worker.
WAIT_TIMEOUT = 600

sleep = do
   ok, ffi = pcall require, "ffi"
   if ok
      pcall ffi.cdef, "int usleep(unsigned int);"
      (seconds) ->
         delay = math.floor seconds * 1000000
         unless ffi.C.usleep delay
            os.execute "sleep " .. tostring seconds
   else
      (seconds) -> os.execute "sleep " .. tostring seconds

execute = (command) ->
   result = os.execute command
   if type(result) == "number"
      result == 0
   else
      result == true

file_exists = (path) ->
   handle = io.open path, "rb"
   if handle
      handle\close!
      true
   else
      false

read_file = (path) ->
   handle = io.open path, "rb"
   return nil unless handle
   data = handle\read "*a"
   handle\close!
   data

write_file = (path, data) ->
   handle = assert io.open path, "wb"
   handle\write data
   handle\close!
   true

ensure_directory = (path) ->
   attributes = lfs.attributes path
   return true if attributes and attributes.mode == "directory"
   lfs.mkdir path
   true

entries = (directory) ->
   list = {}
   ok, iterator, state = pcall lfs.dir, directory
   return list unless ok
   for entry in iterator, state
      list[#list + 1] = entry if entry != "." and entry != ".."
   list

-- Task tables are plain data (strings, numbers, booleans, nested tables):
-- serialize them as a Lua literal, with sorted keys so the file is stable.
encode = (value) ->
   kind = type value
   if kind == "table"
      keys = {}
      for key in pairs value
         keys[#keys + 1] = key
      table.sort keys, (a, b) -> tostring(a) < tostring(b)
      parts = {}
      for key in *keys
         parts[#parts + 1] = "[" .. encode(key) .. "]=" .. encode(value[key])
      "{" .. table.concat(parts, ",") .. "}"
   elseif kind == "string"
      string.format "%q", value
   elseif kind == "number" or kind == "boolean"
      tostring value
   else
      "nil"

decode = (text) ->
   chunk = assert (loadstring or load) "return " .. text
   chunk!

sequence = 0
task_key = (key) -> tostring(key)\gsub "[^%w%-_%.]", "_"
task_path = (directory, key) -> directory .. "/" .. task_key(key)

-- Queue one task; false when its key is already queued or settled. The
-- existence check races with a worker taking the file, which at worst queues
-- an already engraved piece again: engraving is idempotent.
enqueue = (directory, task) ->
   ensure_directory directory
   base = task_path directory, task.key
   return false if file_exists(base .. ".task") or
      file_exists(base .. ".done") or file_exists(base .. ".error")
   sequence += 1
   temporary = base .. ".tmp-" .. tostring sequence
   write_file temporary, encode task
   unless os.rename temporary, base .. ".task"
      os.remove temporary
      return false
   true

-- The first worker to rename the file wins; nil when the queue is empty.
take = (directory, id) ->
   for entry in *entries directory
      if entry\match "%.task$"
         path = directory .. "/" .. entry
         taken = path .. ".taken-" .. tostring id
         if os.rename path, taken
            text = read_file taken
            os.remove taken
            ok, task = pcall decode, text or ""
            if ok
               return task, path
            complete path, false, task
            return nil, nil
   nil, nil

complete = (path, ok, err) ->
   base = path\gsub "%.task$", ""
   if ok
      write_file base .. ".done", ""
   else
      write_file base .. ".error", tostring err

settled = (directory, key) ->
   base = task_path directory, key
   file_exists(base .. ".done") or file_exists(base .. ".error")

-- Error markers, oldest file name first (the key order is deterministic).
errors = (directory) ->
   list = {}
   for entry in *entries directory
      if entry\match "%.error$"
         list[#list + 1] = {
            key: entry\gsub "%.error$", ""
            message: read_file(directory .. "/" .. entry) or "worker error"
         }
   table.sort list, (a, b) -> a.key < b.key
   list

pending = (directory) ->
   count = 0
   for entry in *entries directory
      count += 1 if entry\match "%.task$" or entry\match "%.taken%-"
   count

mark_stop = (directory) -> write_file directory .. "/stop", ""
stopped = (directory) -> file_exists directory .. "/stop"

process_alive = (pid) ->
   return false unless pid
   pid = tostring pid
   if lfs.attributes "/proc"
      return lfs.attributes("/proc/" .. pid) != nil
   execute "kill -0 " .. pid .. " >/dev/null 2>&1"

worker_pids = (directory) ->
   pids = {}
   for entry in *entries directory
      if entry\match "^worker%-%d+%.pid$"
         pid = tonumber read_file directory .. "/" .. entry
         pids[#pids + 1] = pid if pid
   pids

-- Wait until every sent key is settled. False plus a message on a worker
-- error, a timeout, or every worker gone with tasks unfinished.
wait_for = (directory, keys, timeout = WAIT_TIMEOUT) ->
   started = os.time!
   while true
      failed = errors directory
      if #failed > 0
         return false, failed[1].message
      unsettled = 0
      for key in pairs keys
         unsettled += 1 unless settled directory, key
      return true if unsettled == 0
      if os.time! - started >= timeout
         return false, "gabc: async pool timed out after " .. timeout ..
            "s (" .. unsettled .. " pieces unfinished)"
      alive = false
      for pid in *worker_pids directory
         alive = true if process_alive pid
      if not alive and os.time! - started > 10
         return false, "gabc: async workers exited with " .. unsettled ..
            " pieces unfinished"
      sleep POLL

-- Ask the workers to stop (empty queue) and wait for them, then kill the
-- ones still engraving after `timeout` seconds.
stop_workers = (directory, timeout = 10) ->
   mark_stop directory
   deadline = os.time! + timeout
   while os.time! < deadline
      alive = false
      for pid in *worker_pids directory
         alive = true if process_alive pid
      break unless alive
      sleep POLL
   for pid in *worker_pids directory
      if process_alive pid
         execute "kill " .. tostring(pid) .. " >/dev/null 2>&1"
   true

-- Worker loop: take, render, settle, until the main process says stop or is
-- gone. `render(task)` engraves one piece synchronously.
worker = (directory, id, render) ->
   return false unless directory and id
   last = os.time!
   while true
      task, path = take directory, id
      if task
         ok, err = pcall render, task
         complete path, ok, err
         last = os.time!
      else
         break if stopped directory
         main = tonumber read_file directory .. "/main.pid"
         break if main and not process_alive main
         break if os.time! - last > IDLE_TIMEOUT
         sleep POLL
   true

{
   :POLL
   :encode
   :decode
   :ensure_directory
   :enqueue
   :take
   :complete
   :settled
   :errors
   :pending
   :mark_stop
   :stopped
   :process_alive
   :worker_pids
   :wait_for
   :stop_workers
   :worker
   :sleep
}
