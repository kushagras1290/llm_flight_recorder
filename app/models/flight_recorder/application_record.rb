# frozen_string_literal: true

module FlightRecorder
  class ApplicationRecord < ActiveRecord::Base
    self.abstract_class = true
  end
end
