# frozen_string_literal: true

module FlightRecorder
  class TracesController < ApplicationController
    def index
      @traces = TraceList.new(
        agent: text_param(:agent), model: text_param(:model), errors_only: text_param(:errors) == "1",
        from: text_param(:from), to: text_param(:to), cursor: text_param(:before)
      )
    end

    def show
      @timeline = Timeline.new(text_param(:trace_uid), offset: text_param(:offset).to_i)
      raise ActiveRecord::RecordNotFound if @timeline.entries.empty?

      # Rails would read the end of an ID like "import.json" as a format.
      render formats: :html
    end
  end
end
