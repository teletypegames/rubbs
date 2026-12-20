# frozen_string_literal: true

require 'securerandom'

module Rubbs
  module Common
    module Line
      # One caller's telnet connection. The server creates one per accepted
      # socket and calls #run in the connection's thread. The line I/O
      # (+readkey+, +readline+, +write+ and the rest) comes from Rubbs::Common::Line::Telnet.
      class Session
        include Telnet
        include Notices
        include Activities
        include Goto

        # [session_id] a random 16-character hex id for this session
        # [term_cols]  the caller's terminal width in columns (set by
        #              <tt>Telnet#negotiate</tt> and the client's NAWS reports)
        # [term_rows]  the caller's terminal height in rows
        attr_reader :session_id, :term_cols, :term_rows
        # The idle limit in seconds for this session (+nil+: no limit), copied
        # from Rubbs.config.idle_seconds when the session starts. The Application
        # loop reads it, so a board can give one caller more
        # time (a sysop) or less; see #idle_seconds=.
        attr_reader :idle_seconds
        # When the call came in (a Time).
        attr_reader :started_at

        # Wraps +client+, the accepted socket (any IO with +read+, +write+ and
        # +close+), and notes its address (Telnet::Forwarded#peer_ip) while the
        # line is open.
        def initialize(client)
          @client       = client
          @session_id   = SecureRandom.hex(8)
          @idle_seconds = Rubbs.config.idle_seconds
          @started_at   = Time.now
          peer_ip
        end

        # Sets this session's idle limit to +seconds+ (+nil+: no limit) and the
        # socket's read/write timeout with it (Rubbs::Common::Line::Server::DEFAULT_TIMEOUT when
        # +nil+), so a silent line is dropped after the same time at a prompt or
        # inside a door.
        def idle_seconds=(seconds)
          @idle_seconds = seconds
          @client.timeout = seconds || Server::DEFAULT_TIMEOUT if @client.respond_to?(:timeout=)
        end

        # Ends the call from any thread (a sysop hanging a caller up): the line
        # is closed, so the caller's thread stops at its next read or write,
        # inside a gateway too, and the call ends as dropped. Returns +nil+.
        def hang_up
          @client.close
          nil
        rescue StandardError
          nil
        end

        # Tells the caller +text+ now, from any thread (the server's shutdown
        # notice): through the handler of #on_announce when the screen has one
        # (a windowed Rubbs::Modern::Application shows a message box), else as a line of
        # its own on the terminal. Returns +nil+; a line that is gone is no
        # error.
        def announce(text)
          handler = @announcer
          handler ? handler.call(text) : write("#{Modern::Ansi::CRLF}*** #{text} ***#{Modern::Ansi::CRLF}")
          nil
        rescue StandardError
          nil
        end

        # Makes +handler+ (a callable given the text, or +nil+ to stop) show
        # what #announce tells the caller while the screen it belongs to runs.
        def on_announce(handler) = (@announcer = handler)

        # Who the caller is (a Rubbs::Common::Auth::Identity): the one a neighbouring
        # board handed on with the call (Rubbs::Common::Auth.from_line), until a login or
        # a logout sets another; a guest otherwise.
        def identity = @identity ||= Auth.from_line(self)

        # Sets who the caller is (a Rubbs::Common::Auth::Identity); once the
        # call has its face, a signed-in one starts the +call+ event of the
        # badges (Rubbs::Common::Badges.called) and the sign-in blocks
        # (Rubbs::Common::Auth::Logins).
        def identity=(identity)
          @identity = identity
          return unless @face

          Badges.called(self)
          Auth::Logins.signed_in(self)
        end

        # The account Rubbs::Common::Auth::Logins last ran its blocks for on
        # this call (its id), or +nil+.
        attr_accessor :login_seen

        # The face the call got, +:modern+ or +:petscii+ (set by
        # Rubbs::Common::Call::Terminal.pick, or by the board for its only face); +nil+ while
        # the caller has not got past the terminal question.
        attr_reader :face

        # Sets the face of the call; a caller signed in already (a call handed
        # on by another board) starts the +call+ event of the badges and the
        # sign-in blocks (Rubbs::Common::Auth::Logins) here.
        def face=(face)
          @face = face
          Badges.called(self)
          Auth::Logins.signed_in(self)
        end

        # Tells the badges (Rubbs::Common::Badges.report) that the caller did
        # +name+, with +fields+ (the ones the board's Rubbs.badges declares):
        # nothing happens for a guest, or when no badge counts it. Returns
        # the queued entry, +nil+ when nothing went.
        #
        #   session.achieve :read, kind: 'rfc', ref: '1149'
        def achieve(name, **fields) = Badges.report(self, name, fields)

        # The handler #announce tells through now, or +nil+ (#on_announce).
        attr_reader :announcer

        # The name of the signed-in caller, or +nil+ for a guest. Unlike
        # #identity it does not look at the line: a call whose identity was never
        # asked for is a guest's.
        def caller_name
          known = @identity
          known.name if known&.signed_in?
        end

        # Where the call came from: +"telnet"+ for a line from the internet,
        # the name of the board or proxy that forwarded it (its +BBS_VIA+, such
        # as +"bbs-web"+ or +"ttg-gate-bbs"+), or +"local"+ for a private or
        # loopback line that forwarded nothing (a health check, Uptime Kuma, a
        # door without +forward+). A line without an address is +"local"+ too.
        def call_via
          forwarded_via = forwarded['BBS_VIA'].to_s
          return forwarded_via unless forwarded_via.empty?

          Address.public?(peer_ip) ? 'telnet' : 'local'
        end

        # The key the caller is known by for rate limits: their address, or the
        # line when it is local (Rubbs::Common::Line::RateLimit.caller_key).
        def caller_key = @caller_key ||= RateLimit.caller_key(self)

        # Lends the line to the block (a gateway to another board, a file
        # transfer): mouse reporting off and the screen cleared on a modern
        # terminal, and afterwards the mouse back as it was. Returns the block's
        # value.
        def hand_over
          # @type var mouse: bool?
          mouse = mouse_on?
          disable_mouse
          write("#{Modern::Ansi::RESET}#{Modern::Ansi::CLEAR}") unless petscii?
          yield self
        ensure
          enable_mouse if mouse
        end

        # Negotiates the telnet options, turns on mouse reporting when
        # Rubbs.config.mouse and Rubbs.config.mouse_on_connect are both set, and runs
        # Rubbs.config.flow for the caller in a Rubbs::Common::Call::FlowRunner, whose context
        # starts with +:started_at+ (when the call came in). Turns the mouse
        # off and closes the socket when the flow ends or raises. Raises
        # RuntimeError when Rubbs.config.flow is not set.
        def run
          negotiate
          enable_mouse if Rubbs.config.mouse && Rubbs.config.mouse_on_connect
          flow = Rubbs.config.flow or raise 'Rubbs.config.flow is not set'
          Call::FlowRunner.new(self, @session_id, flow, context: { started_at: Time.now }).run
        ensure
          Badges.hung_up(self) rescue nil
          disable_mouse rescue nil
          @client.close rescue nil
        end
      end
    end
  end
end
