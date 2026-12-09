local js = require("exsurge.js")
local swashShapes = {
  {
    -52.75,
    39.8,
    -34,
    -63.7,
    51.9,
    18.7,
    62.9,
    16,
    1.08,
    0.22,
    21.5,
    0.4,
    0.96
  },
  {
    -68.75,
    32,
    -37.5,
    -67.2,
    47.7,
    18,
    59.4,
    19.1,
    0.67,
    0.35,
    21.4,
    0.69,
    0.17
  },
  {
    -70,
    26.5,
    -38,
    -70.8,
    43.3,
    10.2,
    57.3,
    12.8,
    0.62,
    0.28,
    11.6,
    0.11,
    0.83
  },
  {
    -70,
    27.8,
    -38,
    -73.1,
    41.7,
    9.6,
    55.8,
    9.9,
    0.52,
    0.3,
    8.3,
    0.05,
    0.95
  },
  {
    -70,
    30.7,
    -46.1,
    -74.7,
    40.2,
    10.6,
    52,
    8.2,
    0.52,
    0.26,
    6.8,
    0.02,
    0.92
  }
}
local swashWidths = {
  302.344,
  377.343,
  377.344,
  420,
  462.656
}
local porrectusSwashWidth
porrectusSwashWidth = function(interval)
  local i = math.min(3, math.max(0, math.floor(interval) - 1))
  return swashWidths[i + 1] + (interval - 1 - i) * (swashWidths[i + 2] - swashWidths[i + 1])
end
local lerp
lerp = function(p, q, k)
  return {
    p[1] + k * (q[1] - p[1]),
    p[2] + k * (q[2] - p[2])
  }
end
local swashEdge
swashEdge = function(p, q, angle, kp, kq)
  local a = math.atan2(q[2] - p[2], q[1] - p[1]) + (angle * math.pi) / 180
  local meet = {
    p[1] + (q[2] - p[2]) / math.tan(a),
    q[2]
  }
  return {
    p,
    lerp(p, meet, kp),
    lerp(q, meet, kq),
    q
  }
end
local pointOn
pointOn = function(c, t)
  local u = 1 - t
  local out = { }
  for i = 1, 2 do
    out[i] = u * u * u * c[1][i] + 3 * u * u * t * c[2][i] + 3 * u * t * t * c[3][i] + t * t * t * c[4][i]
  end
  return out
end
local splitCurve
splitCurve = function(c, t)
  local p01 = lerp(c[1], c[2], t)
  local p12 = lerp(c[2], c[3], t)
  local p23 = lerp(c[3], c[4], t)
  local p012 = lerp(p01, p12, t)
  local p123 = lerp(p12, p23, t)
  local mid = lerp(p012, p123, t)
  return {
    {
      c[1],
      p01,
      p012,
      mid
    },
    {
      mid,
      p123,
      p23,
      c[4]
    }
  }
end
local inward
inward = function(p, q)
  local dx = q[1] - p[1]
  local dy = q[2] - p[2]
  local length = js.jshypot(dx, dy)
  return {
    -dy / length,
    dx / length
  }
end
local insetCurve
insetCurve = function(c, d, pieces)
  local insetPieces = { }
  for i = pieces, 1, -1 do
    local piece, rest
    do
      local _obj_0 = splitCurve(c, 1 / i)
      piece, rest = _obj_0[1], _obj_0[2]
    end
    c = rest
    local n0 = inward(piece[1], piece[2])
    local n1 = inward(piece[3], piece[4])
    local half = (splitCurve(piece, 0.5))[1]
    local nMid = inward(half[3], half[4])
    local p0 = {
      piece[1][1] + d * n0[1],
      piece[1][2] + d * n0[2]
    }
    local p3 = {
      piece[4][1] + d * n1[1],
      piece[4][2] + d * n1[2]
    }
    local u0 = {
      n0[2],
      -n0[1]
    }
    local u1 = {
      n1[2],
      -n1[1]
    }
    local rx = ((half[4][1] + d * nMid[1] - (p0[1] + p3[1]) / 2) * 8) / 3
    local ry = ((half[4][2] + d * nMid[2] - (p0[2] + p3[2]) / 2) * 8) / 3
    local det = u1[1] * u0[2] - u0[1] * u1[2]
    local a = (u1[1] * ry - rx * u1[2]) / det
    local b = (u0[1] * ry - u0[2] * rx) / det
    if not (math.abs(det) > 1e-3 and a > 0 and b > 0) then
      a = js.jshypot(piece[2][1] - piece[1][1], piece[2][2] - piece[1][2])
      b = js.jshypot(piece[4][1] - piece[3][1], piece[4][2] - piece[3][2])
    end
    insetPieces[#insetPieces + 1] = {
      p0,
      {
        p0[1] + a * u0[1],
        p0[2] + a * u0[2]
      },
      {
        p3[1] - b * u1[1],
        p3[2] - b * u1[2]
      },
      p3
    }
  end
  return insetPieces
end
local crossing
crossing = function(curves, x, after, fromEnd)
  if fromEnd == nil then
    fromEnd = false
  end
  for k = 0, #curves - 1 do
    local i
    if fromEnd then
      i = #curves - 1 - k
    else
      i = k
    end
    local c = curves[i + 1]
    local f
    f = function(t)
      return (pointOn(c, t))[1] - x
    end
    for s = 0, 15 do
      local _continue_0 = false
      repeat
        do
          local lo
          if fromEnd then
            lo = 1 - s / 16
          else
            lo = s / 16
          end
          local hi
          if fromEnd then
            hi = lo - 1 / 16
          else
            hi = lo + 1 / 16
          end
          if f(lo) * f(hi) > 0 then
            _continue_0 = true
            break
          end
          for _ = 1, 30 do
            local mid = (lo + hi) / 2
            if f(lo) * f(mid) <= 0 then
              hi = mid
            else
              lo = mid
            end
          end
          local part = (splitCurve(c, (lo + hi) / 2))
          return {
            i,
            part[(function()
              if after then
                return 2
              else
                return 1
              end
            end)()]
          }
        end
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
  end
  return error("porrectusSwash: the hole's edges don't meet")
