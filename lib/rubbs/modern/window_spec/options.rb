# frozen_string_literal: true

module Rubbs
  module Modern
    class WindowSpec
      # How a WindowSpec turns its attributes into the options of its window
      # class: each value resolved and each callback wrapped to run in the
      # Rubbs::Modern::WindowContext.
      module Options
        private

        def options(context)
          send(:"#{@type}_options", context).merge(
            title:  resolve(:title, context).to_s,
            width:  measure(:width, context, context.app.cols),
            height: measure(:height, context, context.app.rows)
          ).compact
        end

        def info_options(context)
          {
            body:    Array(resolve(:body, context)),
            scroll:  resolve(:scroll, context),
            padding: resolve(:padding, context),
            buttons: @buttons&.map { |b| button_descriptor(b, context) }
          }
        end

        def form_options(context)
          {
            fields:       resolve_fields(context),
            hint:         resolve(:hint, context),
            submit_label: resolve(:submit_label, context),
            cancel_label: resolve(:cancel_label, context),
            on_submit:    submit_callback(context),
            on_cancel:    (->(_form) { run_in(context, @attrs[:on_cancel]) } if @attrs[:on_cancel])
          }
        end

        def master_detail_options(context)
          {
            items:         Array(resolve(:items, context)),
            item_label:    label_callback(context),
            render_detail: detail_callback(context),
            list_width:    resolved_list_width(context),
            actions:       @actions.empty? ? nil : @actions.map { |a| action_descriptor(a, context) },
            empty_message: resolve(:empty, context),
            close_button:  resolve(:close_button, context),
            close_label:   resolve(:close_label, context),
            **item_callbacks(context)
          } #: master_detail_options
        end

        def item_callbacks(context)
          meta, pick = @attrs.values_at(:meta, :on_pick)
          {
            bottom_meta: (meta_callback(meta, context) if meta),
            on_activate: (->(item, _window) { run_in(context, pick, item) } if pick)
          }
        end

        def meta_callback(meta, context)
          meta.is_a?(Proc) ? ->(item) { run_in(context, meta, item).to_s } : ->(_item) { meta.to_s }
        end

        def stream_options(context)
          {
            initial_lines: Array(resolve(:lines, context)),
            placeholder:   resolve(:placeholder, context),
            buffer_size:   resolve(:buffer_size, context),
            on_submit:     stream_submit(context),
            on_poll:       (->(_app) { run_in(context, @attrs[:on_poll]) } if @attrs[:on_poll]),
            close_button:  resolve(:close_button, context),
            close_label:   resolve(:close_label, context)
          }
        end

        def stream_submit(context)
          submit = @attrs[:on_submit]
          return nil unless submit

          lambda do |text, _app|
            context.kept = false
            run_in(context, submit, text)
            context.kept ? :keep : nil
          end
        end

        def label_callback(context)
          label = @attrs[:label]
          case label
          when nil
            :to_s.to_proc #: ^(item) -> String
          when Symbol then ->(item) { item.public_send(label).to_s }
          else ->(item) { run_in(context, label, item).to_s }
          end
        end

        def detail_callback(context)
          detail = @attrs[:detail]
          return ->(_item, _width) { [] } unless detail

          lambda do |item, width|
            lines = Array(run_in(context, detail, item, width)) #: Array[untyped]
            lines.flat_map { |line| fit(line.to_s, width) }
          end
        end

        def fit(line, width)
          line.empty? ? [''] : FrameBuffer.wrap_ansi(line, width)
        end

        def resolved_list_width(context)
          value = resolve(:list_width, context) #: Integer | Rational | nil
          value.is_a?(Rational) ? (context.app.cols * value).to_i : value
        end

        def action_descriptor(action, context)
          run = action[:run]
          action.except(:run).merge(on_click: lambda do |window|
            item = window.list_widget.selected_item
            run_in(context, run, item) if run && (item || run.arity.zero?)
            :keep
          end) #: Windows::ButtonBar::descriptor
        end

        def button_descriptor(button, context)
          run = button[:run]
          button.except(:run).merge(on_click: lambda do |_window|
            context.kept = false
            run_in(context, run) if run
            context.kept ? :keep : nil
          end) #: Windows::ButtonBar::descriptor
        end

        def submit_callback(context)
          submit = @attrs[:on_submit]
          return nil unless submit

          lambda do |values, form|
            context.kept = false
            result = run_in(context, submit, values)
            if result.is_a?(Symbol) && @errors.key?(result)
              refuse(form, @errors[result])
            else
              context.kept ? :keep : :close
            end
          rescue Refused => e
            refuse(form, e.message)
          end
        end

        def refuse(form, message)
          form.error(message)
          :keep
        end

        def resolve_fields(context)
          prefilled = {} #: Hash[Symbol, untyped]
          prefilled = Hash(resolve(:prefill, context)).transform_keys(&:to_sym) if @attrs[:prefill]
          @fields.map do |field|
            value = field[:value]
            value = run_in(context, value) if value.is_a?(Proc)
            value = prefilled[field[:key]] if value.nil? && prefilled.key?(field[:key])
            resolved = field.merge(value: value) #: Windows::Form::field
            resolved
          end
        end
      end
    end
  end
end
