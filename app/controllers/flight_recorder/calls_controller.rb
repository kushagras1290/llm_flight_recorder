# frozen_string_literal: true

module FlightRecorder
  class CallsController < ApplicationController
    def show
      @call = Call.find_by!(uid: text_param(:uid))
    end
  end
end
