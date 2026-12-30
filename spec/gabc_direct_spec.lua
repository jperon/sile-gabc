local direct = require("gabc_direct")
local u = require("gabc_util")
local lfs = require("lfs")
local fill
fill = function(cache, count)
  for index = 1, count do
    cache.put("pièce-" .. index, {
      index = index
    })
  end
end
local image_directory = "tmp/spec-direct-image"
local read
read = function(path)
  local handle = io.open(path, "rb")
  if not (handle) then
    return nil
  end
  local data = handle:read("*a")
  handle:close()
  return data
end
local be32
be32 = function(n)
  return string.char(math.floor(n / 0x1000000) % 256, math.floor(n / 0x10000) % 256, math.floor(n / 0x100) % 256, n % 256)
end
local chunk
chunk = function(kind, payload)
  return be32(#payload) .. kind .. payload .. "\0\0\0\0"
end
local png_data = "\137PNG\r\n\26\n" .. chunk("IHDR", be32(7) .. be32(5) .. string.char(8, 6, 0, 0, 0)) .. chunk("IEND", "")
local image_op
image_op = function()
  return {
    kind = "image",
    href = "data:image/png;base64," .. u.base64(png_data),
    x = 0,
    y = 0,
    width = 10,
    height = 10,
    ctm = {
      a = 1,
      b = 0,
      c = 0,
      d = 1,
      e = 0,
      f = 0
    }
  }
end
describe("gabc_direct.bounded_cache", function()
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
describe("gabc_direct.prepare_image", function()
  before_each(function()
    return os.execute("mkdir -p " .. image_directory)
  end)
  after_each(function()
    return os.execute("rm -rf " .. image_directory)
  end)
  it("décode le PNG une fois, sous un nom tiré de son contenu", function()
    local op = image_op()
    assert.is_true(direct.prepare_image(op, image_directory))
    assert.are.equal(1, op.image_path:find(image_directory .. "/image-", 1, true))
    assert.is_truthy(op.image_path:match("image%-%x+%.png$"))
    assert.are.equal(png_data, read(op.image_path))
    assert.are.equal(7, op.image_width)
    assert.are.equal(5, op.image_height)
    local handle = assert(io.open(op.image_path, "wb"))
    handle:write("sentinelle")
    handle:close()
    local again = image_op()
    assert.is_true(direct.prepare_image(again, image_directory))
    assert.are.equal(op.image_path, again.image_path)
    return assert.are.equal("sentinelle", read(again.image_path))
  end)
  it("ne décode base64 qu'une fois pour deux opérations portant la même image", function()
    local directory = "tmp/spec-direct-image-once"
    os.execute("mkdir -p " .. directory)
    local real_decode = u.base64_decode
    local calls = 0
    u.base64_decode = function(text)
      calls = calls + 1
      return real_decode(text)
    end
    local op = image_op()
    assert.is_true(direct.prepare_image(op, directory))
    assert.are.equal(1, calls)
    local again = image_op()
    assert.is_true(direct.prepare_image(again, directory))
    assert.are.equal(1, calls)
    assert.are.equal(op.image_path, again.image_path)
    assert.are.equal(7, again.image_width)
    assert.are.equal(5, again.image_height)
    os.remove(op.image_path)
    local third = image_op()
    assert.is_true(direct.prepare_image(third, directory))
    assert.are.equal(2, calls)
    assert.are.equal(png_data, read(third.image_path))
    u.base64_decode = real_decode
    return os.execute("rm -rf " .. directory)
  end)
  it("conserve un PDF/JP2 avec masque sans créer de PNG temporaire", function()
    local handle = assert(io.open("spec/fixtures/lettrine-jpx-smask.pdf", "rb"))
    local pdf_data = handle:read("*a")
    handle:close()
    local op = image_op()
    op.href = "data:application/pdf;base64," .. u.base64(pdf_data)
    assert.is_true(direct.prepare_image(op, image_directory))
    assert.is_truthy(op.image_path:match("image%-%x+%.pdf$"))
    assert.are.equal(pdf_data, read(op.image_path))
    assert.are.equal(713, op.image_width)
    return assert.are.equal(1033, op.image_height)
  end)
  it("replie sur une erreur lisible pour un PNG illisible", function()
    local op = image_op()
    op.href = "data:image/png;base64,!!!!"
    local prepared, err = direct.prepare_image(op, image_directory)
    assert.is_nil(prepared)
    assert.are.equal("unreadable image: invalid base64 character", err)
    op.href = "data:image/png;base64," .. u.base64("hello")
    prepared, err = direct.prepare_image(op, image_directory)
    assert.is_nil(prepared)
    assert.are.equal("unreadable image: not a PNG", err)
    return assert.is_nil(op.image_path)
  end)
  return it("replie quand le cache n'est pas inscriptible", function()
    local op = image_op()
    local prepared, err = direct.prepare_image(op, "tmp/spec-direct-absent")
    assert.is_nil(prepared)
    return assert.is_truthy(err:match("^cannot write image "))
  end)
end)
describe("gabc_direct.image_box", function()
  local box_op
  box_op = function(width, height, image_width, image_height)
    return {
      x = 2,
      y = 3,
      width = width,
      height = height,
      image_width = image_width,
      image_height = image_height
    }
  end
  it("garde la boîte quand les rapports coïncident", function()
    return assert.are.same({
      x = 2,
      y = 3,
      width = 40,
      height = 20
    }, direct.image_box(box_op(40, 20, 100, 50)))
  end)
  it("centre l'image plus large que la boîte (meet, xMidYMid)", function()
    local box = direct.image_box(box_op(20, 20, 100, 50))
    assert.near(2, box.x, 1e-12)
    assert.near(8, box.y, 1e-12)
    assert.near(20, box.width, 1e-12)
    return assert.near(10, box.height, 1e-12)
  end)
  it("centre l'image plus étroite que la boîte", function()
    local box = direct.image_box(box_op(10, 40, 20, 100))
    assert.near(3, box.x, 1e-12)
    assert.near(3, box.y, 1e-12)
    assert.near(8, box.width, 1e-12)
    return assert.near(40, box.height, 1e-12)
  end)
  return it("ne dessine rien sans surface", function()
    assert.is_nil(direct.image_box(box_op(0, 20, 100, 50)))
    return assert.is_nil(direct.image_box(box_op(20, 20, 0, 50)))
  end)
end)
describe("gabc_direct.draw_image", function()
  it("dessine l'image à l'échelle et au décalage de la tranche", function()
    local calls = { }
    local real = _G.SILE
    _G.SILE = {
      outputter = {
        drawImage = function(_, ...)
          calls[#calls + 1] = {
            ...
          }
        end
      }
    }
    local op = {
      kind = "image",
      image_path = "img.png",
      image_width = 10,
      image_height = 10,
      x = 2,
      y = 3,
      width = 10,
      height = 6,
      ctm = {
        a = 1,
        b = 0,
        c = 0,
        d = 1,
        e = 5,
        f = 7
      }
    }
    direct.draw_image(op, 100, 200)
    _G.SILE = real
    assert.are.equal(1, #calls)
    local source, x, y, width, height, page = unpack(calls[1])
    assert.are.equal("img.png", source)
    assert.are.equal(1, page)
    assert.near(106.75, x, 1e-9)
    assert.near(207.5, y, 1e-9)
    assert.near(4.5, width, 1e-9)
    return assert.near(4.5, height, 1e-9)
  end)
  return it("dessine initialprint dans le même rectangle que l'image de contour", function()
    local calls = { }
    local real = _G.SILE
    _G.SILE = {
      outputter = {
        drawImage = function(_, ...)
          calls[#calls + 1] = {
            ...
          }
        end
      }
    }
    local op = {
      kind = "image",
      image_path = "img.png",
      image_width = 10,
      image_height = 10,
      x = 2,
      y = 3,
      width = 10,
      height = 6,
      ctm = {
        a = 1,
        b = 0,
        c = 0,
        d = 1,
        e = 5,
        f = 7
      }
    }
    direct.draw_image(op, 100, 200, "lettrine.pdf")
    _G.SILE = real
    assert.are.equal(1, #calls)
    local source, x, y, width, height, page = unpack(calls[1])
    assert.are.equal("lettrine.pdf", source)
    assert.are.equal(1, page)
    assert.near(106.75, x, 1e-9)
    assert.near(207.5, y, 1e-9)
    assert.near(4.5, width, 1e-9)
    assert.near(4.5, height, 1e-9)
    return assert.are.equal("img.png", op.image_path)
  end)
end)
describe("gabc_direct.insert_system", function()
  local state = { }
  before_each(function()
    os.execute("mkdir -p tmp/spec-direct-slice")
    local handle = io.open("tmp/spec-direct-slice/slice-1.svg", "wb")
    handle:write('<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" viewBox="0 0 200 100"><g class="chantLine" transform="translate(10,20)"></g></svg>')
    handle:close()
    state.real_sile = _G.SILE
    state.raws = { }
    state.images = { }
    state.events = { }
    state.box, state.advanced = nil, nil
    local raws = state.raws
    local images = state.images
    local events = state.events
    _G.SILE = {
      types = {
        length = function(value)
          return {
            tonumber = function()
              return value
            end
          }
        end,
        color = function(c)
          return c
        end
      },
      typesetter = {
        pushHbox = function(_, box)
          state.box = box
        end,
        frame = {
          state = {
            cursorX = {
              tonumber = function()
                return 100
              end
            },
            cursorY = {
              tonumber = function()
                return 300
              end
            }
          },
          advanceWritingDirection = function(_, width)
            state.advanced = width
          end
        }
      },
      outputter = {
        drawRaw = function(_, raw)
          raws[#raws + 1] = raw
          events[#events + 1] = {
            kind = "drawRaw",
            value = raw
          }
        end,
        setColor = function(_, color)
          events[#events + 1] = {
            kind = "setColor",
            color = color
          }
        end,
        pushColor = function(_, color)
          events[#events + 1] = {
            kind = "pushColor",
            color = color
          }
        end,
        popColor = function(_)
          events[#events + 1] = {
            kind = "popColor"
          }
        end,
        drawImage = function(_, source, ...)
          images[#images + 1] = {
            source = source,
            ...
          }
        end
      }
    }
  end)
  after_each(function()
    _G.SILE = state.real_sile
    return os.execute("rm -rf tmp/spec-direct-slice")
  end)
  it("isole la pile de couleurs de libtexpdf autour du q/Q de tranche", function()
    assert.is_true(direct.insert_system("tmp/spec-direct-slice/slice-1.svg", 200, 1, 10))
    state.box.outputYourself(state.box, _G.SILE.typesetter, nil)
    local events = state.events
    local is_black
    is_black = function(color)
      return color and color.r == 0 and color.g == 0 and color.b == 0
    end
    local push_index = nil
    for i, event in ipairs(events) do
      if event.kind == "pushColor" and is_black(event.color) then
        push_index = i
        break
      end
    end
    assert.is_truthy(push_index, "pushColor noir attendu")
    local q_index = nil
    for i = push_index + 1, #events do
      local event = events[i]
      if event.kind == "drawRaw" and event.value:match("^q ") then
        q_index = i
        break
      end
    end
    assert.is_truthy(q_index, "drawRaw q attendu après pushColor")
    local final_q = nil
    for i = #events, 1, -1 do
      local event = events[i]
      if event.kind == "drawRaw" and event.value == "Q" then
        final_q = i
        break
      end
    end
    assert.is_truthy(final_q, "drawRaw Q final attendu")
    local last_set = nil
    for i = 1, final_q - 1 do
      if events[i].kind == "setColor" then
        last_set = i
      end
    end
    assert.is_truthy(last_set, "setColor avant Q attendu")
    assert.is_true(is_black(events[last_set].color), "le dernier setColor avant Q doit être noir")
    local pop_index = nil
    for i = final_q + 1, #events do
      if events[i].kind == "popColor" then
        pop_index = i
        break
      end
    end
    return assert.is_truthy(pop_index, "popColor attendu après Q")
  end)
  it("décale le dessin du débord gauche sans élargir la boîte", function()
    assert.is_true(direct.insert_system("tmp/spec-direct-slice/slice-1.svg", 200, 1, 10))
    assert.are.equal(200, state.box.width:tonumber())
    state.box.outputYourself(state.box, _G.SILE.typesetter, nil)
    assert.is_truthy(state.raws[1]:match("^q 90%.000 "))
    return assert.are.equal(state.box.width, state.advanced)
  end)
  return it("substitue initialprint au dessin sans le ranger dans la pièce en cache", function()
    local svg = '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="200" height="100" viewBox="0 0 200 100">' .. '<g class="chantLine" transform="translate(10,20)">' .. '<image x="0" y="0" width="10" height="10" xlink:href="data:image/png;base64,' .. u.base64(png_data) .. '"></image></g></svg>'
    local handle = assert(io.open("tmp/spec-direct-slice/piece-image-1.svg", "wb"))
    handle:write(svg)
    handle:close()
    local path = "tmp/spec-direct-slice/piece-image-1.svg"
    assert.is_true(direct.insert_system(path, 200, 1, 0, "lettrine.pdf"))
    state.box.outputYourself(state.box, _G.SILE.typesetter, nil)
    assert.are.equal("lettrine.pdf", state.images[1].source)
    assert.is_true(direct.insert_system(path, 200, 1, 0))
    state.box.outputYourself(state.box, _G.SILE.typesetter, nil)
    assert.are.equal(2, #state.images)
    assert.is_truthy(state.images[2].source:match("%.png$"))
    return assert.are_not.equal("lettrine.pdf", state.images[2].source)
  end)
end)
describe("gabc_direct.shape_token", function()
  local real_sile = nil
  local real_hb = nil
  before_each(function()
    real_sile = _G.SILE
    real_hb = package.loaded["shapers.harfbuzz"]
  end)
  after_each(function()
    _G.SILE = real_sile
    package.loaded["shapers.harfbuzz"] = real_hb
  end)
  it("sans combinant : appel unique inchangé", function()
    local calls = { }
    local sentinel = {
      {
        gid = 42,
        width = 9,
        glyphAdvance = 9
      }
    }
    _G.SILE = {
      shaper = {
        shapeToken = function(self, text, options)
          calls[#calls + 1] = {
            text = text,
            options = options
          }
          return sentinel
        end
      }
    }
    local options = {
      family = "Minion Pro"
    }
    local result = direct.shape_token("abc", options)
    assert.are.equal(sentinel, result)
    assert.are.equal(1, #calls)
    assert.are.equal("abc", calls[1].text)
    return assert.are.equal(options, calls[1].options)
  end)
  return it("œ́ manquant : une seule œ, accent de largeur nulle centré, largeur totale = largeur sans accent", function()
    local normal_calls = 0
    _G.SILE = {
      shaper = {
        shapeToken = function(...)
          normal_calls = normal_calls + 1
        end,
        { }
      }
    }
    local hb_calls = { }
    package.loaded["shapers.harfbuzz"] = {
      shapeToken = function(self, text, options)
        hb_calls[#hb_calls + 1] = {
          text = text,
          options = options
        }
        if text == "œ\204\129" then
          return {
            {
              gid = 100,
              width = 10,
              glyphAdvance = 10,
              text = "",
              index = 0
            },
            {
              gid = 0,
              width = 0,
              glyphAdvance = 0,
              text = "œ\204\129",
              index = 0
            }
          }
        end
        if text == "´" then
          return {
            {
              gid = 200,
              width = 4,
              glyphAdvance = 4,
              text = "´",
              index = 0
            }
          }
        end
        return { }
      end
    }
    local options = {
      family = "Minion Pro"
    }
    local result = direct.shape_token("œ\204\129", options)
    assert.are.equal(0, normal_calls)
    assert.are.equal(2, #result)
    assert.are.equal(100, result[1].gid)
    assert.are.equal(10, result[1].width)
    assert.are.equal(100, result[1].gid)
    local accent = result[2]
    assert.are.equal(200, accent.gid)
    assert.are.equal(0, accent.width)
    assert.are.equal(0, accent.glyphAdvance)
    assert.are.equal(-7, accent.x_offset)
    assert.are.equal(0, accent.y_offset)
    assert.are.equal(0, accent.index)
    assert.is_nil(accent.fontOptions)
    local total = 0
    for _index_0 = 1, #result do
      local item = result[_index_0]
      total = total + item.width
    end
    return assert.are.equal(10, total)
  end)
end)
return describe("gabc_direct.draw_text_run", function()
  it("garde le chemin sans fontOptions inchangé", function()
    local calls = { }
    local real = _G.SILE
    _G.SILE = {
      shaper = {
        _name = "harfbuzz"
      },
      types = {
        color = function(c)
          return c
        end
      },
      outputter = {
        setFont = function(_, opts)
          calls[#calls + 1] = {
            kind = "setFont",
            options = opts
          }
        end,
        setColor = function(_, color)
          calls[#calls + 1] = {
            kind = "setColor",
            color = color
          }
        end,
        setCursor = function(_, x, y)
          calls[#calls + 1] = {
            kind = "setCursor",
            x = x,
            y = y
          }
        end,
        drawHbox = function(_, spec, width)
          calls[#calls + 1] = {
            kind = "drawHbox",
            spec = spec,
            width = width
          }
        end
      }
    }
    local opts = {
      family = "Minion"
    }
    local black = {
      0,
      0,
      0
    }
    local red = {
      255,
      0,
      0
    }
    local run = {
      options = opts,
      text = "ab",
      colors = {
        [1] = black,
        [2] = red
      },
      items = {
        {
          gid = 10,
          glyphAdvance = 6,
          width = 6,
          x_offset = 0,
          y_offset = 0,
          index = 0,
          text = "a"
        },
        {
          gid = 11,
          glyphAdvance = 7,
          width = 7,
          x_offset = 0,
          y_offset = 0,
          index = 1,
          text = "b"
        }
      }
    }
    direct.draw_text_run(run, 0, 0, 100, 200, 1)
    _G.SILE = real
    local kinds
    do
      local _accum_0 = { }
      local _len_0 = 1
      for _index_0 = 1, #calls do
        local c = calls[_index_0]
        _accum_0[_len_0] = c.kind
        _len_0 = _len_0 + 1
      end
      kinds = _accum_0
    end
    assert.are.same({
      "setFont",
      "setColor",
      "setCursor",
      "drawHbox",
      "setColor",
      "setCursor",
      "drawHbox"
    }, kinds)
    assert.are.equal(opts, calls[1].options)
    local hboxes
    do
      local _accum_0 = { }
      local _len_0 = 1
      for _index_0 = 1, #calls do
        local c = calls[_index_0]
        if c.kind == "drawHbox" then
          _accum_0[_len_0] = c
          _len_0 = _len_0 + 1
        end
      end
      hboxes = _accum_0
    end
    assert.are.equal(2, #hboxes)
    assert.are.same({
      10
    }, hboxes[1].spec.glyphString)
    assert.are.same({
      11
    }, hboxes[2].spec.glyphString)
    assert.are.equal(6, hboxes[1].width)
    assert.are.equal(7, hboxes[2].width)
    local cursors
    do
      local _accum_0 = { }
      local _len_0 = 1
      for _index_0 = 1, #calls do
        local c = calls[_index_0]
        if c.kind == "setCursor" then
          _accum_0[_len_0] = c
          _len_0 = _len_0 + 1
        end
      end
      cursors = _accum_0
    end
    assert.near(100, cursors[1].x, 1e-9)
    assert.near(200, cursors[1].y, 1e-9)
    assert.near(100 + 6, cursors[2].x, 1e-9)
    return assert.near(200, cursors[2].y, 1e-9)
  end)
  it("groupe par police et couleur avec un item de repli au milieu", function()
    local calls = { }
    local real = _G.SILE
    _G.SILE = {
      shaper = {
        _name = "fallback"
      },
      types = {
        color = function(c)
          return c
        end
      },
      outputter = {
        setFont = function(_, opts)
          calls[#calls + 1] = {
            kind = "setFont",
            options = opts
          }
        end,
        setColor = function(_, color)
          calls[#calls + 1] = {
            kind = "setColor",
            color = color
          }
        end,
        setCursor = function(_, x, y)
          calls[#calls + 1] = {
            kind = "setCursor",
            x = x,
            y = y
          }
        end,
        drawHbox = function(_, spec, width)
          calls[#calls + 1] = {
            kind = "drawHbox",
            spec = spec,
            width = width
          }
        end
      }
    }
    local main_opts = {
      family = "Minion"
    }
    local fallback_opts = {
      family = "Garamond"
    }
    local black = {
      0,
      0,
      0
    }
    local run = {
      options = main_opts,
      text = "axb",
      colors = {
        [1] = black,
        [2] = black,
        [3] = black
      },
      items = {
        {
          gid = 10,
          glyphAdvance = 6,
          width = 6,
          x_offset = 0,
          y_offset = 0,
          index = 0,
          text = "a"
        },
        {
          gid = 99,
          glyphAdvance = 8,
          width = 8,
          x_offset = 0,
          y_offset = 0,
          index = 0,
          text = "x",
          fontOptions = fallback_opts
        },
        {
          gid = 11,
          glyphAdvance = 7,
          width = 7,
          x_offset = 0,
          y_offset = 0,
          index = 2,
          text = "b"
        }
      }
    }
    direct.draw_text_run(run, 10, 20, 100, 200, 1)
    _G.SILE = real
    local set_fonts
    do
      local _accum_0 = { }
      local _len_0 = 1
      for _index_0 = 1, #calls do
        local c = calls[_index_0]
        if c.kind == "setFont" then
          _accum_0[_len_0] = c
          _len_0 = _len_0 + 1
        end
      end
      set_fonts = _accum_0
    end
    assert.are.equal(3, #set_fonts)
    assert.are.equal(main_opts, set_fonts[1].options)
    assert.are.equal(fallback_opts, set_fonts[2].options)
    assert.are.equal(main_opts, set_fonts[3].options)
    local hboxes
    do
      local _accum_0 = { }
      local _len_0 = 1
      for _index_0 = 1, #calls do
        local c = calls[_index_0]
        if c.kind == "drawHbox" then
          _accum_0[_len_0] = c
          _len_0 = _len_0 + 1
        end
      end
      hboxes = _accum_0
    end
    assert.are.equal(3, #hboxes)
    assert.are.same({
      10
    }, hboxes[1].spec.glyphString)
    assert.are.equal(6, hboxes[1].width)
    assert.are.same({
      99
    }, hboxes[2].spec.glyphString)
    assert.are.equal(8, hboxes[2].width)
    assert.are.same({
      11
    }, hboxes[3].spec.glyphString)
    assert.are.equal(7, hboxes[3].width)
    local cursors
    do
      local _accum_0 = { }
      local _len_0 = 1
      for _index_0 = 1, #calls do
        local c = calls[_index_0]
        if c.kind == "setCursor" then
          _accum_0[_len_0] = c
          _len_0 = _len_0 + 1
        end
      end
      cursors = _accum_0
    end
    assert.near(100 + 0.75 * 10, cursors[1].x, 1e-9)
    assert.near(100 + 0.75 * 10 + 6, cursors[2].x, 1e-9)
    assert.near(100 + 0.75 * 10 + 6 + 8, cursors[3].x, 1e-9)
    assert.near(200 + 0.75 * 20, cursors[1].y, 1e-9)
    assert.near(200 + 0.75 * 20, cursors[2].y, 1e-9)
    return assert.near(200 + 0.75 * 20, cursors[3].y, 1e-9)
  end)
  it("retrouve la couleur d'un item de repli à index relatif", function()
    local calls = { }
    local real = _G.SILE
    _G.SILE = {
      shaper = {
        _name = "fallback"
      },
      types = {
        color = function(c)
          return c
        end
      },
      outputter = {
        setFont = function(_, opts)
          calls[#calls + 1] = {
            kind = "setFont",
            options = opts
          }
        end,
        setColor = function(_, color)
          calls[#calls + 1] = {
            kind = "setColor",
            color = color
          }
        end,
        setCursor = function(_, x, y)
          calls[#calls + 1] = {
            kind = "setCursor",
            x = x,
            y = y
          }
        end,
        drawHbox = function(_, spec, width)
          calls[#calls + 1] = {
            kind = "drawHbox",
            spec = spec,
            width = width
          }
        end
      }
    }
    local main_opts = {
      family = "Minion"
    }
    local fallback_opts = {
      family = "Garamond"
    }
    local red = {
      255,
      0,
      0
    }
    local green = {
      0,
      255,
      0
    }
    local blue = {
      0,
      0,
      255
    }
    local run = {
      options = main_opts,
      text = "axb",
      colors = {
        [1] = red,
        [2] = green,
        [3] = blue
      },
      items = {
        {
          gid = 10,
          glyphAdvance = 6,
          width = 6,
          x_offset = 0,
          y_offset = 0,
          index = 0,
          text = "a"
        },
        {
          gid = 99,
          glyphAdvance = 8,
          width = 8,
          x_offset = 0,
          y_offset = 0,
          index = 0,
          text = "x",
          fontOptions = fallback_opts
        },
        {
          gid = 11,
          glyphAdvance = 7,
          width = 7,
          x_offset = 0,
          y_offset = 0,
          index = 2,
          text = "b"
        }
      }
    }
    direct.draw_text_run(run, 0, 0, 0, 0, 1)
    _G.SILE = real
    local colors_seen
    do
      local _accum_0 = { }
      local _len_0 = 1
      for _index_0 = 1, #calls do
        local c = calls[_index_0]
        if c.kind == "setColor" then
          _accum_0[_len_0] = c.color
          _len_0 = _len_0 + 1
        end
      end
      colors_seen = _accum_0
    end
    assert.are.equal(3, #colors_seen)
    local is_color
    is_color = function(c, r, g, b)
      return c and math.abs(c.r - r) < 1e-9 and math.abs(c.g - g) < 1e-9 and math.abs(c.b - b) < 1e-9
    end
    assert.is_true(is_color(colors_seen[1], 1, 0, 0))
    assert.is_true(is_color(colors_seen[2], 0, 1, 0))
    return assert.is_true(is_color(colors_seen[3], 0, 0, 1))
  end)
  return it("dessine glyphe par glyphe un texte crénelé", function()
    local boxes = { }
    local real = _G.SILE
    local noop
    noop = function() end
    _G.SILE = {
      shaper = {
        _name = "harfbuzz"
      },
      types = {
        color = function(c)
          return c
        end
      },
      outputter = {
        setFont = noop,
        setColor = noop,
        setCursor = noop,
        drawHbox = function(_, spec, width)
          boxes[#boxes + 1] = {
            spec = spec,
            width = width
          }
        end
      }
    }
    local draw
    draw = function(width)
      return direct.draw_text_run({
        options = {
          family = "Minion"
        },
        text = "Tr",
        colors = {
          {
            0,
            0,
            0
          }
        },
        items = {
          {
            gid = 53,
            glyphAdvance = 6.3,
            width = width,
            index = 0,
            text = "T"
          },
          {
            gid = 83,
            glyphAdvance = 3.9,
            width = 3.9,
            index = 1,
            text = "r"
          }
        }
      }, 0, 0, 0, 0, 1)
    end
    draw(5.5)
    draw(6.3)
    _G.SILE = real
    assert.is_true(boxes[1].spec.complex)
    assert.are.equal(5.5, boxes[1].spec.items[1].width)
    assert.are.equal(6.3, boxes[1].spec.items[1].glyphAdvance)
    assert.is_nil(boxes[2].spec.complex)
    return assert.are.same({
      53,
      83
    }, boxes[2].spec.glyphString)
  end)
end)
