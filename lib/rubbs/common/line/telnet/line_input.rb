# frozen_string_literal: true

module Rubbs
  module Common
    module Line
      module Telnet
        # Line input of a telnet line: #readline echoes what the caller types,
        # with Backspace, on an ANSI terminal and a Commodore 64 alike.
        module LineInput
          # @type instance: Session

          # The most bytes #readline keeps in a line; further characters are
          # dropped.
          MAX_LINE = 1024
          # Takes back the last character on the caller's screen: back, space,
          # back.
          ERASE = "\b \b"

          # Reads a line typed by the caller, echoing it back, and returns it as
          # a UTF-8 String without the line end (invalid bytes removed), or +nil+
          # on hangup. Backspace deletes the last character; control characters
          # and bytes beyond MAX_LINE are ignored. ENTER writes a CRLF.
          #
          # [mask] when given, echoed in place of each character (for passwords,
          #        e.g. <tt>'*'</tt>); +nil+ echoes the characters themselves
          def readline(mask: nil)
            line = +''.b
            loop do
              raw  = @client.read(1) or return nil
              byte = telnet_data(raw.ord) or next
              done = edit_line(line, line_key(byte), mask)
              return done if done
            end
          end

          # Reads a line of a program on the line (Rubbs::Common::Call::Machine):
          # bytes up to a CR or LF, telnet commands filtered out, nothing
          # echoed, no PETSCII decoding. Returns the line as a binary String
          # without its end (an empty line is skipped), +:timeout+ when no
          # line came within +timeout+ seconds, +nil+ on hangup. A line longer
          # than +max+ bytes is cut there.
          def machine_line(timeout: 30, max: MAX_LINE)
            line     = +''.b
            deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
            loop do
              raw = machine_byte(deadline)
              return raw unless raw.is_a?(String)

              byte = telnet_data(raw.ord) or next
              if [Ascii::CR, Ascii::LF].include?(byte)
                return line unless line.empty?
              elsif line.bytesize < max
                line << byte.chr
              end
            end
          end

          private

          # The next raw byte before +deadline+ (a monotonic time): a one-byte
          # String, +:timeout+ or +nil+ on hangup.
          def machine_byte(deadline)
            left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
            left.positive? ? read_byte(left) : :timeout
          end

          # What +byte+ does to the line: +:enter+, +:backspace+, a character to
          # add (a String), or +nil+.
          def line_key(byte)
            return Petscii.key(byte) if @petscii
            return if line_end_pair?(byte)

            key = Keys::CONTROL_KEYS[byte]
            return key if %i[enter backspace].include?(key)

            byte.chr if byte >= Ascii::SPACE
          end

          # Applies +key+ to +line+ (a binary String, changed in place). Returns
          # the finished line on +:enter+, else +nil+.
          def edit_line(line, key, mask)
            case key
            when :enter     then finish_line(line)
            when :backspace then erase_char(line)
            when String     then type_char(line, key, mask)
            end
          end

          def finish_line(line)
            write Modern::Ansi::CRLF
            line.dup.force_encoding(Encoding::UTF_8).scrub('')
          end

          def erase_char(line)
            return if line.empty?

            text = line.dup.force_encoding(Encoding::UTF_8)
            line.replace((text.valid_encoding? ? text.chop : text.byteslice(0...-1).to_s).b)
            write ERASE
            nil
          end

          def type_char(line, char, mask)
            return if line.bytesize >= MAX_LINE

            line << char.b
            write(echo_of(char, mask))
            nil
          end

          # A UTF-8 continuation byte adds no character, so no mask either.
          def echo_of(char, mask)
            return char if mask.nil?

            utf8_tail?(char.b.ord) ? '' : mask
          end
        end
      end
    end
  end
end
