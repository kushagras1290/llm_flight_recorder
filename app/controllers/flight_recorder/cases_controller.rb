# frozen_string_literal: true

module FlightRecorder
  class CasesController < ApplicationController
    DEFAULT_FILENAME = "case"

    def create
      @call = Call.find_by!(uid: text_param(:uid))
      name = text_param(:name)
      test_case = CaseExporter.call(@call, name:, expected_output: text_param(:expected_output))
      send_data CaseExporter.to_yaml(test_case), type: "application/yaml",
                                                 filename: "#{name.parameterize.presence || DEFAULT_FILENAME}.yml"
    rescue ExportError, NonReplayableError => error
      @alert = error.message
      render "flight_recorder/calls/show", status: :unprocessable_content
    end
  end
end
