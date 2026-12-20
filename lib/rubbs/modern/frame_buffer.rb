# frozen_string_literal: true

require_relative 'frame_buffer/cell'

module Rubbs
  module Modern
    # An off-screen grid of character cells, each holding one character and
    # the SGR escape sequence that styles it. Widgets and windows draw into a
    # frame buffer with 1-based coordinates; #diff then turns the changes
    # since the previous frame into the ANSI bytes to send to the terminal.
    #
    # Its class methods are rubbs' one set of tools for ANSI text: ::plain,
    # ::visible_width, ::clip_ansi and ::wrap_ansi (the one word-wrap).
    #
    #   buf = Rubbs::Modern::FrameBuffer.new(80, 24)
    #   buf.box(x: 1, y: 1, width: 20, height: 5, title: 'Hello')
    #   session.write(buf.diff(Rubbs::Modern::FrameBuffer.new(80, 24)))
    #
    # Anything drawn outside the grid is clipped.
    class FrameBuffer
      # The empty cell a cleared buffer is filled with: a space, no style.
      BLANK = Cell.of(' ', nil)
      # SGR reset with no parameter, the short form of Ansi::RESET.
      SHORT_RESET = "\e[m"
      # The two SGR resets, the long form and the short one.
      RESETS = [Ansi::RESET, SHORT_RESET].freeze
      # A character a cell never holds: a C0 control, DEL, a C1 control or a
      # bidirectional control, any of which would move or restyle the caller's
      # screen behind the frame buffer's back.
      CONTROL_CHAR = /[\u0000-\u001F\u007F-\u009F#{Common::Text::BIDI_CONTROLS}]/
      # One token of ANSI text: a CSI sequence (first group), a CSI sequence
      # cut off by the end of the text (second group) or one character
      # (third group).
      ANSI_TOKEN = /(#{Ansi::CSI_RE})|(\e\[[^A-Za-z~]*\z)|(.)/m
      # Box-drawing characters per frame style (+:single+, +:double+): the
      # corners +:tl+, +:tr+, +:bl+, +:br+ and the edges +:h+, +:v+.
      BOX_CHARS = {
        single: { tl: '┌', tr: '┐', bl: '└', br: '┘', h: '─', v: '│' },
        double: { tl: '╔', tr: '╗', bl: '╚', br: '╝', h: '═', v: '║' }
      }.freeze #: Hash[Symbol, box_chars]

      # The width (+cols+) and height (+rows+) of the grid in cells.
      attr_reader :cols, :rows

      # Creates a blank buffer of +cols+ by +rows+ cells with the cursor at the
      # top left.
      def initialize(cols, rows)
        @cols = cols
        @rows = rows
        clear
      end

      # Fills every cell with BLANK and moves the cursor to the top left.
      def clear
        @cells = Array.new(@rows) { Array.new(@cols) { BLANK } }
        @cx    = 0
        @cy    = 0
        @clip  = nil
      end

      # Runs the block with drawing clipped to the rectangle of +width+ ×
      # +height+ cells whose top left is +x+, +y+ (1-based): what is written
      # outside it is dropped, as if it were off the grid. Inside an outer
      # clip the two rectangles meet. A view larger than its window draws
      # itself shifted and stays in its bounds:
      #
      #   frame.clip(view.x, view.y, view.width, view.height) do
      #     Rubbs::Modern::Art.draw(art, frame, x: view.x, y: view.y - scroll)
      #   end
      #
      # Returns the block's value.
      def clip(x, y, width, height)
        outer = @clip
        @clip = meet(outer, [x - 1, y - 1, x - 1 + width, y - 1 + height])
        begin
          yield
        ensure
          @clip = outer
        end
      end

      # Moves the cursor to column +col+, row +row+ (1-based). Off-screen
      # positions are kept as they are: whatever is written there is clipped,
      # not piled up in the last column or row.
      def move(col, row)
        @cx = col - 1
        @cy = row - 1
      end

      # Writes +text+ character by character from the cursor with style +sgr+,
      # advancing the cursor. Control characters (CONTROL_CHAR, escape
      # sequences among them) are dropped and take no cell; characters off the
      # grid are dropped.
      def write(text, sgr: nil)
        return if @cy >= @rows

        text = self.class.text(text)
        text = text.gsub(CONTROL_CHAR, '') if text.match?(CONTROL_CHAR)
        left, right = span(text.length)
        lay(text, sgr, left, right) if left < right
        @cx += text.length
      end

      # Writes +text+ from the cursor, interpreting its SGR sequences: they
      # add to +base_sgr+, the starting style, and a reset (<tt>\e[m</tt>,
      # <tt>\e[0m</tt>) returns to it. <tt>\e[nC</tt> writes +n+ styled
      # spaces. Other escape sequences and control characters (CONTROL_CHAR)
      # are skipped.
      def write_ansi(text, base_sgr: nil)
        sgr = base_sgr
        self.class.text(text).scan(ANSI_TOKEN) do |match|
          seq, _cut, char = match #: [String?, String?, String?]
          if seq
            sgr = csi(seq, sgr, base_sgr)
          elsif char && !char.match?(CONTROL_CHAR)
            put(char, sgr)
          end
        end
      end

      # Returns the ANSI byte String that turns a screen showing the frame
      # buffer +from+ into this one: only changed cells are written, with a
      # cursor move only where the next changed cell is not adjacent. Each
      # style change starts from a reset; the stream ends with a reset when
      # any styled cell was written. Both buffers must have the same size.
      def diff(from)
        out   = +''
        state = { sgr: :none, at: nil } #: diff_state
        changes(from).each { |r, c, cell| out << diff_cell(r, c, cell, state) }
        out << Ansi::RESET if state[:sgr] != :none && state[:sgr]
        out
      end

      protected

      # Returns whether the cursor is inside the grid.
      def visible?
        clip = @clip
        inside?(0, 0, @cols, @rows) && (clip.nil? || inside?(clip[0], clip[1], clip[2], clip[3]))
      end

      # Returns the Cell at the 0-based +row+ and +col+.
      def cell_at(row, col)
        @cells[row][col]
      end

      # Returns the row of Cells at the 0-based +row+.
      def row_at(row) = @cells[row]

      private

      # Whether the cursor is in the rectangle from +left+, +top+ to +right+,
      # +bottom+ (0-based, the right and bottom edges outside).
      def inside?(left, top, right, bottom) = @cx >= left && @cy >= top && @cx < right && @cy < bottom

      # The rectangle where +outer+ (or no clip, nil) and +inner+, each
      # <tt>[left, top, right, bottom]</tt> 0-based with the right and bottom
      # edges outside, meet.
      def meet(outer, inner)
        return inner if outer.nil?

        [[outer[0], inner[0]].max, [outer[1], inner[1]].max, [outer[2], inner[2]].min, [outer[3], inner[3]].min]
      end

      # The columns (0-based, the right one outside) where +length+ cells
      # written from the cursor show: on the grid and in the clip.
      def span(length)
        clip = @clip
        return [0, 0] if @cy.negative? || (clip && (@cy < clip[1] || @cy >= clip[3]))

        left  = [@cx, 0, clip ? clip[0] : 0].max
        right = [@cx + length, @cols, clip ? clip[2] : @cols].min
        [left, right]
      end

      # Puts the characters of +text+ written from the cursor that fall in
      # columns +left+ to +right+ into the cursor's row: a run of one
      # character as one shared cell.
      def lay(text, sgr, left, right)
        row   = @cells[@cy]
        first = text[0].to_s
        return row.fill(Cell.of(first, sgr), left, right - left) if text.count(first) == text.length

        chars = text.chars[(left - @cx)...(right - @cx)] || []
        chars.each_with_index { |ch, i| row[left + i] = Cell.of(ch, sgr) }
      end

      def put(char, sgr)
        @cells[@cy][@cx] = Cell.of(char, sgr) if visible?
        @cx += 1
      end

      # Acts on the CSI sequence +seq+ written in style +sgr+, and returns
      # the style after it: an SGR sequence adds to +sgr+ (a reset returns to
      # +base_sgr+), a cursor right writes styled spaces.
      def csi(seq, sgr, base_sgr)
        params = seq[2...-1]
        case seq[-1]
        when 'm' then ['', '0'].include?(params) ? base_sgr : "#{sgr}#{seq}"
        when 'C' then [params.to_i, 1].max.clamp(1, @cols).times { put(' ', sgr) } && sgr
        else sgr
        end
      end

      # The cells that differ from +from+: [row, col, cell], 0-based.
      def changes(from)
        (0...@rows).flat_map do |r|
          row = @cells[r]
          next [] if row == from.row_at(r)

          (0...@cols).filter_map { |c| [r, c, row[c]] unless row[c].equal?(from.cell_at(r, c)) || row[c] == from.cell_at(r, c) }
        end
      end

      # The bytes of one changed cell: a cursor move unless it follows the
      # last one, its style from a reset when it changes, its character.
      def diff_cell(row, col, cell, state)
        out = +''
        out << "#{Ansi::CSI}#{row + 1};#{col + 1}H" unless state[:at] == [row, col]
        out << Ansi::RESET << cell.sgr.to_s if cell.sgr != state[:sgr]
        state[:sgr] = cell.sgr
        state[:at]  = [row, col + 1]
        out << cell.char
      end
    end
  end
end

require_relative 'frame_buffer/wrap'
require_relative 'frame_buffer/ansi_text'
require_relative 'frame_buffer/drawing'
