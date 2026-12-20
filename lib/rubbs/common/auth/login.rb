# frozen_string_literal: true

module Rubbs
  module Common
    module Auth
      # A login on a line, asked with two callables so any screen can show it:
      # +ask+ (a label and <tt>mask:</tt>, returning the answer or +nil+ when
      # the caller gave none) and +tell+ (a line for the caller). A flow, a
      # Rubbs::Petscii::Face and a board's own screens use it alike.
      #
      #   login = Rubbs::Common::Auth::Login.new(setup, session, ask: ->(label, mask: nil) { … }, tell: ->(text) { … })
      #   login.run        # => the Identity now on the session, or nil
      class Login
        # Passwords asked for one name in one go.
        TRIES = 3
        # What the caller is told for each answer of the directory.
        WORDS = {
          wrong:       'Wrong name or password.',
          locked:      'Too many wrong passwords. Try again later.',
          banned:      'This account is closed.',
          busy:        'The board is busy. Try again in a moment.',
          unavailable: 'Logging in is not possible right now. Try again later.'
        }.freeze #: words

        # A login with +setup+ (a Setup) for the caller on +session+.
        def initialize(setup, session, ask:, tell:)
          @setup   = setup
          @session = session
          @ask     = ask
          @tell    = tell
        end

        # Asks a name (or takes +name+) and its password, up to TRIES times.
        # On success the Identity is the session's and is returned; else +nil+.
        def run(name = nil)
          name ||= @ask.call('name')
          return nil if name.nil? || name.strip.empty?

          TRIES.times do
            result = attempt(name.strip) or return nil
            return @session.identity = result if result.is_a?(Identity)

            @tell.call(WORDS.fetch(result, WORDS[:wrong]))
            return nil unless result == :wrong
          end
          nil
        end

        # The login at the start of a call (Setup#at_call?): a name, then for an
        # account its password; with +guests+ an empty name or one without an
        # account comes in as a guest (named, if a name was given). When the
        # directory cannot say whether the name has an account (a Remote whose
        # home is away), the caller is told and may come in only as a guest
        # without that name. Returns +:ok+ (signed in, or a guest let in) or
        # +:halt+ (the call ends).
        def at_call
          return :ok if @session.identity.signed_in?

          name = @ask.call(@setup.guests ? 'name (Return: guest)' : 'name').to_s.strip
          return guest(nil) if name.empty?

          state = @setup.directory.account_state(name)
          return unavailable if state == :unavailable
          return guest(name) unless state == :known

          run(name) ? :ok : :halt
        end

        private

        def attempt(name)
          password = @ask.call('password', mask: '*') or return nil
          @setup.directory.log_in(name, password, caller_key: @session.caller_key)
        end

        def unavailable
          @tell.call(WORDS[:unavailable])
          guest(nil)
        end

        def guest(name)
          return :halt unless @setup.guests

          @session.identity = Identity.guest(Names.clean(name.to_s))
          :ok
        end
      end
    end
  end
end
