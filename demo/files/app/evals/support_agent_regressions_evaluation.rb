# frozen_string_literal: true

class SupportAgentRegressionsEvaluation < RubyLLM::Evaluation
  dataset "app/evals/support_agent_regressions.yml"
  evaluator false

  def perform(input)
    FlightRecorder::CaseRunner.call(SupportAgent.new, input)
  end

  def assertions
    assert_includes output, expected_output
  end
end
