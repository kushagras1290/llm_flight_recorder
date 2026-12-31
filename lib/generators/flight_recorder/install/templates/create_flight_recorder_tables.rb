# frozen_string_literal: true

class CreateFlightRecorderTables < ActiveRecord::Migration[8.1]
  def change
    create_table :flight_recorder_calls do |t|
      t.string :uid, null: false, index: { unique: true }
      t.string :trace_uid, null: false
      t.string :agent_name
      t.string :provider, null: false
      t.string :model, null: false
      t.boolean :streaming, null: false, default: false
      t.float :temperature
      t.json :schema
      t.json :input_messages, null: false
      t.json :response
      t.json :tool_definitions, null: false
      t.json :tool_call_ids, null: false
      t.integer :input_tokens
      t.integer :output_tokens
      t.decimal :cost, precision: 14, scale: 8
      t.integer :duration_ms, null: false
      t.string :error_class
      t.text :error_message
      t.boolean :replayable, null: false, default: false
      t.datetime :started_at, null: false, index: true
      t.timestamps
      t.index %i[trace_uid started_at]
    end

    create_table :flight_recorder_tool_runs do |t|
      t.string :uid, null: false, index: { unique: true }
      t.string :trace_uid
      t.string :agent_name
      t.string :tool_call_id, null: false, index: true
      t.string :name, null: false
      t.json :arguments, null: false
      t.text :result
      t.integer :duration_ms, null: false
      t.string :error_class
      t.text :error_message
      t.boolean :replayable, null: false, default: false
      t.datetime :started_at, null: false, index: true
      t.timestamps
      t.index %i[trace_uid started_at]
    end

    create_table :flight_recorder_replays do |t|
      t.string :uid, null: false, index: { unique: true }
      t.references :call, null: false, foreign_key: { to_table: :flight_recorder_calls }
      t.string :provider
      t.string :model, null: false
      t.string :status, null: false, default: "queued"
      t.text :output
      t.json :divergence
      t.integer :input_tokens
      t.integer :output_tokens
      t.decimal :cost, precision: 14, scale: 8
      t.integer :duration_ms
      t.string :error_class
      t.text :error_message
      t.timestamps
    end
  end
end
