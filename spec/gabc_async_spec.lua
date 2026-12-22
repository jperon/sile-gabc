local async = require("gabc_async")
local lfs = require("lfs")
local directory = "tmp/spec-async"
local reset
reset = function()
  os.execute("rm -rf " .. directory)
  return async.ensure_directory(directory)
end
local task
task = function(key, extra)
  if extra == nil then
    extra = { }
  end
  local value = {
    key = key,
    source = "(c4) A(f) (::)\n",
    width = 123.5,
    options = {
      notescale = 1
    }
  }
  for name, item in pairs(extra) do
    value[name] = item
  end
  return value
end
return describe("gabc_async", function()
  before_each(reset)
  after_each(function()
    return os.execute("rm -rf " .. directory)
  end)
  it("round-trips a nested task table", function()
    local value = task("a", {
      dimensions = {
        staffsize = 0.9
      },
      flag = true,
      variants = {
        {
          min = 0.95,
          max = 1.05,
          passes = 9
        },
        {
          min = 0.92,
          max = 1.08
        }
      }
    })
    return assert.are.same(value, async.decode(async.encode(value)))
  end)
  it("queues a key once", function()
    assert.is_true(async.enqueue(directory, task("a")))
    assert.is_false(async.enqueue(directory, task("a")))
    return assert.are.equal(1, async.pending(directory))
  end)
  it("takes a task atomically: the second take finds nothing", function()
    async.enqueue(directory, task("a"))
    local first, _, taken = async.take(directory, 1)
    local second = async.take(directory, 2)
    assert.are.equal("a", first.key)
    assert.is_nil(second)
    assert.is_not_nil(lfs.attributes(taken))
    return assert.are.equal(1, async.pending(directory))
  end)
  it("requeues the task of a dead worker", function()
    async.enqueue(directory, task("a"))
    local _, taken
    _, _, taken = async.take(directory, 1)
    local handle = assert(io.open(directory .. "/worker-1.pid", "w"))
    handle:write("999999")
    handle:close()
    assert.are.equal(1, async.requeue_dead(directory))
    assert.is_nil(lfs.attributes(taken))
    return assert.is_not_nil(lfs.attributes(directory .. "/a.task"))
  end)
  it("keeps the task of a live worker", function()
    async.enqueue(directory, task("a"))
    local _, taken
    _, _, taken = async.take(directory, 1)
    local pipe = io.popen("sh -c 'echo $PPID'")
    local pid = pipe:read("*l")
    pipe:close()
    local handle = assert(io.open(directory .. "/worker-1.pid", "w"))
    handle:write(pid)
    handle:close()
    assert.are.equal(0, async.requeue_dead(directory))
    return assert.is_not_nil(lfs.attributes(taken))
  end)
  it("drops a taken task whose key was settled just before the worker died", function()
    async.enqueue(directory, task("a"))
    local _, path, taken = async.take(directory, 1)
    async.complete(path, true)
    assert.are.equal(0, async.requeue_dead(directory))
    assert.is_nil(lfs.attributes(taken))
    return assert.is_nil(lfs.attributes(directory .. "/a.task"))
  end)
  it("requeues a piece once, then fails it by name", function()
    async.enqueue(directory, task("a"))
    local handle = assert(io.open(directory .. "/worker-1.pid", "w"))
    handle:write("999999")
    handle:close()
    async.take(directory, 1)
    assert.are.equal(1, async.requeue_dead(directory))
    async.take(directory, 1)
    assert.are.equal(0, async.requeue_dead(directory))
    assert.is_nil(lfs.attributes(directory .. "/a.task"))
    local failed = async.errors(directory)
    assert.are.equal(1, #failed)
    return assert.is_true(failed[1].message:match("a") ~= nil)
  end)
  it("succeeds when every key settled even without a live worker", function()
    local _list_0 = {
      "a",
      "b"
    }
    for _index_0 = 1, #_list_0 do
      local key = _list_0[_index_0]
      local handle = assert(io.open(directory .. "/" .. key .. ".done", "w"))
      handle:close()
    end
    local ticks = 0
    local clock
    clock = function()
      ticks = ticks + 1
      return os.time() + ((function()
        if ticks > 1 then
          return 11
        else
          return 0
        end
      end)())
    end
    return assert.is_true(async.wait_for(directory, {
      a = true,
      b = true
    }, 1, nil, 0, clock))
  end)
  it("gives distinct tasks to distinct workers", function()
    async.enqueue(directory, task("a"))
    async.enqueue(directory, task("b"))
    local first = async.take(directory, 1)
    local second = async.take(directory, 2)
    assert.are.equal("a", first.key)
    return assert.are.equal("b", second.key)
  end)
  it("settles a completed task", function()
    async.enqueue(directory, task("a"))
    local _, path = async.take(directory, 1)
    async.complete(path, true)
    assert.is_true(async.settled(directory, "a"))
    return assert.are.equal(0, #async.errors(directory))
  end)
  it("reports a failed task with its message", function()
    async.enqueue(directory, task("a"))
    local _, path = async.take(directory, 1)
    async.complete(path, false, "boom")
    assert.is_true(async.settled(directory, "a"))
    local failed = async.errors(directory)
    assert.are.equal(1, #failed)
    return assert.are.equal("boom", failed[1].message)
  end)
  it("marks and reads the stop file", function()
    assert.is_false(async.stopped(directory))
    async.mark_stop(directory)
    return assert.is_true(async.stopped(directory))
  end)
  it("waits for every sent key", function()
    async.enqueue(directory, task("a"))
    async.enqueue(directory, task("b"))
    local _list_0 = {
      "a",
      "b"
    }
    for _index_0 = 1, #_list_0 do
      local key = _list_0[_index_0]
      local _, path = async.take(directory, 1)
      async.complete(path, true)
    end
    return assert.is_true(async.wait_for(directory, {
      a = true,
      b = true
    }, 1))
  end)
  it("keeps waiting while slow progress continues", function()
    local keys = { }
    local _list_0 = {
      "a",
      "b",
      "c",
      "d",
      "e"
    }
    for _index_0 = 1, #_list_0 do
      local key = _list_0[_index_0]
      keys[key] = true
    end
    os.execute("for k in a b c d e; do echo > " .. directory .. "/$k.done; sleep 0.4; done &")
    local reports = { }
    local report
    report = function(done, total)
      reports[#reports + 1] = {
        done,
        total
      }
    end
    local ok = async.wait_for(directory, keys, 2, report, 0)
    assert.is_true(ok)
    assert.is_true(#reports > 0)
    return assert.are.equal(5, reports[#reports][2])
  end)
  it("fails after the inactivity timeout without progress", function()
    local started = os.time()
    local ok, message = async.wait_for(directory, {
      a = true
    }, 1)
    local elapsed = os.time() - started
    assert.is_false(ok)
    assert.is_true(message:match("without progress") ~= nil)
    return assert.is_true(elapsed >= 1)
  end)
  it("stops waiting on a worker error", function()
    async.enqueue(directory, task("a"))
    local _, path = async.take(directory, 1)
    async.complete(path, false, "bad gabc")
    local ok, message = async.wait_for(directory, {
      a = true
    }, 1)
    assert.is_false(ok)
    return assert.are.equal("bad gabc", message)
  end)
  it("sees an error written after the wait started", function()
    os.execute("(sleep 0.3; printf boom > " .. directory .. "/a.error) &")
    local ok, message = async.wait_for(directory, {
      a = true
    }, 2)
    assert.is_false(ok)
    return assert.are.equal("boom", message)
  end)
  it("runs a worker over the queue and stops at end of queue", function()
    local rendered = { }
    async.enqueue(directory, task("a"))
    async.enqueue(directory, task("b"))
    async.mark_stop(directory)
    async.worker(directory, 1, function(item)
      rendered[#rendered + 1] = item.key
    end)
    table.sort(rendered)
    assert.are.equal("a,b", table.concat(rendered, ","))
    assert.is_true(async.settled(directory, "a"))
    return assert.is_true(async.settled(directory, "b"))
  end)
  it("parses async variants from a table", function()
    assert.are.same({ }, async.parse_variants(nil))
    assert.are.same({
      {
        min = 0.95,
        max = 1.05
      }
    }, async.parse_variants({
      min = 0.95,
      max = 1.05
    }))
    assert.are.same({
      {
        min = 0.95,
        max = 1.05,
        passes = 9
      },
      {
        min = 0.92,
        max = 1.08
      }
    }, async.parse_variants({
      {
        min = 0.95,
        max = 1.05,
        passes = 9
      },
      {
        min = 0.92,
        max = 1.08
      }
    }))
    return assert.are.same({
      {
        min = 0.9,
        max = 1.1
      }
    }, async.parse_variants({
      min = 1.1,
      max = 0.9
    }))
  end)
  it("parses async variants from a string", function()
    assert.are.same({
      {
        min = 0.95,
        max = 1.05,
        passes = 12
      },
      {
        min = 0.92,
        max = 1.08
      }
    }, async.parse_variants("0.95:1.05:12 0.92:1.08"))
    assert.are.same({
      {
        min = 0.95,
        max = 1.05
      }
    }, async.parse_variants("0.95:1.05,"))
    assert.has_error((function()
      return async.parse_variants("large")
    end))
    return assert.has_error((function()
      return async.parse_variants({
        {
          min = "x"
        }
      })
    end))
  end)
  return it("keeps the module functions after parsing variants", function()
    async.parse_variants({
      min = 0.95,
      max = 1.05
    })
    assert.are.same({ }, async.errors(directory))
    async.enqueue(directory, task("a"))
    local _, path = async.take(directory, 1)
    async.complete(path, false, "boom")
    return assert.are.equal("boom", async.errors(directory)[1].message)
  end)
end)
