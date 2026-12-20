# frozen_string_literal: true

module Rubbs
  module Common
    module Screens
      class Pages
        # The line of text Rubbs::Common::Screens::Pages#read_line is reading: what the caller
        # typed so far, and what the screen shows around it. The runner keeps
        # it while the line is read (Rubbs::Common::Screens::Pages#line) and the page or the
        # runner draws it, in its own look, where it wants.
        #
        # Keys: a printable character is added (up to +max+), DEL or backspace
        # takes the last one back, RETURN takes the line, RUN/STOP, Esc or
        # Ctrl-C gives it up.
        class Line
          # The keys that give the line up.
          CANCEL_KEYS = %i[escape interrupt].freeze

          # [label] the words before the line (+nil+ for none)
          # [hint]  a line of help to show with it (+nil+ for none)
          # [max]   the most characters it takes, +nil+ for no limit
          # [mask]  shown in place of every character (a password: <tt>*</tt>),
          #         +nil+ to show the text
          attr_reader :label, :hint, :max, :mask
          # The text typed so far.
          attr_reader :text

          # A line starting from +text+; see the attributes.
          def initialize(label: nil, hint: nil, text: '', max: nil, mask: nil)
            @label = label
            @hint  = hint
            @max   = max
            @mask  = mask
            @text  = +text.to_s
            @text  = @text[0, max].to_s if max
          end

          # Answers +key+. Returns +:done+ on RETURN, +:cancel+ on a cancel
          # key, +nil+ otherwise (the text may have changed).
          def key(key)
            case key
            when :enter then :done
            when *CANCEL_KEYS then :cancel
            when :backspace then @text.chop! && nil
            when String then add(key)
            end
          end

          # The last +width+ characters of the text: the part a field of that
          # width shows, the end in sight; the mask in their place when there
          # is one.
          def tail(width)
            part = @text[-[width, 1].max..] || @text
            mask = @mask
            mask ? mask * part.length : part
          end

          # The whole text as a screen shows it: the mask in place of each
          # character when there is one.
          def shown
            mask = @mask
            mask ? mask * @text.length : @text
          end

          private

          def add(key)
            max = @max
            @text << key if Text.printable?(key) && (max.nil? || @text.length < max)
            nil
          end
        end
      end
    end
  end
end
