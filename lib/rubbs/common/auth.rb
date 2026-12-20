# frozen_string_literal: true

require_relative 'auth/identity'
require_relative 'auth/names'
require_relative 'auth/password'
require_relative 'auth/guard'
require_relative 'auth/token'
require_relative 'auth/accounts'
require_relative 'auth/directory/sysop'
require_relative 'auth/directory'
require_relative 'auth/service'
require_relative 'auth/api'
require_relative 'auth/remote'
require_relative 'auth/login'
require_relative 'auth/conveniences'
require_relative 'auth/profile'
require_relative 'auth/logins'

module Rubbs
  module Common
    # Who is on the line, the same on every board of a network: accounts with
    # roles kept by one board, the Central (Rubbs::Common::Auth::Directory, served as
    # Rubbs::Common::Auth::Service by its Rubbs::Common::Central::Server),
    # asked by the others (Rubbs::Common::Auth::Remote), and a call handed on from one
    # board to another with its identity in a signed, single-use token
    # (Rubbs::Common::Auth::Token, sent as RUBBS_AUTH_KEY by a forwarding
    # Rubbs::Common::Line::Gateway). The secret every board shares is +RUBBS_AUTH_SECRET+.
    #
    # A board declares it in Rubbs.board:
    #
    #   central 'http://home-bbs:8090'                    # the accounts on the Central…
    #   auth login: :menu                                 # …asked through it
    #   auth(login: :call) { |board| board.directory }   # the Central itself
    #
    # and reads it with +identity+, +signed_in?+ and <tt>role?(:sysop)</tt> in
    # an Application, a Rubbs::Petscii::Face and a flow.
    module Auth
      # How a board logs its callers in: its +directory+ (a
      # Rubbs::Common::Auth::Directory or Remote), +login+ (+:call+: asked at the start
      # of a call, before the face; +:menu+: from a menu item; +:both+),
      # +guests+ (whether a caller without an account comes in at a +:call+
      # login) and +terminal_login+ (whether a name and password the caller's
      # terminal sends with telnet NEW-ENVIRON log them in, see Auth.from_line;
      # +false+ unless given).
      class Setup < Data.define(:directory, :login, :guests, :terminal_login) # rubocop:disable Style/DataInheritance
        # A Setup; +terminal_login+ is +false+ unless given.
        def initialize(directory:, login:, guests:, terminal_login: false) = super

        # Whether the call starts with a login.
        def at_call? = %i[call both].include?(login)

        # Whether the faces offer a login item.
        def in_menu? = %i[menu both].include?(login)
      end

      # The modes of Setup#login.
      LOGINS = %i[call menu both].freeze #: Array[login_mode]
      # The thread-local key of the board a request to the Central came from
      # (Rubbs::Common::Central::Server), the +asker+ of the events it causes.
      ASKER = :bbs_auth_asker

      # Logs an auth +event+ (a Symbol: +:login+, +:login_failed+, +:locked+,
      # +:register+, +:register_refused+, +:password+, +:grant+, +:revoke+,
      # +:handed_on+, +:token_refused+, +:terminal_login+, +:logout+) as one +auth+ line with
      # +event+, +asker+ (the board the caller is on: this one, or the one
      # that asked the API) and +facts+, for a log pipeline to count. Returns
      # +nil+.
      def self.event(event, level: :info, **facts)
        asker = Thread.current[ASKER] || Rubbs.config.log_tag
        Rubbs.log('auth', event.to_s, level: level, event: event.to_s, asker: asker.to_s, **facts)
      end

      # Runs the block with +board+ as the asker of the events it logs.
      def self.asked_by(board)
        before = Thread.current[ASKER]
        begin
          Thread.current[ASKER] = board
          yield
        ensure
          Thread.current[ASKER] = before
        end
      end

      # The Identity of the caller on +session+ when the call came: the one a
      # neighbouring board handed on in RUBBS_AUTH_KEY (Rubbs::Common::Line::Telnet::Forwarded,
      # checked by Token.verify for this board); else, on a board whose Setup
      # allows it (Setup#terminal_login), the account whose name and password the
      # caller's terminal sent (Rubbs::Common::Line::Telnet::Forwarded#login_offer);
      # else a guest. A key that is not good is logged and the caller is a
      # guest; a login that is not good leaves a guest too, and the session
      # a notice of why (Rubbs::Common::Line::Notices, titled +Login+).
      def self.from_line(session)
        key = session.respond_to?(:forwarded) ? session.forwarded['RUBBS_AUTH_KEY'] : nil #: String?
        return handed_on(key, session.via.to_s) if key

        offer = session.respond_to?(:login_offer) ? session.login_offer : nil
        setup = Rubbs.config.auth #: Setup?
        offer && setup&.terminal_login ? on_terminal(setup, session, offer[0], offer[1]) : Identity.guest
      end

      # The Identity of the account +name+ with +password+ in the directory of
      # +setup+, for the caller on +session+ (its +caller_key+ counts the wrong
      # passwords), its +source+ +:terminal+; a guest when it is not one, the words of Login::WORDS for
      # why then a notice of the session (when it keeps them, Rubbs::Common::Line::Notices).
      # Logs a +terminal_login+ event either way.
      def self.on_terminal(setup, session, name, password)
        result = setup.directory.log_in(name, password, caller_key: session.caller_key)
        if result.is_a?(Identity)
          event(:terminal_login, name: result.name)
          return result.with(source: :terminal)
        end
        event(:terminal_login, level: :warn, name: name.to_s[0, 40], result: result.to_s)
        session.notice(refused_words(result), title: 'Login') if session.respond_to?(:notice)
        Identity.guest
      end

      # What a caller whose terminal's login got +result+ (a refusal of
      # Directory#log_in) is told: why (Login::WORDS) and that they are a guest.
      def self.refused_words(result) = "#{Login::WORDS.fetch(result, Login::WORDS[:wrong])}\nYou are a guest now."

      # The Identity of the RUBBS_AUTH_KEY +key+ a call came with through the
      # board +via+, or a guest when it is not good (both logged).
      def self.handed_on(key, via)
        identity = Token.verify(key, aud: Rubbs.config.log_tag)
        event(:handed_on, name: identity.name, via: via)
        identity
      rescue Token::Invalid => e
        event(:token_refused, level: :warn, reason: e.class.name.split('::').last, via: via)
        Identity.guest
      end
    end
  end
end
