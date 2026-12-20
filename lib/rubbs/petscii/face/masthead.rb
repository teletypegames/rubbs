# frozen_string_literal: true

module Rubbs
  module Petscii
    class Face
      # The masthead of a Face: lines written one under the other.
      class Masthead
        include Colors

        # Evaluates the declarations of the block.
        def initialize(&)
          @parts = [] #: Array[part]
          instance_eval(&)
        end

        # Lines as they are (a drawing in PETSCII colours).
        def art(lines)
          listed = lines #: untyped
          lines_part(Array(listed))
        end

        # +word+ in reversed blocks (Rubbs::Common::Text::BlockFont.petscii), one colour per
        # row.
        def logo(word, colors:, glyphs: {}, indent: 2)
          lines_part(Common::Text::BlockFont.petscii(word, colors: colors, glyphs: glyphs, indent: indent))
        end

        # A line of text in +color+, +indent+ spaces in (default 1); a block
        # gives the text (evaluated in the face).
        def line(text = nil, color: LG, indent: 1, &block)
          content = block || text
          @parts << ->(face) { face.puts("#{' ' * indent}#{color}#{shown(face, content)}#{LG}") }
        end

        # A dim rule across the screen.
        def rule = @parts << ->(face) { face.puts(face.rule_line) }

        # +count+ empty lines.
        def gap(count = 1) = lines_part([''] * count)

        # Writes the masthead on +face+.
        def draw(face)
          @parts.each { |part| part.call(face) }
        end

        private

        def shown(face, content)
          case content
          when Proc
            run = content #: ^() [self: Face] -> _ToS
            face.instance_exec(&run)
          else content
          end
        end

        def lines_part(lines) = @parts << ->(face) { lines.each { |l| face.puts(l) } }
      end
    end
  end
end