end
local pathPoint
pathPoint = function(p)
  return js.numstr(js.jsround(p[1] * 1000) / 1000) .. " " .. js.numstr(js.jsround(p[2] * 1000) / 1000)
end
local pathData
pathData = function(curves)
  local last = pathPoint(curves[1][1])
  local data = "M" .. last
  for _index_0 = 1, #curves do
    local c = curves[_index_0]
    local start = pathPoint(c[1])
    local endp = pathPoint(c[4])
    if start ~= last then
      data = data .. "L" .. start
    end
    if c[2] ~= c[1] or c[3] ~= c[4] then
      data = data .. "C" .. pathPoint(c[2]) .. " " .. pathPoint(c[3]) .. " " .. pathPoint(c[4])
    elseif endp ~= start then
      data = data .. "L" .. endp
    end
    last = endp
  end
  return data .. "z"
end
local reverse
reverse = function(a)
  local out = { }
  for i = #a, 1, -1 do
    out[#out + 1] = a[i]
  end
  return out
end
local porrectusSwash
porrectusSwash = function(drop, width, hollow)
  if hollow == nil then
    hollow = false
  end
  local at = math.min(4, math.max(0, drop / 100 - 1))
  local row = math.min(3, math.floor(at))
  local shape = { }
  for i = 1, 13 do
    local value = swashShapes[row + 1][i]
    shape[i] = value + (at - row) * (swashShapes[row + 2][i] - value)
  end
  local aT, tX, tY, cY, rY, eX, eY, d0, l0, l1, d1, l2, l3 = unpack(shape)
  local x1 = width - 50
  local A = {
    -50,
    aT
  }
  local B = {
    -50,
    aT + 118.75
  }
  local T = {
    x1 - tX,
    drop + tY
  }
  local C = {
    x1,
    drop + cY
  }
  local R = {
    x1,
    drop + rY
  }
  local E = {
    x1 - eX,
    drop + eY
  }
  local top = swashEdge(A, T, d0, l0, l1)
  local upturn = {
    T,
    {
      T[1] + 8.5,
      T[2]
    },
    {
      x1 - 8.1,
      C[2] + 29.2
    },
    C
  }
  local bottom = reverse(swashEdge(B, E, d1, l3, l2))
  local paths = {
    {
      type = "positive",
      data = pathData({
        top,
        upturn,
        {
          C,
          C,
          R,
          R
        },
        {
          R,
          {
            x1,
            R[2] + 10.8
          },
          {
            E[1] + 5.9,
            E[2]
          },
          E
        },
        bottom
      })
    }
  }
  if hollow then
    local d = 18
    local tops = insetCurve(top, d, 4)
    local upturns = insetCurve(upturn, d, 2)
    local bottoms = insetCurve(bottom, d, 4)
    local ta, topFrom
    do
      local _obj_0 = crossing(tops, -50 + d, true)
      ta, topFrom = _obj_0[1], _obj_0[2]
    end
    local tc, upturnTo
    do
      local _obj_0 = crossing(upturns, x1 - d, false)
      tc, upturnTo = _obj_0[1], _obj_0[2]
    end
    local level = bottoms[1][1][1] < x1 - d
    local te = nil
    local bottomFrom = nil
    if level then
      te = 0
      bottomFrom = bottoms[1]
    else
      do
        local _obj_0 = crossing(bottoms, x1 - d, true, true)
        te, bottomFrom = _obj_0[1], _obj_0[2]
      end
    end
    local tb, bottomTo
    do
      local _obj_0 = crossing(bottoms, -50 + d, false)
      tb, bottomTo = _obj_0[1], _obj_0[2]
    end
    local bottomPart = { }
    if te == tb then
      bottomPart = {
        (crossing({
          bottomFrom
        }, -50 + d, false))[2]
      }
    else
      bottomPart[#bottomPart + 1] = bottomFrom
      for i = te + 2, tb do
        bottomPart[#bottomPart + 1] = bottoms[i]
      end
      bottomPart[#bottomPart + 1] = bottomTo
    end
    local corner = {
      x1 - d,
      bottoms[1][1][2]
    }
    local negative = {
      topFrom
    }
    for i = ta + 2, #tops do
      negative[#negative + 1] = tops[i]
    end
    for i = 1, tc do
      negative[#negative + 1] = upturns[i]
    end
    negative[#negative + 1] = upturnTo
    if level then
      negative[#negative + 1] = {
        corner,
        corner,
        corner,
        corner
      }
    end
    for _index_0 = 1, #bottomPart do
      local part = bottomPart[_index_0]
      negative[#negative + 1] = part
    end
    paths[#paths + 1] = {
      type = "negative",
      data = pathData(negative)
    }
  end
  local above = math.max(-aT, -C[2])
  return {
    paths = paths,
    bounds = {
      x = 0,
      y = 0,
      width = width,
      height = above + E[2]
    },
    origin = {
      x = 50,
      y = above
    },
    align = "left"
  }
end
return {
  porrectusSwashWidth = porrectusSwashWidth,
  porrectusSwash = porrectusSwash
}
