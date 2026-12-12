# frozen_string_literal: true

require 'test_helper'
require 'rubbs/test'

# The C64 face of the kit: the chrome as configured, the focus going from
# the content to the sub-menu and the tabs, hotkeys, back.
class KitPetsciiTest < Minitest::Test
  Kit = Rubbs::Petscii::Kit
  Canvas = Rubbs::Petscii::Canvas

  # A board of two tabs; the second has a sub-menu.
  class Board < Kit::Frame
    def section_view(key)
      @views ||= {}
      @views[key] ||= case key
                      when :news then Kit::TextView.new('NEWS', ['Today'], color: Canvas::YELLOW, section: :news)
                      when :files, :top then files(key)
                      when :help then Kit::TextView.new('HELP', ['Keys'], color: Canvas::WHITE, section: :help)
                      end
    end

    def action?(key) = key == :me

    def action(key) = (@acted ||= []) << key

    attr_reader :acted

    def top_line(canvas) = chrome.line(canvas, [['3 news', Canvas::WHITE]])

    private

    def files(key)
      entries = %w[a b].map { |n| Kit::MenuView::Entry.new(name: n, count: 1, about: [n], action: -> {}) }
      Kit::MenuView.new(entries, title: key.to_s.upcase, color: Canvas::ORANGE, section: key)
    end
  end

  def chrome
    Kit::Chrome.new(
      title:    'BOARD',
      places:   [[:news, 'NEWS'], [:files, 'FILES'], [:me, 'ME']],
      menu:     [[:files, 'All'], [:top, 'Top']],
      menu_tab: :files,
      hotkeys:  { 'h' => :help, 'q' => :quit }
    )
  end

  def board(keys = []) = Board.new(@line = Rubbs::Test::Session.new(keys: keys, petscii: true), chrome: chrome)

  def shown = Canvas.new.feed(@line.take)

  def test_the_chrome_lays_out_the_places_and_the_menu
    c = chrome
    assert_equal [9, 16, 24], c.places.map(&:col)
    assert_equal [0, 4], c.menu.map(&:col)
    assert_equal({ 'h' => :help, 'q' => :quit, 'a' => :files, 't' => :top }, c.hotkeys)
    assert_equal Kit::Chrome::COLORS[:lit], Kit::Chrome.new(title: '', places: []).colors[:lit]
  end

  def test_a_narrower_bar_and_a_place_lit_by_another_letter
    c = Kit::Chrome.new(title: 'TTG', places: [[:own, 'OWN'], [:global, 'GLOBAL'], [:trophy, 'TROPHY', 3]], gap: 2)
    assert_equal [6, 11, 19], c.places.map(&:col)
    assert_equal 'p', c.place(:trophy).letter
    canvas = Canvas.new(charset: :lower)
    c.bar(canvas, active: :own)
    assert_equal ' TTG  OWN  GLOBAL  TROPHY', canvas.to_s.lines.first.rstrip
    assert_equal Kit::Chrome::COLORS[:key], canvas.cell(0, 22).color
    assert_equal Kit::Chrome::COLORS[:bar], canvas.cell(0, 19).color
  end

  def test_a_notice_of_the_line_pops_up_over_the_first_screen
    b = board([' '])
    @line.notice('Wrong name or password. You are a guest now.', title: 'Login')
    b.start
    screens = @line.writes.each_with_object([Canvas.new]) { |w, all| all << all.last.dup.feed(w) }
    assert(screens.any? { |c| c.to_s.include?('LOGIN') && c.to_s.include?('Wrong name or password.') })
    refute_includes screens.last.to_s, 'LOGIN'
  end

  def test_the_tabs_switch_with_the_cursor
    b = board
    b.start
    screen = shown
    assert_includes screen.to_s.lines[0], 'BOARD'
    assert_includes screen.to_s.lines[1], '3 news'
    b.press(:up)
    assert_equal :bar, b.focus
    b.press(:right)
    assert_equal %i[files bar], [b.tab, b.focus]
    b.press(:right)
    assert_equal :files, b.tab
    b.press(:enter)
    assert_equal [:me], b.acted
    b.press(:left)
    b.press(:down)
    assert_equal %i[files main], [b.tab, b.focus]
  end

  def test_the_sub_menu_and_the_hotkeys
    b = board
    b.start
    b.press('a')
    assert_equal :files, b.tab
    b.press(:up)
    assert_equal :menu, b.focus
    b.press(:right)
    b.press(:enter)
    assert_equal 'TOP', b.view.title
    b.press(:up)
    b.press(:up)
    assert_equal :bar, b.focus
    b.press(:down)
    b.press('h')
    assert_equal :files, b.tab
    assert_match(/\A HELP /, Canvas.new.feed(@line.take).to_s.lines[3])
  end

  def test_back_goes_home_then_ends
    b = board(['a', :escape, :escape])
    assert_nil b.run
    assert_equal :news, b.tab
  end
end

# The QR code of the kit's Layout drawn on a Canvas.
class KitLayoutQRTest < Minitest::Test
  Layout = Rubbs::Petscii::Kit::Layout
  Canvas = Rubbs::Petscii::Canvas
  URL = 'https://teletypegames.org/catalog/warp-junction'

  def test_draws_the_cells_of_the_code
    canvas = Canvas.new(charset: :lower)
    size = Layout.qr(canvas, 4, 1, URL, rows: 20, cols: 20)
    cells = Rubbs::Common::Text::QR.quadrants(URL, rows: 20, cols: 20)
    assert_equal [cells.size, cells.first.size], size
    ch, reversed = cells[0][0]
    assert_equal Canvas.code(ch, :lower).first, canvas.cell(4, 1).code
    assert_equal reversed ^ Canvas.code(ch, :lower).last, canvas.cell(4, 1).rvs
  end

  def test_narrows_the_quiet_zone_before_giving_up
    canvas = Canvas.new(charset: :lower)
    long = "#{URL}/#{'x' * 50}"
    assert_raises(Rubbs::Common::Text::QR::TooLong) { Rubbs::Common::Text::QR.quadrants(long, rows: 20, cols: 20) }
    assert_equal [20, 20], Layout.qr(canvas, 3, 0, long, rows: 20, cols: 20)
  end

  def test_nothing_when_too_long
    canvas = Canvas.new(charset: :lower)
    assert_nil Layout.qr(canvas, 3, 0, 'x' * 300, rows: 20, cols: 20)
    assert_equal canvas.to_s, Canvas.new(charset: :lower).to_s
  end
end
