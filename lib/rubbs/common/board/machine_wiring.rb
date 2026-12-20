# frozen_string_literal: true

module Rubbs
  module Common
    module Board
      # How a Rubbs::Common::Board::BoardDefinition takes the calls of programs
      # (Rubbs::Common::Call::Machine) beside the people's, and its root flow.
      module MachineWiring
        # A handler for the programs that call with the protocol +name+
        # (Rubbs::Common::Call::Machine): the block is given the session and the
        # domain object, and the call ends when it returns.
        #
        #   machine('WJ1') { |session, board| WarpJunctionLine.new(session, board).run }
        def machine(name, &handler)
          raise ArgumentError, 'machine needs a block' unless handler

          machines[name.to_s] = handler
        end

        # The root flow: a program's call to its #machine handler, else the
        # terminal question with two faces, the one face's flow with one.
        def flow
          people = people_flow
          return people if machines.empty?

          Call::Machine.flow(machines, @board, people)
        end

        private

        def machines = @machines ||= {}

        # The goodbye step of the board's note, as a callable given the Flow
        # that gets it.
        def goodbye_step
          note    = @note
          options = @goodbye_options || {}
          unless note.respond_to?(:call)
            text = note #: String?
            return ->(flow) { flow.goodbye(text, **options) }
          end
          dynamic = note #: Object & BoardDefinition::_Note
          ->(flow) { flow.goodbye(**options, &dynamic.to_proc) }
        end

        def people_flow
          faces = {} #: Hash[Call::Terminal::face, Call::Flow]
          @faces.each { |name, face| faces[name] = face_flow(face, @goodbye && !@own_goodbye.include?(name)) }
          only = faces.first
          return Call::Terminal.only(only[0], only[1]) if only && faces.size == 1

          Call::Terminal.flow(title: @title, modern: faces.fetch(:modern), petscii: faces.fetch(:petscii), splash: @preset.splash)
        end
      end
    end
  end
end
