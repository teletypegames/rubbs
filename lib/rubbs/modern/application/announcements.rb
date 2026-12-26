# frozen_string_literal: true

module Rubbs
  module Modern
    class Application
      # What Rubbs::Common::Line::Session#announce tells the caller of a running Application
      # (the server's shutdown notice): it waits in a queue until the event
      # loop's next turn shows it in a message box.
      module Announcements
        # @type instance: Application

        # From here on what Rubbs::Common::Line::Session#announce tells the
        # caller waits in a queue until the loop's next turn shows it in a
        # message box. Builder#build calls it before the board opens its
        # first window, so nothing said meanwhile is written over the screen.
        def listen_announcements
          return if @announcements || !@session.respond_to?(:on_announce)

          queue = @announcements = Thread::Queue.new
          @session.on_announce(->(text) { queue << text })
        end

        # Leaves the line to itself again (Rubbs::Common::Line::Session#announce
        # writes a line of its own then). What still waits is dropped.
        def ignore_announcements
          @session.on_announce(nil) if @announcements
          @announcements = nil
        end

        private

        # Shows what waits in a message box each: the announcements, then the
        # notices the line keeps (Rubbs::Common::Line::Notices#take_notices).
        def show_announcements
          queue = @announcements
          Dialogs.message(self, queue.pop, title: 'Notice') until queue.nil? || queue.empty?
          return unless @session.respond_to?(:take_notices)

          @session.take_notices.each { |n| Dialogs.message(self, n.text, title: n.title) }
        end
      end
    end
  end
end
