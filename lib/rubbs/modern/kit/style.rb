# frozen_string_literal: true

module Rubbs
  module Modern
    module Kit
      # The palette of the kit (bbs-web's): the accent green and the text,
      # dim, rule, warning and error colours, the lit row's background.
      module Palette
        # The accent by default.
        GREEN    = Modern::Style[fg: 84]
        # The words.
        TEXT     = Modern::Style[fg: 250]
        # A note, a hint.
        DIM      = Modern::Style[fg: 244]
        # A rule.
        LINE     = Modern::Style[fg: 238]
        # A warning.
        YELLOW   = Modern::Style[fg: 221]
        # An error.
        RED      = Modern::Style[fg: 203]
        # The background of the lit row.
        SELECTED = Modern::Style[bg: 235]
        # Bold.
        BOLD     = Modern::Style[bold: true]
        # Back to plain.
        RESET    = Modern::Style::RESET
      end

      # How a board's modern screens look:
      #
      # [logo]      lines of the logo over the tabs (none: no logo)
      # [tabs]      the tabs in order, key => label
      # [right]     the words at the right of the tabs
      # [accent]    the colour of the logo, the lit tab, the top line and
      #             the lit row's arrow
      # [crumb]     the first words of a screen's top line (#crumbs), or
      #             +nil+
      # [max_width] the most columns a screen takes
      # [margin]    the columns of air on the left
      class Look < Data.define(:logo, :tabs, :right, :accent, :crumb, :max_width, :margin) # rubocop:disable Style/DataInheritance
        # A look; every part has its default.
        def initialize(
          logo: [],
          tabs: {},
          right: 'TAB switches',
          accent: Palette::GREEN,
          crumb: nil,
          max_width: 100,
          margin: 2
        )
          super
        end
      end

      # The look of a screen without one of its own.
      DEFAULT = Look.new

      # The helpers of a modern screen (Screen) and of a runner of them
      # (Tabs): the width and rows the screen gives, the margin, rules,
      # text fitted to a width with no control character, a menu row, the
      # logo and the tabs, the top line. The look comes from #look.
      module Style
        include Palette

        # The Look; the runner's (Tabs#look) on a page of one, else DEFAULT.
        def look
          host = self #: untyped
          runner = (host.pages if respond_to?(:pages)) #: _Runner?
          return DEFAULT unless runner

          runner.respond_to?(:look) ? runner.look : DEFAULT
        end

        # The columns of the screen, after the margin.
        def width
          line = session #: Common::Screens::_Line
          line.term_cols.clamp(40, look.max_width) - look.margin
        end

        # The rows of the screen.
        def rows
          line = session #: Common::Screens::_Line
          line.term_rows.clamp(12, 200)
        end

        # The margin as spaces.
        def pad = ' ' * look.margin

        # A rule across the width.
        def rule = "#{LINE}#{'─' * width}#{RESET}"

        # +text+ cut or padded to +size+ columns, an ellipsis where it was cut;
        # no control character of it reaches the caller.
        def fit(text, size)
          size = [size, 0].max
          text = plain(text)
          text.length > size ? "#{text[0, [size - 1, 0].max]}…" : text.ljust(size)
        end

        # +text+ on one line with no control or bidi character (Rubbs::Common::Text.clean).
        def plain(text) = Common::Text.clean(text, keep_newlines: false).tr("\t", ' ')

        # A row of a menu: +label+ in +size+ columns and +note+, lit with an
        # arrow when chosen.
        def menu_row(label, note, size, lit:)
          "#{lit ? "#{SELECTED}#{look.accent}▸ " : '  '}#{BOLD}#{fit(label, size)}#{RESET}" \
            "#{SELECTED if lit}#{DIM}#{fit(note, width - size - 2)}#{RESET}"
        end

        # The logo and the tabs, +tab+ lit, and a rule under them.
        def masthead(tab) = ['', *look.logo.map { |l| "#{look.accent}#{l}#{RESET}" }, tabs_line(tab), rule]

        # The tabs, +tab+ lit, and the look's words at the right.
        def tabs_line(tab)
          right = look.right.to_s
          "#{tab_labels(tab).join("#{LINE}│#{RESET}")}#{' ' * [tabs_room(right), 1].max}#{DIM}#{right}#{RESET}"
        end

        # The columns between the tabs and +right+.
        def tabs_room(right)
          labels = look.tabs.values.sum { |l| l.length + 2 } #: Integer
          width - labels - (look.tabs.size - 1) - right.length
        end

        # Each tab's label, +tab+ lit.
        def tab_labels(tab)
          look.tabs.map do |key, label|
            key == tab ? "#{SELECTED}#{look.accent}#{BOLD} #{label} #{RESET}" : "#{DIM} #{label} #{RESET}"
          end
        end

        # The top line of a screen: the look's crumb, +path+, and +right+.
        def crumbs(path, right = '')
          right = plain(right)
          left  = fit(crumb_words(path), width - right.length - 1).rstrip
          "#{look.accent}#{BOLD}#{left}#{RESET}#{' ' * [width - left.length - right.length, 1].max}#{DIM}#{right}#{RESET}"
        end

        # The words of the top line: the look's crumb and +path+.
        def crumb_words(path) = look.crumb ? "#{look.crumb} › #{path}" : path.to_s

        # A time (epoch seconds) as a date and time, or "never".
        def date(at) = at ? Time.at(at).strftime('%Y-%m-%d %H:%M') : 'never'
      end
    end
  end
end
