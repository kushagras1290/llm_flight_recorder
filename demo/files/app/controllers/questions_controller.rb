# frozen_string_literal: true

class QuestionsController < ApplicationController
  def index
  end

  def create
    @answer = SupportAgent.new.ask(params.expect(:question)).content
    render :index
  end
end
