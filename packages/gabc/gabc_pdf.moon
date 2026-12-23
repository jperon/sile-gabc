-- PDF text scaling for the lyric width scale.
--
-- The engine lays the lyrics out at lyricWidthScale and asks the SVG renderer
-- to condense or expand the glyphs with textLength + lengthAdjust=
-- "spacingAndGlyphs" (see its docs/agents/lyric-width.md). librsvg ignores
-- textLength, so the package marks every lyric text with a sentinel fill in
-- the SVG (mark_lyrics) and scales the matching text runs in the PDF produced
-- by rsvg + Ghostscript (condense_lyrics): each marked q/Q scope gets a Tz
-- (horizontal text scaling) operator, which scales the glyph shapes and their
-- advances without touching their height or baseline. A text matrix is
-- rewritten as a fallback when the marked run has no q/Q scope around it.
--
-- Plain Lua, no SILE dependency: unit-tested under bare LuaJIT.

M = {}

-- Nearly black, so a run that escapes the rewrite stays indistinguishable
-- from the black it replaces; picked in order of absence from the SVG.
SENTINELS = { "#010203", "#020301", "#030102", "#010302", "#020103", "#030201" }

hex_rgb = (hex) ->
   r = tonumber hex\sub(2, 3), 16
   g = tonumber hex\sub(4, 5), 16
   b = tonumber hex\sub(6, 7), 16
   { r / 255, g / 255, b / 255 }

-- Shortest decimal form of a matrix component: 0.96, 8.00078, -1.
format_number = (value) ->
   if value == 0
      return "0"
   text = string.format "%.6f", value
   text = text\gsub "0+$", ""
   text = text\gsub "%.$", ""
   text

-- The sentinel colour to mark the lyrics with: the first candidate absent
-- from the slice (an existing use would be scaled by mistake).
M.sentinel_for = (svg) ->
   lower = (svg or "")\lower!
   for candidate in *SENTINELS
      return candidate unless lower\find candidate, 1, true
   SENTINELS[1]

-- Whether a class attribute lists the lyric token ("lyric", but also
-- "directive lyric" or any other combined class).
is_lyric_class = (classes) ->
   for token in (classes or "")\gmatch "%S+"
      return true if token == "lyric"
   false

-- Give every lyric <text> element the sentinel fill. Tspans with a fill of
-- their own (a rubric inside the lyrics) keep it: only the default black of
-- the lyric line is marked. Returns the marked SVG and the sentinel used.
M.mark_lyrics = (svg, sentinel) ->
   sentinel = sentinel or M.sentinel_for svg
   marked = svg\gsub '(<text[^>]-)>', (tag) ->
      classes = tag\match 'class="([^"]*)"'
      return tag .. ">" unless is_lyric_class classes
      if tag\find 'style="', 1, true
         replaced = tag\gsub 'style="([^"]*)"', (style) ->
            if style == ""
               'style="fill:' .. sentinel .. '"'
            else
               'style="' .. style .. ';fill:' .. sentinel .. '"'
         replaced .. ">"
      else
         tag .. ' style="fill:' .. sentinel .. '">'
   marked, sentinel

parse_rgb = (line) ->
   r, g, b = line\match "^%s*([%d%.%-]+)%s+([%d%.%-]+)%s+([%d%.%-]+)%s+rg%s*$"
   return nil unless r
   { tonumber(r), tonumber(g), tonumber(b) }

is_target = (rgb, target) ->
   for index = 1, 3
      return false if math.abs(rgb[index] - target[index]) > 5e-4
   true

