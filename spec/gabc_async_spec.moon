-- gabc_async: the task queue of the async engraving pool. Bare LuaJIT, no
-- SILE: tasks live under tmp/spec-async.

async = require "gabc_async"
lfs = require "lfs"

directory = "tmp/spec-async"

reset = ->
   os.execute "rm -rf " .. directory
   async.ensure_directory directory

task = (key, extra = {}) ->
   value = { key: key, source: "(c4) A(f) (::)\n", width: 123.5, options: { notescale: 1 } }
   for name, item in pairs extra
      value[name] = item
   value

describe "gabc_async", ->
   before_each reset
   after_each ->
      os.execute "rm -rf " .. directory

   it "round-trips a nested task table", ->
      value = task "a", { dimensions: { staffsize: 0.9 }, flag: true,
         variants: { { min: 0.95, max: 1.05, passes: 9 }, { min: 0.92, max: 1.08 } } }
      assert.are.same value, async.decode async.encode value

   it "queues a key once", ->
      assert.is_true async.enqueue directory, task "a"
      assert.is_false async.enqueue directory, task "a"
      assert.are.equal 1, async.pending directory

   it "takes a task atomically: the second take finds nothing", ->
      async.enqueue directory, task "a"
      first, _, taken = async.take directory, 1
      second = async.take directory, 2
      assert.are.equal "a", first.key
      assert.is_nil second
      -- The taken file stays until the worker settles the task.
      assert.is_not_nil lfs.attributes taken
      assert.are.equal 1, async.pending directory

   it "requeues the task of a dead worker", ->
      async.enqueue directory, task "a"
      _, _, taken = async.take directory, 1
      handle = assert io.open directory .. "/worker-1.pid", "w"
      handle\write "999999"
      handle\close!
      assert.are.equal 1, async.requeue_dead directory
      assert.is_nil lfs.attributes taken
      assert.is_not_nil lfs.attributes directory .. "/a.task"

   it "keeps the task of a live worker", ->
      async.enqueue directory, task "a"
      _, _, taken = async.take directory, 1
      pipe = io.popen "sh -c 'echo $PPID'"
      pid = pipe\read "*l"
      pipe\close!
      handle = assert io.open directory .. "/worker-1.pid", "w"
      handle\write pid
      handle\close!
      assert.are.equal 0, async.requeue_dead directory
      assert.is_not_nil lfs.attributes taken

   it "drops a taken task whose key was settled just before the worker died", ->
      async.enqueue directory, task "a"
      _, path, taken = async.take directory, 1
      async.complete path, true
      assert.are.equal 0, async.requeue_dead directory
      assert.is_nil lfs.attributes taken
      assert.is_nil lfs.attributes directory .. "/a.task"

   it "requeues a piece once, then fails it by name", ->
      async.enqueue directory, task "a"
      handle = assert io.open directory .. "/worker-1.pid", "w"
      handle\write "999999"
      handle\close!
      async.take directory, 1
      assert.are.equal 1, async.requeue_dead directory
      async.take directory, 1
      assert.are.equal 0, async.requeue_dead directory
      assert.is_nil lfs.attributes directory .. "/a.task"
      failed = async.errors directory
      assert.are.equal 1, #failed
      assert.is_true failed[1].message\match("a") != nil

   it "succeeds when every key settled even without a live worker", ->
      for key in *{ "a", "b" }
         handle = assert io.open directory .. "/" .. key .. ".done", "w"
         handle\close!
      ticks = 0
      clock = ->
         ticks += 1
         os.time! + (if ticks > 1 then 11 else 0)
      assert.is_true async.wait_for directory, { a: true, b: true }, 1, nil, 0, clock

   it "gives distinct tasks to distinct workers", ->
      async.enqueue directory, task "a"
      async.enqueue directory, task "b"
      first = async.take directory, 1
      second = async.take directory, 2
      assert.are.equal "a", first.key
      assert.are.equal "b", second.key

   it "settles a completed task", ->
      async.enqueue directory, task "a"
      _, path = async.take directory, 1
      async.complete path, true
      assert.is_true async.settled directory, "a"
      assert.are.equal 0, #async.errors directory

   it "reports a failed task with its message", ->
      async.enqueue directory, task "a"
      _, path = async.take directory, 1
      async.complete path, false, "boom"
      assert.is_true async.settled directory, "a"
      failed = async.errors directory
      assert.are.equal 1, #failed
      assert.are.equal "boom", failed[1].message

   it "marks and reads the stop file", ->
      assert.is_false async.stopped directory
      async.mark_stop directory
      assert.is_true async.stopped directory

   it "waits for every sent key", ->
      async.enqueue directory, task "a"
      async.enqueue directory, task "b"
      for key in *{ "a", "b" }
         _, path = async.take directory, 1
         async.complete path, true
      assert.is_true async.wait_for directory, { a: true, b: true }, 1

   it "keeps waiting while slow progress continues", ->
      keys = {}
      for key in *{ "a", "b", "c", "d", "e" }
         keys[key] = true
      -- A fake worker settles one piece every 0.4 s.
      os.execute "for k in a b c d e; do echo > " .. directory ..
         "/$k.done; sleep 0.4; done &"
      reports = {}
      report = (done, total) -> reports[#reports + 1] = { done, total }
      ok = async.wait_for directory, keys, 2, report, 0
      assert.is_true ok
      assert.is_true #reports > 0
      assert.are.equal 5, reports[#reports][2]

   it "fails after the inactivity timeout without progress", ->
      started = os.time!
      ok, message = async.wait_for directory, { a: true }, 1
      elapsed = os.time! - started
      assert.is_false ok
      assert.is_true message\match("without progress") != nil
      assert.is_true elapsed >= 1

   it "stops waiting on a worker error", ->
      async.enqueue directory, task "a"
      _, path = async.take directory, 1
      async.complete path, false, "bad gabc"
      ok, message = async.wait_for directory, { a: true }, 1
      assert.is_false ok
      assert.are.equal "bad gabc", message

   it "sees an error written after the wait started", ->
      os.execute "(sleep 0.3; printf boom > " .. directory .. "/a.error) &"
      ok, message = async.wait_for directory, { a: true }, 2
      assert.is_false ok
      assert.are.equal "boom", message

   it "runs a worker over the queue and stops at end of queue", ->
      rendered = {}
      async.enqueue directory, task "a"
      async.enqueue directory, task "b"
      async.mark_stop directory
      async.worker directory, 1, (item) ->
         rendered[#rendered + 1] = item.key
      table.sort rendered
      assert.are.equal "a,b", table.concat rendered, ","
      assert.is_true async.settled directory, "a"
      assert.is_true async.settled directory, "b"

   it "parses async variants from a table", ->
      assert.are.same {}, async.parse_variants nil
      assert.are.same { { min: 0.95, max: 1.05 } },
         async.parse_variants { min: 0.95, max: 1.05 }
      assert.are.same {
         { min: 0.95, max: 1.05, passes: 9 }
         { min: 0.92, max: 1.08 }
      }, async.parse_variants {
         { min: 0.95, max: 1.05, passes: 9 }
         { min: 0.92, max: 1.08 }
      }
      -- Bounds are ordered, never rejected for being reversed.
      assert.are.same { { min: 0.9, max: 1.1 } },
         async.parse_variants { min: 1.1, max: 0.9 }

   it "parses async variants from a string", ->
      assert.are.same {
         { min: 0.95, max: 1.05, passes: 12 }
         { min: 0.92, max: 1.08 }
      }, async.parse_variants "0.95:1.05:12 0.92:1.08"
      assert.are.same { { min: 0.95, max: 1.05 } },
         async.parse_variants "0.95:1.05,"
      assert.has_error (-> async.parse_variants "large")
      assert.has_error (-> async.parse_variants { { min: "x" } })

   it "keeps the module functions after parsing variants", ->
      -- Regression: a local named like a module function must not shadow it.
      async.parse_variants { min: 0.95, max: 1.05 }
      assert.are.same {}, async.errors directory
      async.enqueue directory, task "a"
      _, path = async.take directory, 1
      async.complete path, false, "boom"
      assert.are.equal "boom", async.errors(directory)[1].message
