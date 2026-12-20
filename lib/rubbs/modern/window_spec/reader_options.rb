# frozen_string_literal: true

module Rubbs
  module Modern
    class WindowSpec
      # The options of a +:reader+ window (Rubbs::Modern::Windows::Reader): its lines,
      # its where-line, its buttons and its own keys, each run in the
      # Rubbs::Modern::WindowContext.
      module ReaderOptions
        private

        def reader_options(context)
          {
            lines:     reader_lines(context),
            max_width: resolve(:max_width, context),
            where:     (->(view) { run_in(context, @attrs[:where], view).to_s } if @attrs[:where]),
            actions:   @actions.map { |a| reader_action(a, context) },
            on_key:    reader_keys(context)
          }
        end

        def reader_keys(context)
          keys = @attrs[:on_key] || {}
          keys.transform_values { |run| ->(reader, key) { run_in(context, run, reader, key) } }
        end

        def reader_lines(context)
          value = @attrs[:lines]
          value.is_a?(Proc) ? ->(width) { Array(run_in(context, value, width)) } : Array(value)
        end

        def reader_action(action, context)
          run = action[:run]
          action.except(:run).merge(on_click: lambda do |window|
            run_in(context, run, window) if run
            :keep
          end) #: Windows::ButtonBar::descriptor
        end
      end
    end
  end
end
