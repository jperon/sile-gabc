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
-- The pool wait fails after this long without a settled piece, not from the
-- start: a long book (hundreds of pieces) keeps making progress for minutes.
WAIT_TIMEOUT = 600
-- Minimum span between two progress reports.
PROGRESS_INTERVAL = 30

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

file_exists = gabc_util.file_exists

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

ensure_directory = gabc_util.ensure_directory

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

-- Bounds sets of the async prewarm (asyncvariants): every set is surveyed
-- and its reachable system counts engraved, so the synchronous pass only
-- reads the cache. Accepts a table (Lua API: one { min, max, passes } table
-- or a list of them) or the string form "min:max[:passes]" entries separated
-- by spaces, commas or semicolons (a SIL option). Returns a list of
-- normalised { min, max [, passes] } tables; raises on a malformed value.
parse_variants = (value) ->
   return {} if value == nil or value == ""
   sets = {}
   add = (lo, hi, passes) ->
      lo, hi = tonumber(lo), tonumber(hi)
      unless lo and hi and lo > 0 and hi > 0
         error "gabc: invalid asyncvariants bounds '#{tostring lo}:#{tostring hi}'"
      if lo > hi
         lo, hi = hi, lo
      set = { min: lo, max: hi }
      budget = tonumber passes
      set.passes = math.floor budget if budget
      sets[#sets + 1] = set
   if type(value) == "table"
      liste = value
      if value.min != nil or value.max != nil
         liste = { value }
      for entry in *liste
         if type(entry) == "table"
            add entry.min, entry.max, entry.passes
         else
            error "gabc: asyncvariants entry must be a { min, max } table"
   else
      for part in tostring(value)\gmatch "[^%s,;]+"
         lo, hi, passes = part\match "^([%d%.]+):([%d%.]+):?([%d]*)$"
         unless lo
            error "gabc: invalid asyncvariants entry '#{part}' (min:max[:passes])"
         add lo, hi, passes != "" and passes or nil
   sets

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
-- The taken file stays until the worker settles the task, so a worker that
-- dies mid-render leaves it for requeue_dead. Returns the task, the queue
-- path (for complete) and the taken path (to remove once settled).
take = (directory, id) ->
   for entry in *entries directory
      if entry\match "%.task$"
         path = directory .. "/" .. entry
         taken = (path\gsub "%.task$", "") .. ".taken-" .. tostring id
         if os.rename path, taken
            text = read_file taken
            ok, task = pcall decode, text or ""
            if ok
               return task, path, taken
            os.remove taken
            complete path, false, task
            return nil, nil
   nil, nil

complete = (path, ok, err) ->
   base = path\gsub "%.task$", ""
   if ok
      write_file base .. ".done", ""
   else
      write_file base .. ".error", tostring err
   os.remove base .. ".requeued"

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
      count += 1 if entry\match("%.task$") or entry\match("%.taken%-")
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

-- Worker ids whose pid file names a live process.
live_workers = (directory) ->
   live = {}
   for entry in *entries directory
      id, pid = entry\match "^worker%-(%d+)%.pid$"
      if id
         pid = tonumber read_file directory .. "/" .. entry
         live[id] = true if pid and process_alive pid
   live

-- Puts back the tasks taken by a worker that died before settling them: their
-- id is in the taken file name and in worker-<id>.pid. A key already settled
-- (the worker wrote its result just before dying) is dropped instead. A piece
-- is requeued once: its <key>.requeued marker makes a second death an error
-- naming the piece, so a GABC that crashes its worker cannot kill the pool.
-- Returns the number of tasks requeued.
requeue_dead = (directory) ->
   live = live_workers directory
   requeued = 0
   for entry in *entries directory
      key, id = entry\match "^(.-)%.taken%-(%d+)$"
      if key and not live[id]
         path = directory .. "/" .. entry
         if file_exists(directory .. "/" .. key .. ".done") or
               file_exists(directory .. "/" .. key .. ".error")
            os.remove path
         elseif file_exists(directory .. "/" .. key .. ".requeued")
            write_file directory .. "/" .. key .. ".error",
               "gabc: worker died twice on " .. key
            os.remove path
         elseif os.rename path, directory .. "/" .. key .. ".task"
            write_file directory .. "/" .. key .. ".requeued", ""
            requeued += 1
   requeued

-- Wait until every sent key is settled. False plus a message on a worker
-- error, when no piece was settled for `timeout` seconds, or when every
-- worker is gone with tasks unfinished. `report(done, total)` is called at
-- most every `interval` seconds. The directory is scanned once a second (errors,
-- workers, dead tasks); between scans only the unsettled keys are probed.
-- `clock` is injectable for the specs.
wait_for = (directory, keys, timeout = WAIT_TIMEOUT, report = nil, interval = PROGRESS_INTERVAL, clock = os.time) ->
   started = clock!
   last_progress = started
   last_report = started
   settled_count = 0
   total = 0
   remaining = {}
   for key in pairs keys
      total += 1
      remaining[key] = true
   -- Only .done settles a key here: an .error is reported by the scan, so a
   -- failed piece is never mistaken for a success. True when all are settled.
   probe = (now) ->
      for key in pairs remaining
         if file_exists directory .. "/" .. task_key(key) .. ".done"
            remaining[key] = nil
            settled_count += 1
            last_progress = now
      settled_count == total
   last_scan = started - 1
   while true
      now = clock!
      scanned = now != last_scan
      if scanned
         last_scan = now
         failed = errors directory
         if #failed > 0
            return false, failed[1].message
      -- Count before looking at the workers: they may finish the last piece
      -- and exit between two scans, which is a success, not an exit.
      return true if probe now
      if scanned
         requeue_dead directory
         alive = false
         for pid in *worker_pids directory
            alive = true if process_alive pid
         unless alive
            -- A worker may have settled a piece between the count and this
            -- check: count again before concluding.
            return true if probe now
            if now - started > 10
               return false, "gabc: async workers exited with " ..
                  (total - settled_count) .. " pieces unfinished"
      if report and now - last_report >= interval
         report settled_count, total
         last_report = now
      if now - last_progress >= timeout
         return false, "gabc: async pool timed out after " .. timeout ..
            "s without progress (" .. settled_count .. "/" .. total ..
            " pieces settled)"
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
      task, path, taken = take directory, id
      if task
         ok, err = pcall render, task
         complete path, ok, err
         os.remove taken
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
   :parse_variants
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
   :requeue_dead
   :wait_for
   :stop_workers
   :worker
   :sleep
}
