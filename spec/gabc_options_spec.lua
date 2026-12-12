local gabc_options = require("gabc_options")
local values = { }
local install
install = function()
  values = { }
  _G.SILE = {
    settings = {
      get = function(self, name)
        return values[name]
      end,
      set = function(self, name, value)
        values[name] = value
      end
    },
    types = {
      unit = {
        pt = true,
        mm = true,
        ["%fw"] = true
      }
    }
  }
  _G.SU = {
    cast = function(kind, spec)
      local number = tonumber(spec:match("^([%d%.]+)"))
      local unit = spec:match("[%a%%]+$")
      if not (number and _G.SILE.types.unit[unit]) then
        error("bad measurement: " .. spec)
      end
      return {
        tonumber = function(self)
          return number
        end
      }
    end,
    error = function(message)
      return error(message, 0)
    end
  }
end
local remove
remove = function()
  _G.SILE = nil
  _G.SU = nil
  values = { }
end
return describe("gabc_options", function()
  before_each(install)
  after_each(remove)
  describe("option", function()
    it("prefers the block option, even a false one", function()
      assert.are.equal("5pt", gabc_options.option({
        width = "5pt"
      }, "width"))
      return assert.is_false(gabc_options.option({
        width = false
      }, "width"))
    end)
    return it("falls back to the gabc setting", function()
      values["gabc.width"] = "10pt"
      assert.are.equal("10pt", gabc_options.option({ }, "width"))
      return assert.is_nil(gabc_options.option({ }, "notescale"))
    end)
  end)
  describe("number_option", function()
    it("returns the default for a missing or empty value", function()
      assert.are.equal(1, gabc_options.number_option({ }, "notescale", 1))
      assert.are.equal(1, gabc_options.number_option({
        notescale = ""
      }, "notescale", 1))
      return assert.is_nil(gabc_options.number_option({ }, "initialheight", nil))
    end)
    it("converts numbers and numeric strings, keeping 0", function()
      assert.are.equal(2, gabc_options.number_option({
        notescale = 2
      }, "notescale", 1))
      assert.are.equal(1.5, gabc_options.number_option({
        notescale = "1.5"
      }, "notescale", 1))
      return assert.are.equal(0, gabc_options.number_option({
        notescale = 0
      }, "notescale", 1))
    end)
    it("falls back to the default for a non-numeric value", function()
      return assert.are.equal(1, gabc_options.number_option({
        notescale = "x"
      }, "notescale", 1))
    end)
    return it("reads the setting when the block does not set it", function()
      values["gabc.textscale"] = "2"
      return assert.are.equal(2, gabc_options.number_option({ }, "textscale", 1))
    end)
  end)
  describe("scale_option", function()
    it("defaults to 1", function()
      assert.are.equal(1, gabc_options.scale_option({ }))
      return assert.are.equal(1, gabc_options.scale_option({
        initialscale = ""
      }))
    end)
    it("accepts a number, a decimal string and a percentage", function()
      assert.are.equal(2, gabc_options.scale_option({
        initialscale = 2
      }))
      assert.are.equal(1.5, gabc_options.scale_option({
        initialscale = "1.5"
      }))
      assert.are.equal(1.5, gabc_options.scale_option({
        initialscale = " 1,5 "
      }))
      return assert.are.equal(1.5, gabc_options.scale_option({
        initialscale = "150%"
      }))
    end)
    it("reads the setting when the block does not set it", function()
      values["gabc.initialscale"] = "50%"
      return assert.are.equal(0.5, gabc_options.scale_option({ }))
    end)
    it("rejects a non-numeric value", function()
      return assert.has_error((function()
        return gabc_options.scale_option({
          initialscale = "abc"
        })
      end), "gabc: invalid initialscale value 'abc' (number or percentage)")
    end)
    return it("rejects a non-positive scale", function()
      assert.has_error((function()
        return gabc_options.scale_option({
          initialscale = "0"
        })
      end), "gabc: initialscale must be positive")
      return assert.has_error((function()
        return gabc_options.scale_option({
          initialscale = -2
        })
      end), "gabc: initialscale must be positive")
    end)
  end)
  describe("offset_option", function()
    it("defaults to zero staff intervals", function()
      assert.are.same({
        value = 0,
        unit = "staff"
      }, gabc_options.offset_option({ }, "initialxoffset"))
      return assert.are.same({
        value = 0,
        unit = "staff"
      }, gabc_options.offset_option({
        initialyoffset = ""
      }, "initialyoffset"))
    end)
    it("takes a number or a bare/staff/si number as staff intervals", function()
      local _list_0 = {
        2,
        "2",
        "2si",
        "2staff",
        " 2 "
      }
      for _index_0 = 1, #_list_0 do
        local value = _list_0[_index_0]
        assert.are.same({
          value = 2,
          unit = "staff"
        }, gabc_options.offset_option({
          initialxoffset = value
        }, "initialxoffset"))
      end
    end)
    it("takes a percentage as a fraction, with an optional comma", function()
      assert.are.same({
        value = 0.5,
        unit = "fraction"
      }, gabc_options.offset_option({
        initialxoffset = "50%"
      }, "initialxoffset"))
      return assert.are.same({
        value = 0.015,
        unit = "fraction"
      }, gabc_options.offset_option({
        initialxoffset = "1,5%"
      }, "initialxoffset"))
    end)
    it("resolves a SILE length to SVG units", function()
      local offset = gabc_options.offset_option({
        initialyoffset = "10pt"
      }, "initialyoffset")
      assert.are.equal("svg", offset.unit)
      return assert.is_true(math.abs(offset.value - 10 * gabc_options.SVG_PER_PT) < 1e-9)
    end)
    return it("rejects an invalid value", function()
      assert.has_error((function()
        return gabc_options.offset_option({
          initialxoffset = "abc"
        }, "initialxoffset")
      end), "gabc: invalid initialxoffset value 'abc' (staff intervals, SILE length or percentage)")
      return assert.has_error((function()
        return gabc_options.offset_option({
          initialxoffset = "10zz"
        }, "initialxoffset")
      end), "gabc: invalid initialxoffset value '10zz' (staff intervals, SILE length or percentage)")
    end)
  end)
  describe("dimension_value", function()
    local length = {
      kind = "length"
    }
    local ratio = {
      kind = "ratio"
    }
    it("keeps numbers and drops an empty value", function()
      assert.are.equal(3, gabc_options.dimension_value("x", 3, length))
      return assert.is_nil(gabc_options.dimension_value("x", "  ", length))
    end)
    it("keeps bare values and engine units as text", function()
      local _list_0 = {
        "2",
        "50%",
        "2staff",
        "2si",
        "2em"
      }
      for _index_0 = 1, #_list_0 do
        local value = _list_0[_index_0]
        assert.are.equal(value, gabc_options.dimension_value("x", value, length))
      end
    end)
    it("converts a SILE length to PostScript points", function()
      assert.are.equal("10bp", gabc_options.dimension_value("x", "10pt", length))
      return assert.are.equal("10bp", gabc_options.dimension_value("x", " 10pt ", length))
    end)
    it("leaves unknown or unparsable values to the engine", function()
      assert.are.equal("10zz", gabc_options.dimension_value("x", "10zz", length))
      assert.are.equal("abc", gabc_options.dimension_value("x", "abc", length))
      return assert.are.equal("10 true pt", gabc_options.dimension_value("x", "10 true pt", length))
    end)
    return it("accepts only numbers and percentages for a ratio", function()
      assert.are.equal("2", gabc_options.dimension_value("staffsize", "2", ratio))
      assert.are.equal("150%", gabc_options.dimension_value("staffsize", "150%", ratio))
      return assert.has_error((function()
        return gabc_options.dimension_value("staffsize", "10pt", ratio)
      end), "gabc: dimension staffsize is a factor (number or percentage), not a length: '10pt'")
    end)
  end)
  return describe("dimension_options", function()
    it("is nil when no dimension is set", function()
      return assert.is_nil(gabc_options.dimension_options({ }))
    end)
    it("reads and converts the settings", function()
      values["gabc.staffsize"] = "150%"
      values["gabc.interglyphspace"] = "10pt"
      return assert.are.same({
        staffsize = "150%",
        interglyphspace = "10bp"
      }, gabc_options.dimension_options({ }))
    end)
    it("lets the block override the setting", function()
      values["gabc.staffsize"] = "150%"
      return assert.are.same({
        staffsize = 2
      }, gabc_options.dimension_options({
        staffsize = 2
      }))
    end)
    it("drops an empty value", function()
      return assert.is_nil(gabc_options.dimension_options({
        staffsize = ""
      }))
    end)
    return it("propagates an invalid ratio length", function()
      return assert.has_error((function()
        return gabc_options.dimension_options({
          staffsize = "10pt"
        })
      end), "gabc: dimension staffsize is a factor (number or percentage), not a length: '10pt'")
    end)
  end)
end)
