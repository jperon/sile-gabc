-- gabc_options: SILE option helpers with minimal SILE/SU doubles. Runs
-- under bare LuaJIT: SILE itself is never loaded. The module reads the
-- SILE/SU globals at call time, so installing them around each test is
-- enough.

gabc_options = require "gabc_options"

values = {}

install = ->
   values = {}
   _G.SILE = {
      settings: {
         get: (name) => values[name]
         set: (name, value) => values[name] = value
      }
      types: {
         unit: { pt: true, mm: true, ["%fw"]: true }
      }
   }
   _G.SU = {
      cast: (kind, spec) ->
         number = tonumber spec\match "^([%d%.]+)"
         unit = spec\match "[%a%%]+$"
         unless number and _G.SILE.types.unit[unit]
            error "bad measurement: " .. spec
         { tonumber: => number }
      error: (message) -> error message, 0
   }

remove = ->
   _G.SILE = nil
   _G.SU = nil
   values = {}

describe "gabc_options", ->
   before_each install
   after_each remove

   describe "option", ->
      it "prefers the block option, even a false one", ->
         assert.are.equal "5pt", gabc_options.option { width: "5pt" }, "width"
         assert.is_false gabc_options.option { width: false }, "width"

      it "falls back to the gabc setting", ->
         values["gabc.width"] = "10pt"
         assert.are.equal "10pt", gabc_options.option {}, "width"
         assert.is_nil gabc_options.option {}, "notescale"

   describe "number_option", ->
      it "returns the default for a missing or empty value", ->
         assert.are.equal 1, gabc_options.number_option {}, "notescale", 1
         assert.are.equal 1, gabc_options.number_option { notescale: "" }, "notescale", 1
         assert.is_nil gabc_options.number_option {}, "initialheight", nil

      it "converts numbers and numeric strings, keeping 0", ->
         assert.are.equal 2, gabc_options.number_option { notescale: 2 }, "notescale", 1
         assert.are.equal 1.5, gabc_options.number_option { notescale: "1.5" }, "notescale", 1
         assert.are.equal 0, gabc_options.number_option { notescale: 0 }, "notescale", 1

      it "falls back to the default for a non-numeric value", ->
         assert.are.equal 1, gabc_options.number_option { notescale: "x" }, "notescale", 1

      it "reads the setting when the block does not set it", ->
         values["gabc.textscale"] = "2"
         assert.are.equal 2, gabc_options.number_option {}, "textscale", 1

   describe "scale_option", ->
      it "defaults to 1", ->
         assert.are.equal 1, gabc_options.scale_option {}
         assert.are.equal 1, gabc_options.scale_option { initialscale: "" }

      it "accepts a number, a decimal string and a percentage", ->
         assert.are.equal 2, gabc_options.scale_option { initialscale: 2 }
         assert.are.equal 1.5, gabc_options.scale_option { initialscale: "1.5" }
         assert.are.equal 1.5, gabc_options.scale_option { initialscale: " 1,5 " }
         assert.are.equal 1.5, gabc_options.scale_option { initialscale: "150%" }

      it "reads the setting when the block does not set it", ->
         values["gabc.initialscale"] = "50%"
         assert.are.equal 0.5, gabc_options.scale_option {}

      it "rejects a non-numeric value", ->
         assert.has_error (-> gabc_options.scale_option { initialscale: "abc" }),
            "gabc: invalid initialscale value 'abc' (number or percentage)"

      it "rejects a non-positive scale", ->
         assert.has_error (-> gabc_options.scale_option { initialscale: "0" }),
            "gabc: initialscale must be positive"
         assert.has_error (-> gabc_options.scale_option { initialscale: -2 }),
            "gabc: initialscale must be positive"

   describe "offset_option", ->
      it "defaults to zero staff intervals", ->
         assert.are.same { value: 0, unit: "staff" },
            gabc_options.offset_option {}, "initialxoffset"
         assert.are.same { value: 0, unit: "staff" },
            gabc_options.offset_option { initialyoffset: "" }, "initialyoffset"

      it "takes a number or a bare/staff/si number as staff intervals", ->
         for value in *{ 2, "2", "2si", "2staff", " 2 " }
            assert.are.same { value: 2, unit: "staff" },
               gabc_options.offset_option { initialxoffset: value }, "initialxoffset"

      it "takes a percentage as a fraction, with an optional comma", ->
         assert.are.same { value: 0.5, unit: "fraction" },
            gabc_options.offset_option { initialxoffset: "50%" }, "initialxoffset"
         assert.are.same { value: 0.015, unit: "fraction" },
            gabc_options.offset_option { initialxoffset: "1,5%" }, "initialxoffset"

      it "resolves a SILE length to SVG units", ->
         offset = gabc_options.offset_option { initialyoffset: "10pt" }, "initialyoffset"
         assert.are.equal "svg", offset.unit
         assert.is_true math.abs(offset.value - 10 * gabc_options.SVG_PER_PT) < 1e-9

      it "rejects an invalid value", ->
         assert.has_error (-> gabc_options.offset_option { initialxoffset: "abc" }, "initialxoffset"),
            "gabc: invalid initialxoffset value 'abc' (staff intervals, SILE length or percentage)"
         assert.has_error (-> gabc_options.offset_option { initialxoffset: "10zz" }, "initialxoffset"),
            "gabc: invalid initialxoffset value '10zz' (staff intervals, SILE length or percentage)"

   describe "dimension_value", ->
      length = { kind: "length" }
      ratio = { kind: "ratio" }

      it "keeps numbers and drops an empty value", ->
         assert.are.equal 3, gabc_options.dimension_value "x", 3, length
         assert.is_nil gabc_options.dimension_value "x", "  ", length

      it "keeps bare values and engine units as text", ->
         for value in *{ "2", "50%", "2staff", "2si", "2em" }
            assert.are.equal value, gabc_options.dimension_value "x", value, length

      it "converts a SILE length to PostScript points", ->
         assert.are.equal "10bp", gabc_options.dimension_value "x", "10pt", length
         assert.are.equal "10bp", gabc_options.dimension_value "x", " 10pt ", length

      it "leaves unknown or unparsable values to the engine", ->
         assert.are.equal "10zz", gabc_options.dimension_value "x", "10zz", length
         assert.are.equal "abc", gabc_options.dimension_value "x", "abc", length
         assert.are.equal "10 true pt", gabc_options.dimension_value "x", "10 true pt", length

      it "accepts only numbers and percentages for a ratio", ->
         assert.are.equal "2", gabc_options.dimension_value "staffsize", "2", ratio
         assert.are.equal "150%", gabc_options.dimension_value "staffsize", "150%", ratio
         assert.has_error (-> gabc_options.dimension_value "staffsize", "10pt", ratio),
            "gabc: dimension staffsize is a factor (number or percentage), not a length: '10pt'"

   describe "dimension_options", ->
      it "is nil when no dimension is set", ->
         assert.is_nil gabc_options.dimension_options {}

      it "reads and converts the settings", ->
         values["gabc.staffsize"] = "150%"
         values["gabc.interglyphspace"] = "10pt"
         assert.are.same { staffsize: "150%", interglyphspace: "10bp" },
            gabc_options.dimension_options {}

      it "lets the block override the setting", ->
         values["gabc.staffsize"] = "150%"
         assert.are.same { staffsize: 2 },
            gabc_options.dimension_options { staffsize: 2 }

      it "drops an empty value", ->
         assert.is_nil gabc_options.dimension_options { staffsize: "" }

      it "propagates an invalid ratio length", ->
         assert.has_error (-> gabc_options.dimension_options { staffsize: "10pt" }),
            "gabc: dimension staffsize is a factor (number or percentage), not a length: '10pt'"
