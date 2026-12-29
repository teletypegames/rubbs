# frozen_string_literal: true

require 'test_helper'

# Downloads to terminals that are no telnet clients (the UltimateTerm of a C64
# Ultimate), to telnet clients, and to the TTG Gate 64, straight and through a
# gateway.
class PlainDownloadTest < Minitest::Test
  Telnet = Rubbs::Common::Line::Telnet
  Xmodem = Rubbs::Common::Files::Xmodem
  DATA   = ("\xFF".b * 60) + (0..255).to_a.pack('C*') + "\xFF\xFF\x00\xFB".b

  # A terminal on a line that starts an XMODEM download with +start+ and reads
  # each block as many bytes as it is long, +doubled+ 0xFF bytes taken as one.
  class Terminal
    attr_reader :file, :rest

    def initialize(line, start:, doubled:)
      @line    = line
      @start   = start
      @doubled = doubled
      @file    = +''.b
    end

    def download
      commands = @line.read(Xmodem::BINARY_ON.bytesize)
      raise "no BINARY offer: #{commands.inspect}" unless commands == Xmodem::BINARY_ON

      @line.write(@start.chr)
      block while @line.wait_readable(5) && (@head = @line.read(1).ord) != Xmodem::EOT
      @line.write(Xmodem::ACK.chr)
      @rest = +''.b
      @rest << @line.readpartial(100) while @line.wait_readable(1)
      self
    end

    private

    def block
      crc     = @start == Xmodem::CRC_START
      size    = @head == Xmodem::STX ? Xmodem::BLOCK_1K : Xmodem::BLOCK
      number  = byte
      byte
      chunk   = Array.new(size) { byte }.pack('C*')
      check   = Array.new(crc ? 2 : 1) { byte }.pack('C*')
      good    = Xmodem.frame(number, chunk, crc: crc).end_with?(check)
      raise 'a bad block' unless good

      @file << chunk
      @line.write(Xmodem::ACK.chr)
    end

    def byte
      raise 'a short block' unless @line.wait_readable(2)

      value = @line.read(1).ord
      @line.read(1) if @doubled && value == Telnet::IAC
      value
    end
  end

  def setup
    @session = FakeSession.new
    @caller  = @session.fake_line.caller
  end

  def teardown = @session.fake_line.close

  def straight(**terminal)
    sender = Thread.new { Xmodem.send_file(@session, DATA, one_k: true) }
    done   = Terminal.new(@caller, **terminal).download
    [sender.value, done]
  end

  # The board on the far side of a gateway sends; the caller is on the near one.
  def crossing(**terminal)
    near, far = UNIXSocket.pair
    board = Rubbs::Common::Line::Session.new(far)
    link  = Thread.new { Rubbs::Common::Line::Gateway::Link.new(@session, near, terminal: 'ANSI').run }
    board.write_raw([Telnet::IAC, Telnet::WILL, Telnet::SGA_OPT].pack('C*'))
    sender = Thread.new { Xmodem.send_file(board, DATA, one_k: true) }
    done   = Terminal.new(@caller, **terminal).download
    result = sender.value
    yield board if block_given?
    [result, done]
  ensure
    far.close
    link.join(2)
    near.close
  end

  def assert_downloaded(result, terminal, rest:)
    assert_equal :ok, result
    assert_equal DATA, terminal.file[0, DATA.bytesize]
    assert_equal rest, terminal.rest
  end

  ULTIMATE_TERM = { start: Xmodem::NAK, doubled: false }.freeze
  GATE64        = { start: Xmodem::CRC_START, doubled: true }.freeze
  TELNET        = { start: Xmodem::NAK, doubled: true }.freeze

  def test_a_terminal_without_telnet_gets_the_bytes_plain
    assert_downloaded(*straight(**ULTIMATE_TERM), rest: '')
  end

  def test_a_terminal_that_starts_with_a_crc_gets_them_doubled
    assert_downloaded(*straight(**GATE64), rest: Xmodem::BINARY_OFF)
  end

  def test_a_telnet_client_gets_them_doubled
    @caller.write([Telnet::IAC, Telnet::DO, Telnet::SGA_OPT].pack('C*'))
    assert_downloaded(*straight(**TELNET), rest: Xmodem::BINARY_OFF)
    assert_predicate @session, :telnet_client?
  end

  def test_through_a_gateway_without_telnet
    result, terminal = crossing(**ULTIMATE_TERM) do |board|
      board.write_raw("back\xFF\xFF".b)
      assert @caller.wait_readable(2)
      assert_equal "back\xFF\xFF".b, @caller.readpartial(100)
    end
    assert_downloaded(result, terminal, rest: '')
  end

  def test_through_a_gateway_with_a_crc
    assert_downloaded(*crossing(**GATE64), rest: Xmodem::BINARY_OFF)
  end

  def test_through_a_gateway_with_telnet
    @caller.write([Telnet::IAC, Telnet::DO, Telnet::BINARY_OPT].pack('C*'))
    assert_downloaded(*crossing(**TELNET), rest: Xmodem::BINARY_OFF)
  end

  def test_a_second_download_is_looked_at_again
    download = Rubbs::Common::Line::Gateway::Download.new(telnet: false)
    download.switch(Telnet::WILL)
    assert_predicate download, :announced?
    download.heard('x')
    refute_predicate download, :plain?
    download.heard(Xmodem::NAK.chr)
    assert_predicate download, :plain?
    download.switch(Telnet::WONT)
    refute_predicate download, :announced?
    download.switch(Telnet::DONT)
    refute_predicate download, :announced?
    download.switch(Telnet::WILL)
    assert_predicate download, :announced?
    download.heard('C')
    refute_predicate download, :plain?
    download.switch(Telnet::WONT)
    assert_predicate download, :announced?
  end
end
