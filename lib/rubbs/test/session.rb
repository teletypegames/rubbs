# frozen_string_literal: true

module Rubbs
  module Test
    # A caller's line without a socket: the keys it will press go in, what
    # the board writes is kept. It answers what a page, a screen or a flow
    # asks of a Rubbs::Common::Line::Session.
    #
    #   session = Rubbs::Test::Session.new(keys: [:down, :enter, 'q'])
    #   Rubbs::Common::Screens::Pages.new(session).run(Home.new)
    #   assert_includes session.output, 'Global Discovery'
    #
    #   c64 = Rubbs::Test::Session.new(petscii: true)
    #   c64.keys << ' '           # a key for later
    #   c64.take                  # the bytes written since the last take
    class Session
      include Common::Line::Notices
      include Common::Line::Activities
      include Common::Line::Goto

      # The keys still to come, first first: Strings and Symbols as
      # Rubbs::Common::Line::Telnet#readkey returns them (+:idle+ too). Push more any time.
      attr_reader :keys
      # Every write and raw write so far, each a binary String, in order.
      attr_reader :writes
      # The terminal's width and height (40×25 on a PETSCII line).
      attr_accessor :term_cols, :term_rows
      # The idle limit in seconds, +nil+ for none (see Rubbs::Common::Line::Session).
      attr_accessor :idle_seconds
      # The session id, 'test' unless given.
      attr_reader :session_id
      # Who the caller is (a Rubbs::Common::Auth::Identity); a guest unless given,
      # changed by a login or a logout.
      attr_accessor :identity
      # The face the call got (+:modern+ or +:petscii+, see
      # Rubbs::Common::Line::Session#face), +nil+ until one is set.
      attr_accessor :face

      # The account Rubbs::Common::Auth::Logins last ran its blocks for (its id), or +nil+.
      attr_accessor :login_seen
      # The variables a neighbouring board forwarded (see
      # Rubbs::Common::Line::Telnet::Forwarded#forwarded), a Hash; empty unless given.
      attr_reader :forwarded
      # The name and password the caller's terminal sent to log in with (see
      # Rubbs::Common::Line::Telnet::Forwarded#login_offer), an Array of two, or +nil+.
      attr_reader :login_offer

      # A line with +keys+ to press.
      #
      # [petscii] whether the line is a C64 in PETSCII mode
      # [cols]    the terminal width (ignored on a PETSCII line)
      # [rows]    the terminal height (ignored on a PETSCII line)
      # [identity]  who the caller is (a Rubbs::Common::Auth::Identity)
      # [forwarded] the forwarded variables (BBS_VIA, RUBBS_AUTH_KEY …)
      # [login_offer] the name and password the terminal logs in with, <tt>[name, password]</tt>
      def initialize(
        keys: [],
        petscii: false,
        cols: 80,
        rows: 24,
        session_id: 'test',
        identity: nil,
        forwarded: {},
        login_offer: nil
      )
        @keys       = keys.dup
        @petscii    = petscii
        @term_cols  = petscii ? Petscii::COLS : cols
        @term_rows  = petscii ? Petscii::ROWS : rows
        @session_id = session_id
        @writes     = []
        @taken      = 0
        @idle_seconds = nil
        @forwarded    = forwarded
        @login_offer  = login_offer
        @identity     = identity || Common::Auth::Identity.guest
      end

      # The board the call came through (BBS_VIA), or +nil+.
      def via = @forwarded['BBS_VIA']

      # The face forwarded with the call (BBS_FACE), +:modern+ or +:petscii+;
      # +nil+ when none was (see Rubbs::Common::Line::Telnet::Forwarded#forwarded_face).
      def forwarded_face
        case @forwarded['BBS_FACE']
        when 'modern' then :modern
        when 'petscii' then :petscii
        end
      end

      # The caller's address (BBS_CLIENT_IP), or +nil+.
      def caller_ip = @forwarded['BBS_CLIENT_IP']

      # The terminal's answers to the negotiation came at once (see
      # Rubbs::Common::Line::Telnet#settle): its size is #term_cols × #term_rows.
      # Returns +self+.
      def settle(**) = self

      # Whether the line is in PETSCII mode.
      def petscii? = @petscii

      # Switches the line to PETSCII mode, 40×25.
      def petscii!
        @petscii   = true
        @term_cols = Petscii::COLS
        @term_rows = Petscii::ROWS
      end

      # Keeps +text+ as written. Returns +nil+.
      def write(text)
        @writes << text.to_s.b
        nil
      end

      # Keeps +bytes+ as written raw. Returns +nil+.
      def write_raw(bytes) = write(bytes)

      # The next key of #keys; +nil+ (the caller hung up) when there is
      # none left. A +timeout:+ is taken and ignored. A callable among the
      # keys is called with the session when its turn comes (something
      # that happens while the caller waits: <tt>->(line) { line.announce('…') }</tt>)
      # and the key after it is read.
      def readkey(**)
        key = @keys.shift
        while key.respond_to?(:call)
          action = key #: Object & _Happening
          key    = @keys.shift
          action.call(self)
        end
        key
      end

      # Tells the caller +text+ as Rubbs::Common::Line::Session#announce does: through the
      # handler of #on_announce, else as a line. Returns +nil+.
      def announce(text)
        announcer = @announcer
        announcer ? announcer.call(text) : write("\r\n*** #{text} ***\r\n")
        nil
      end

      # The handler of #announce (see Rubbs::Common::Line::Session#on_announce).
      def on_announce(handler) = (@announcer = handler)

      # The handler #announce tells through now, or +nil+.
      attr_reader :announcer

      # The events #achieve was told, [name, fields] pairs.
      def achieved = @achieved ||= []

      # Notes the event +name+ with +fields+ (#achieved) and sends it as
      # Rubbs::Common::Line::Session#achieve does. Returns the queued entry,
      # +nil+ when nothing went.
      def achieve(name, **fields)
        achieved << [name, fields]
        Common::Badges.report(self, name, fields)
      end

      # Everything written so far as text, one UTF-8 String (for
      # <tt>assert_includes</tt>); #raw has the bytes.
      def output = raw.force_encoding(Encoding::UTF_8)

      # Everything written so far, one binary String.
      def raw = @writes.join.b

      # The last write, +nil+ before the first.
      def last = @writes.last

      # Everything written since the last #take (or the start), one binary
      # String.
      def take
        bytes = @writes.drop(@taken).join.b
        @taken = @writes.size
        bytes
      end

      # No socket: a gateway cannot hand this line on.
      def line = nil

      # Turns mouse reporting on (only remembered).
      def enable_mouse = (@mouse = true)

      # Turns mouse reporting off (only remembered).
      def disable_mouse = (@mouse = false)

      # Whether mouse reporting is on.
      def mouse_on? = @mouse == true

      # The key of the line for rate limits: <tt>line:<session_id></tt>.
      def caller_key = "line:#{@session_id}"

      # Runs the block with the line (see Rubbs::Common::Line::Session#hand_over).
      def hand_over = yield(self)

      # The next line typed: the keys up to an +:enter+ joined, or +nil+
      # (a hang-up) when the keys run out first.
      def readline(**)
        typed = +''
        while (key = @keys.shift)
          return typed if key == :enter

          typed << key if key.is_a?(String)
        end
        nil
      end
    end
  end
end
