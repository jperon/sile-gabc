-- gabc_direct : le cache borné des pièces préparées.
-- Lua pur, tourne sous LuaJIT nu (sans SILE).

direct = require "gabc_direct"

fill = (cache, count) ->
   for index = 1, count
      cache.put "pièce-" .. index, { index: index }

describe "gabc_direct.bounded_cache", ->
   capacity = direct.SLICE_CACHE_SIZE

   it "évince la plus ancienne pièce au-delà de la capacité", ->
      cache = direct.bounded_cache capacity
      fill cache, capacity
      cache.put "pièce-" .. (capacity + 1), { index: capacity + 1 }
      assert.is_nil cache.get "pièce-1"
      assert.are.equal 2, cache.get("pièce-2").index
      assert.are.equal capacity + 1, cache.get("pièce-" .. (capacity + 1)).index

   it "garde une pièce réutilisée", ->
      cache = direct.bounded_cache capacity
      fill cache, capacity
      assert.are.equal 1, cache.get("pièce-1").index
      cache.put "pièce-" .. (capacity + 1), { index: capacity + 1 }
      assert.are.equal 1, cache.get("pièce-1").index
      assert.is_nil cache.get "pièce-2"

   it "ne met jamais en cache une clé nil", ->
      cache = direct.bounded_cache capacity
      cache.put nil, { index: 0 }
      fill cache, capacity
      assert.is_nil cache.get nil
      for index = 1, capacity
         assert.are.equal index, cache.get("pièce-" .. index).index
