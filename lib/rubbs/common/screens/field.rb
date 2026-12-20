# frozen_string_literal: true

module Rubbs
  module Common
    module Screens
      # A one-line input field at the cursor, for a modern terminal and a
      # Commodore 64 alike: it starts from a text that can be edited rather
      # than typed again, the cursor keys move in it, typing inserts at the
      # cursor and DEL (backspace) deletes before it. A text longer than the
      # field scrolls sideways. The text and the cursor live in a
      # Rubbs::Common::Screens::TextBuffer, so the editing keys do what they do in a Rubbs::Common::Screens::Editor.
      #
      # The field takes +width+ columns from where the cursor is; on a C64 keep
      # it out of the last column. It moves the cursor with a Rubbs::Common::Screens::Cursor,
      # only sideways.
      #
      # Keys:
      #
      # [cursor left, right] move
      # [HOME, END]          the start and the end of the text
      # [DEL, backspace]     deletes the character before the cursor
      # [Delete]             deletes the character under the cursor
      # [RETURN]             ends the input
      # [RUN/STOP, ←, Esc]   cancels it
      #
      #   session.write ' title> '
      #   title = Rubbs::Common::Screens::Field.new(session, text: post.title, width: 31, max: 80).run
      class Field
        # The keys that cancel the input.
        CANCEL_KEYS = %i[escape interrupt].freeze
        # A line end in a prompt: CRLF, CR or LF.
        LINE_END = /\r\n|\r|\n/

        # Writes +prompt+ and runs a field after it as wide as the rest of the
        # screen: +cols+ less the last line of +prompt+ and the last column.
        # Returns what #run returns: the text, or +nil+ when cancelled.
        #
        # [text] the text to start from
        # [max]  the most characters the text may hold, or +nil+
        # [mask] shown in place of every character, or +nil+
        # [cols] the screen width; default the session's
        #
        #   name = Rubbs::Common::Screens::Field.ask(session, " name> ", max: 20)
        def self.ask(session, prompt, text: '', max: nil, mask: nil, cols: session.term_cols)
          session.write(prompt)
          last  = prompt.to_s.split(LINE_END, -1).last.to_s
          taken = Modern::FrameBuffer.visible_width(last) #: Integer
          width = cols - 1 - taken
          new(session, text: text, width: width, max: max, mask: mask).run
        end

        # Creates a field for +session+.
        #
        # [text]  the text to start from, the cursor at its end
        # [width] the columns the field takes, at least 2
        # [max]   the most characters the text may hold; +nil+ means TextBuffer::MAX_LENGTH
        # [mask]  shown in place of every character (for a password, e.g.
        #         <tt>'*'</tt>), or +nil+ to show the text
        def initialize(session, width:, text: '', max: nil, mask: nil)
          @session = session
          @screen  = Cursor.new(session)
          @buffer  = TextBuffer.new(text, max: max, single_line: true)
          @width   = [width, 2].max
          @mask    = mask
          @scroll  = 0
        end

        # Runs the field until RETURN or a cancel key, then writes a line end,
        # so the cursor is at the start of the next line.
        #
        # Returns the text on RETURN and +nil+ when cancelled. Raises IOError
        # when the caller hangs up.
        def run
          paint
          loop do
            key = @screen.key
            return finish(@buffer.text) if key == :enter
            return finish(nil) if CANCEL_KEYS.include?(key)

            apply(key)
            paint
          end
        end

        private

        def finish(result)
          @session.write(Modern::Ansi::CRLF)
          result
        end

        # HOME and END go to the ends of the text; any other key edits it.
        def apply(key)
          case key
          when :home then @buffer.place(0, 0)
          when :end  then @buffer.place(0, text.length)
          else @buffer.edit(key)
          end
        end

        def text = @buffer.lines[0]

        # Draws the visible part of the text over the whole field and puts the
        # cursor at its place.
        def paint
          scroll
          out = @screen.move(1, 1) << @screen.cells(shown).ljust(@width)
          @screen.wrote(@width)
          out << @screen.move(1, 1 + @buffer.pos - @scroll)
          @session.write(out)
        end

        # Scrolls the text so the cursor is in the field; the last column of
        # the field is kept for the cursor when it stands at the end.
        def scroll
          pos = @buffer.pos
          @scroll = [pos - @width + 1, 0].max if pos - @scroll > @width - 1
          @scroll = pos if pos < @scroll
          @scroll = [@scroll, text.length - @width + 1].min.clamp(0..) #: Integer
        end

        # The part of the text in the field, masked when a mask is set.
        def shown
          part = text[@scroll, @width] || ''
          mask = @mask
          mask ? mask * part.length : part
        end
      end
    end
  end
end