-- The six components of a text matrix line ("a b c d e f Tm").
parse_tm = (line) ->
   return nil unless line\match "Tm%s*$"
   values = {}
   for value in line\gmatch "[%d%.%-]+"
      values[#values + 1] = tonumber value
   return nil unless #values == 6
   values

-- Scale the text-space x axis: both components of its image (a, b) shrink,
-- so glyph widths and advances shrink while y (height, baseline) is intact.
scale_tm = (values, scale) ->
   parts = {
      format_number values[1] * scale
      format_number values[2] * scale
      format_number values[3]
      format_number values[4]
      format_number values[5]
      format_number values[6]
   }
   table.concat(parts, " ") .. " Tm"

-- Drop one fraction digit from y, then x, of a scaled matrix line. Returns
-- the shortened line and how many characters it lost.
trim_tm = (line) ->
   tokens = {}
   for token in line\gmatch "%S+"
      tokens[#tokens + 1] = token
   for index = 6, 5, -1
      token = tokens[index]
      if token and token\find "%."
         shortened = token\sub 1, -2
         shortened = shortened\sub 1, -2 if shortened\match "%.$"
         continue if shortened == "" or shortened == "-"
         removed = #token - #shortened
         tokens[index] = shortened
         return table.concat(tokens, " "), removed
   nil

-- Horizontal text scaling: Tz takes a percentage (96 = 96 %).
scale_text = (scale) -> format_number(scale * 100) .. " Tz"

-- Split a content stream into lines, the last one without a newline.
split_lines = (content) ->
   lines = {}
   position = 1
   while true
      newline = content\find "\n", position, true
      if newline
         lines[#lines + 1] = content\sub position, newline - 1
         position = newline + 1
      else
         lines[#lines + 1] = content\sub position
         break
   lines

-- A colour line: the sentinel fill becomes black, scaled in its scope; any
-- other colour ends the sentinel run.
condense_color_line = (state, lines, index, line, rgb, scale, target) ->
   unless is_target rgb, target
      state.sentinel = false
      return
   replacement = "0 0 0 rg"
   scope = state.scopes[#state.scopes]
   if scope
      -- The colour is set inside a q/Q scope: scale it there, Q restores the
      -- state. The whole scope is a lyric line, colour changes inside it
      -- included.
      replacement = replacement .. " " .. scale_text(scale)
      scope.lyric = true
      scope.scaled = true
   else
      -- Outside a scope: the next q gets the scale.
      state.pending = true
   state.sentinel = true
   state.delta = state.delta + #replacement - #line
   lines[index] = replacement
   state.color_line = state.color_line or index
   state.changed = true

-- A q: push a scope; a pending scale is written right after it.
condense_open_scope = (state, lines, index, line, scale) ->
   outer = state.scopes[#state.scopes]
   lyric = state.pending or state.sentinel or (outer and outer.lyric) or false
   scope = { sentinel: state.sentinel, lyric: lyric, scaled: false }
   state.scopes[#state.scopes + 1] = scope
   if state.pending
      insertion = " " .. scale_text(scale)
      lines[index] = line .. insertion
      state.delta = state.delta + #insertion
      scope.scaled = true
      state.pending = false

-- A Q: pop the scope and restore the sentinel run it was opened in.
condense_close_scope = (state) ->
   scope = table.remove state.scopes
   state.sentinel = scope.sentinel if scope

-- A text matrix outside a scaled scope: scale it when its run is a lyric one.
condense_text_matrix = (state, lines, index, line, scale) ->
   values = parse_tm line
   scaled_scope = false
   for scope in *state.scopes
      scaled_scope = true if scope.scaled
   top = state.scopes[#state.scopes]
   if values and not scaled_scope and (state.pending or state.sentinel or (top and top.lyric))
      replacement = scale_tm values, scale
      state.delta = state.delta + #replacement - #line
      lines[index] = replacement
      state.tm_lines[#state.tm_lines + 1] = index
      state.changed = true

-- Restore the stream length: drop matrix fraction digits for an excess, pad
-- the colour line for a shortfall. Returns whether the length is preserved.
fix_stream_length = (state, lines) ->
   if state.delta > 0
      for index = #state.tm_lines, 1, -1
         break if state.delta == 0
         position = state.tm_lines[index]
         while state.delta > 0
            trimmed, removed = trim_tm lines[position]
            break unless trimmed
            lines[position] = trimmed
            state.delta = state.delta - removed
   if state.delta < 0 and state.color_line
      lines[state.color_line] = lines[state.color_line] .. string.rep " ", -state.delta
      state.delta = 0
   -- No room left to keep the stream at its length: keep it untouched
   -- rather than shift the xref of the PDF.
   state.delta == 0

-- Rewrite one content stream: replace the sentinel fill by black and scale
-- the text drawn under it. A q/Q scope opened under the sentinel gets a Tz
-- operator, so every glyph and advance inside is scaled while the text
-- origin stays put; Q restores the previous state. A rubric tspan of the
-- same lyric line changes the colour but stays in the scaled scope. When the
-- marked run has no q/Q scope, its text matrix is scaled instead. The stream
-- length is preserved -- the xref of the PDF stays valid -- by padding the
-- colour line with the characters saved on it (the sentinel fill is always
-- longer than "0 0 0 rg"), or by dropping matrix fraction digits when the
-- replacement is longer. Returns the new content and whether it was changed;
-- unchanged content is returned as is.
condense_stream = (content, scale, target) ->
   lines = split_lines content
   state = {
      sentinel: false
      pending: false
      scopes: {}
      delta: 0
      color_line: nil
      tm_lines: {}
      changed: false
   }
   for index, line in ipairs lines
      rgb = parse_rgb line
      if rgb
         condense_color_line state, lines, index, line, rgb, scale, target
         continue
      trimmed = line\match "^%s*(.-)%s*$"
      if trimmed == "q"
         condense_open_scope state, lines, index, line, scale
      elseif trimmed == "Q"
         condense_close_scope state
      else
         condense_text_matrix state, lines, index, line, scale
   return content, false unless state.changed
   return content, false unless fix_stream_length state, lines
   table.concat(lines, "\n"), true

-- Condense the marked lyric runs of every content stream of `pdf`.
M.condense_lyrics = (pdf, scale, sentinel) ->
   scale = tonumber scale
   return pdf if not scale or scale == 1 or not sentinel
   target = hex_rgb sentinel
   pieces = {}
   position = 1
   scan = 1
   changed = false
   while true
      stream_start = pdf\find "stream", scan, true
      break unless stream_start
      after = stream_start + 6
      eol = pdf\sub after, after
      -- "endstream" contains "stream": only a real stream keyword, followed
      -- by its end of line, starts a stream.
      if pdf\sub(stream_start - 3, stream_start - 1) == "end" or (eol != "\n" and eol != "\r")
         scan = after
         continue
      content_start = after + 1
      content_start = after + 2 if eol == "\r"
      stream_end = pdf\find "\nendstream", content_start, true
      break unless stream_end
      content = pdf\sub content_start, stream_end - 1
      condensed, modified = content, false
      if content\find "BT", 1, true
         condensed, modified = condense_stream content, scale, target
      pieces[#pieces + 1] = pdf\sub position, content_start - 1
      pieces[#pieces + 1] = condensed
      position = stream_end
      scan = stream_end
      changed = changed or modified
   return pdf unless changed
   pieces[#pieces + 1] = pdf\sub position
   table.concat pieces

M.SENTINELS = SENTINELS
M.hex_rgb = hex_rgb

M
