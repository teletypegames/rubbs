# frozen_string_literal: true

module Rubbs
  module Common
    module Screens
      # Where the cursor of a session is, as far as the code drawing on it
      # knows, and the escape sequences that move it from there: the drawing
      # primitives Rubbs::Common::Screens::Field and Rubbs::Common::Screens::Editor share.
      #
      # Moves are relative, from the position the cursor was last moved to or
      # written up to, so a C64 never gets HOME. On a PETSCII line the cursor
      # goes down with RETURN rather than cursor down: what is drawn works the
      # same through the C64's screen editor and through a terminal program
      # that handles the control codes itself.
      #
      # The methods return the bytes to write rather than writing them, so a
      # caller sends a whole screen update at once.
      class Cursor
        # What the keys are called on each face, for the hints: +:enter+
        # takes, +:back+ leaves.
        KEY_NAMES = {
          modern:  { enter: 'Enter', back: 'Esc' },
          petscii: { enter: 'RETURN', back: 'STOP/←' }
        }.freeze #: Hash[face, Hash[role, String]]

        # The row of the cursor, 1-based (relative to where counting began).
        attr_reader :row
        # The column of the cursor, 1-based (relative to where counting began).
        attr_reader :col

        # Starts counting at +row+, +col+ on the screen of +session+.
        def initialize(session, row: 1, col: 1)
          @session = session
          @petscii = session.respond_to?(:petscii?) && session.petscii?
          @row     = row
          @col     = col
        end

        # True when the session is a PETSCII line (a C64).
        def petscii? = @petscii

        # What the key +role+ (+:enter+ or +:back+, see KEY_NAMES) is called
        # on the session's face.
        def key_name(role) = KEY_NAMES.fetch(@petscii ? :petscii : :modern).fetch(role)

        # Reads a key from the session (see Rubbs::Common::Line::Telnet#readkey): +:idle+ when
        # +timeout+ seconds pass without one, when given. Raises IOError when
        # the caller hangs up.
        def key(timeout: nil)
          key = @session.readkey(timeout: timeout)
          raise IOError, 'the caller hung up' if key.nil?

          key
        end

        # Returns the bytes that reset the colours, clear the screen and home
        # the cursor (on a C64 CLR homes it by itself), and counts from 1, 1.
        def clear
          @row = 1
          @col = 1
          @petscii ? "#{Modern::Ansi::RESET}#{Modern::Ansi::CLEAR_SCREEN}" : "#{Modern::Ansi::RESET}#{Modern::Ansi::CLEAR}"
        end

        # Returns the bytes that move the cursor to +row+, +col+.
        def move(row, col)
          out = +''
          if row > @row && @petscii
            out << (Modern::Ansi::CRLF * (row - @row))
            @col = 1
          elsif row != @row
            out << (row > @row ? "#{Modern::Ansi::CSI}#{row - @row}B" : "#{Modern::Ansi::CSI}#{@row - row}A")
          end
          out << (col > @col ? "#{Modern::Ansi::CSI}#{col - @col}C" : "#{Modern::Ansi::CSI}#{@col - col}D") unless col == @col
          @row = row
          @col = col
          out
        end

        # Counts +count+ characters written at the cursor: it is that many
        # columns further right.
        def wrote(count)
          @col += count
        end

        # +text+ as the screen shows it, one cell a character: on a C64 a
        # character with no single PETSCII glyph becomes ? (see
        # Rubbs::Petscii.cell), so the columns stay where they are counted.
        def cells(text)
          @petscii ? text.each_char.map { |c| Petscii.cell(c) }.join : text
        end
      end
    end
  end
end
