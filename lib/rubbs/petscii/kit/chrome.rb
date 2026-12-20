# frozen_string_literal: true

module Rubbs
  module Petscii
    module Kit
      # The frame around every screen of a Frame: the menu bar on row 0 (the
      # title, then the places, the active one lit and the one under the
      # cursor white while the tabs have the focus), a tab's sub-menu or line
      # on row 1, and the hint bar on row 24. What it shows and in which
      # colours is given when it is made:
      #
      #   Rubbs::Petscii::Kit::Chrome.new(
      #     title:    'TTG GATE',
      #     places:   [[:own, 'OWN'], [:discover, 'GLOBAL'], [:account, 'PROFILE']],
      #     menu:     [[:search, '/Find', 0], [:browse, 'Browse', 0]],
      #     menu_tab: :discover,
      #     hotkeys:  { 'o' => :own, 'q' => :quit }
      #   )
      class Chrome
        # A place of the menu bar: its +key+, +label+, the index of the letter
        # that opens it, and the column it starts at.
        class Place < Data.define(:key, :label, :hotkey, :col) # rubocop:disable Style/DataInheritance
          # The letter that opens it, as the label writes it.
          def sign
            label[hotkey] #: String
          end

          # The letter that opens it, lower case.
          def letter = sign.downcase
        end

        # A place of the sub-menu: +key+ the section it opens, +label+, the
        # index of its +hotkey+ sign in the label, and the column it starts
        # at.
        class Item < Data.define(:key, :label, :hotkey, :col) # rubocop:disable Style/DataInheritance
          # The sign that opens it, as the label writes it.
          def sign
            label[hotkey] #: String
          end

          # The sign that opens it, lower case.
          def letter = sign.downcase
        end

        # The colours by default:
        #
        # [bar]        the menu bar (reversed cells)
        # [lit]        the active place on the bar
        # [key]        the cell of a place's key on the bar
        # [cursor]     the place under the cursor while the tabs have the focus
        # [menu]       a place of the sub-menu
        # [menu_key]   its sign
        # [menu_lit]   the lit place of the sub-menu
        # [menu_focus] the lit place while the sub-menu has the focus
        # [hint]       the words of the hint bar
        # [hint_key]   its keys
        COLORS = {
          bar:        Canvas::CYAN,
          lit:        Canvas::PURPLE,
          key:        Canvas::YELLOW,
          cursor:     Canvas::WHITE,
          menu:       Canvas::LIGHT_GREY,
          menu_key:   Canvas::YELLOW,
          menu_lit:   Canvas::LIGHT_GREEN,
          menu_focus: Canvas::CYAN,
          hint:       Canvas::WHITE,
          hint_key:   Canvas::YELLOW
        }.freeze

        # [title]    the board's name at the left of the bar
        # [places]   the places of the bar (Place)
        # [menu]     the places of the sub-menu (Item)
        # [menu_tab] the tab (a Place's key) the sub-menu belongs to, or +nil+
        # [under]    the sections that light a place of the sub-menu other
        #            than their own (section => the place's key)
        # [hotkeys]  the letters that open a place from anywhere (a letter =>
        #            a key), the sub-menu's signs among them
        # [colors]   COLORS with the board's own
        # [gap]      the blank cells between two places of the bar
        attr_reader :title, :places, :menu, :menu_tab, :under, :hotkeys, :colors, :gap

        # The blank cells between two places of the bar by default.
        GAP = 3

        # A frame of +title+ and +places+ ([key, label] each, the first letter
        # the key's, or [key, label, index of the key's letter]), the
        # sub-menu +menu+ of the tab +menu_tab+ ([key, label, index of the
        # sign] each), +under+, +hotkeys+ (the sub-menu's signs are added),
        # +colors+ over COLORS and +gap+ blank cells between two places (a
        # narrower bar fits more of them in the 39 cells a C64 prints).
        def initialize(title:, places:, menu: [], menu_tab: nil, under: {}, hotkeys: {}, colors: {}, gap: GAP)
          @title    = title.to_s
          @gap      = gap
          @places   = lay_out_places(places).freeze
          @menu     = lay_out_menu(menu).freeze
          @menu_tab = menu_tab
          @under    = under.freeze
          signs     = @menu.to_h do |i|
            [i.letter, i.key] #: [String, Symbol]
          end
          @hotkeys  = hotkeys.merge(signs).freeze
          @colors   = COLORS.merge(colors).freeze
        end

        # Draws the menu bar: the title, each place with the cell of its key
        # in the key colour, +active+ (a Place's key) lit and +cursor+ (a
        # Place's key, while the tabs have the focus) in the cursor colour.
        def bar(canvas, active:, cursor: nil)
          canvas.text(Layout::BAR_ROW, 0, ' ' * Layout::WIDTH, @colors[:bar], rvs: true)
          canvas.text(Layout::BAR_ROW, 1, @title, @colors[:bar], rvs: true)
          @places.each { |place| draw_place(canvas, place, place_color(place.key, active, cursor)) }
        end

        # Draws the sub-menu: +lit+ (an Item's key) a reversed bar, in the
        # focus colour while the menu has the focus (+focused+).
        def menu_bar(canvas, lit:, focused:)
          @menu.each do |item|
            if item.key == lit
              canvas.text(Layout::MENU_ROW, item.col, item.label, @colors[focused ? :menu_focus : :menu_lit], rvs: true)
            else
              canvas.text(Layout::MENU_ROW, item.col, item.label, @colors[:menu])
              canvas.text(Layout::MENU_ROW, item.col + item.hotkey, item.sign, @colors[:menu_key])
            end
          end
        end

        # Draws +parts+ ([text, colour] each) on the row under the bar: the
        # line of a tab without a sub-menu.
        def line(canvas, parts) = Layout.runs(canvas, Layout::MENU_ROW, 1, parts)

        # Draws the hint bar: +parts+ of [text, key?], the keys and the words
        # in their colours.
        def hint(canvas, parts)
          Layout.runs(
            canvas,
            Layout::HINT_ROW,
            1,
            parts.map { |t, k| [t, k ? @colors[:hint_key] : @colors[:hint]] },
            limit: Layout::HINT_WIDTH
          )
        end

        # The Place of +key+, or +nil+.
        def place(key) = @places.find { |p| p.key == key }

        private

        def draw_place(canvas, place, color)
          canvas.text(Layout::BAR_ROW, place.col - 1, " #{place.label} ", color, rvs: true)
          canvas.text(Layout::BAR_ROW, place.col + place.hotkey, place.sign, @colors[:key], rvs: true)
        end

        def place_color(key, active, cursor)
          return @colors[:cursor] if key == cursor
          return @colors[:lit] if key == active

          @colors[:bar]
        end

        def lay_out_places(places)
          col = @title.length + 1 + @gap
          places.map do |spec|
            key, label, hotkey = spec
            place = Place.new(key, label, hotkey || 0, col)
            col += label.length + @gap
            place
          end
        end

        def lay_out_menu(menu)
          col = 0
          menu.map do |spec|
            key, label, hotkey = spec
            item = Item.new(key, label, hotkey || 0, col)
            col += label.length + 1
            item
          end
        end
      end
    end
  end
end
