local direct = require("gabc_direct")
local fill
fill = function(cache, count)
  for index = 1, count do
    cache.put("pièce-" .. index, {
      index = index
    })
  end
end
return describe("gabc_direct.bounded_cache", function()
  local capacity = direct.SLICE_CACHE_SIZE
  it("évince la plus ancienne pièce au-delà de la capacité", function()
    local cache = direct.bounded_cache(capacity)
    fill(cache, capacity)
    cache.put("pièce-" .. (capacity + 1), {
      index = capacity + 1
    })
    assert.is_nil(cache.get("pièce-1"))
    assert.are.equal(2, cache.get("pièce-2").index)
    return assert.are.equal(capacity + 1, cache.get("pièce-" .. (capacity + 1)).index)
  end)
  it("garde une pièce réutilisée", function()
    local cache = direct.bounded_cache(capacity)
    fill(cache, capacity)
    assert.are.equal(1, cache.get("pièce-1").index)
    cache.put("pièce-" .. (capacity + 1), {
      index = capacity + 1
    })
    assert.are.equal(1, cache.get("pièce-1").index)
    return assert.is_nil(cache.get("pièce-2"))
  end)
  return it("ne met jamais en cache une clé nil", function()
    local cache = direct.bounded_cache(capacity)
    cache.put(nil, {
      index = 0
    })
    fill(cache, capacity)
    assert.is_nil(cache.get(nil))
    for index = 1, capacity do
      assert.are.equal(index, cache.get("pièce-" .. index).index)
    end
  end)
end)
