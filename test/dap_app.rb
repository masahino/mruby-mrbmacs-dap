module Mrbmacs
  class DapReadMessageTestApplication < DapTestApplication
    attr_reader :response, :event

    def dap_process_response(message)
      @response = message
    end

    def dap_process_event(event, body)
      @event = [event, body]
    end
  end
end

assert('dap command has a description without API metadata') do
  metadata = Mrbmacs::Command.metadata[:dap]

  assert_equal 'Start a debugging session.', metadata['description']
  assert_nil metadata['api']
end

assert('dap_read_message dispatches a response') do
  app = Mrbmacs::DapReadMessageTestApplication.new
  client = Mrbmacs::DapTestClient.new
  message = {
    'type' => 'response',
    'request_seq' => 1,
    'command' => 'launch',
    'success' => true
  }
  client.message = message
  app.dap_client = client

  app.dap_read_message(nil)

  assert_same message, app.response
end

assert('dap_read_message dispatches an event') do
  app = Mrbmacs::DapReadMessageTestApplication.new
  client = Mrbmacs::DapTestClient.new
  body = { 'threadId' => 7 }
  client.message = { 'type' => 'event', 'event' => 'stopped', 'body' => body }
  app.dap_client = client

  app.dap_read_message(nil)

  assert_equal ['stopped', body], app.event
end

assert('dap_read_message reports an unknown message type') do
  app, client = setup_dap_test_application
  client.message = { 'type' => 'request' }

  app.dap_read_message(nil)

  assert_equal ['unknown DAP message [request]'], app.outputs
end

assert('dap_read_message stops the adapter after EOF') do
  app, client = setup_dap_test_application
  client.define_singleton_method(:poll_message) { raise EOFError }

  app.dap_read_message(nil)

  assert_equal 1, app.stop_count
  assert_equal ['[Adapter exited] start a new session with M-x dap'], app.outputs
  assert_equal 1, app.prompt_count
end

assert('dap_read_message does not dispatch while a message is still arriving') do
  app = Mrbmacs::DapReadMessageTestApplication.new
  client = Mrbmacs::DapTestClient.new
  client.message = nil
  app.dap_client = client

  app.dap_read_message(nil)

  assert_nil app.response
  assert_nil app.event
  assert_equal 0, app.stop_count
end

assert('dap_setup_client_callbacks shows a timeout') do
  app, client = setup_dap_test_application
  app.dap_setup_client_callbacks

  client.on_timeout.call('stackTrace', 5)

  assert_equal ['[Timeout] stackTrace (5s)'], app.outputs
end

assert('dap_setup_client_callbacks hands the kept messages over to the dispatch') do
  app = Mrbmacs::DapReadMessageTestApplication.new
  client = Mrbmacs::DapTestClient.new
  app.dap_client = client
  app.dap_setup_client_callbacks

  client.on_pending.call({ 'type' => 'event', 'event' => 'stopped', 'body' => { 'threadId' => 1 } })
  client.on_pending.call({ 'type' => 'response', 'request_seq' => 2, 'command' => 'x', 'success' => true })

  assert_equal ['stopped', { 'threadId' => 1 }], app.event
  assert_equal 2, app.response['request_seq']
end

assert('dap_clear_current_position removes the arrow from every edit window') do
  first = DapMarkerWindowForTest.new
  second = DapMarkerWindowForTest.new
  app = Mrbmacs::DapTestApplication.new
  app.frame = DapMarkerFrameForTest.new(first, second)

  app.dap_clear_current_position

  assert_equal [Mrbmacs::MARKERN_CURRENT], first.deleted_markers
  assert_equal [Mrbmacs::MARKERN_CURRENT], second.deleted_markers
  assert_equal 1, first.refresh_count
  assert_equal 1, second.refresh_count
end

assert('dap_clear_current_position does nothing without a frame') do
  app = Mrbmacs::DapTestApplication.new

  assert_nil app.dap_clear_current_position
end

assert('dap_stop_adapter clears the arrow before it releases the client') do
  app = Mrbmacs::DapStopAdapterTestApplication.new
  client = Mrbmacs::DapTestClient.new
  io = Object.new
  client.io = io
  app.dap_client = client

  app.dap_stop_adapter

  assert_equal [:clear, :del_io], app.order
  assert_same io, app.deleted_io
  assert_equal [[:stop_adapter]], client.calls
  assert_nil app.dap_client
end

assert('dap_session_ended keeps the session as a record, says how to start the next one and shows the prompt') do
  app = Mrbmacs::DapTestApplication.new

  app.dap_session_ended('[Session ended]')

  assert_equal ['[Session ended] start a new session with M-x dap'], app.outputs
  assert_equal 1, app.prompt_count
end

assert('dap_prompt shows the prompt and the status of the session') do
  app = Mrbmacs::DapPromptTestApplication.new
  app.dap_client = Mrbmacs::DapTestClient.new
  app.dap_last_event = 'stopped'

  app.dap_prompt

  assert_equal 1, app.inserted_count
  assert_equal ['stopped'], app.statuses
end

assert('dap_prompt stays after the session has ended and the mode line says ended') do
  app = Mrbmacs::DapPromptTestApplication.new
  app.dap_last_event = 'stopped'

  app.dap_prompt

  assert_equal 1, app.inserted_count
  assert_equal ['ended'], app.statuses
end

assert('dap_stop_adapter works without a client') do
  app = Mrbmacs::DapStopAdapterTestApplication.new

  app.dap_stop_adapter

  assert_equal [:clear], app.order
  assert_nil app.dap_client
end

assert('dap_stop_adapter does not detach an IO the client never had') do
  app = Mrbmacs::DapStopAdapterTestApplication.new
  client = Mrbmacs::DapTestClient.new
  app.dap_client = client

  app.dap_stop_adapter

  assert_equal [:clear], app.order
  assert_equal [[:stop_adapter]], client.calls
  assert_nil app.dap_client
end

assert('dap_session_separator starts a new session in a buffer that holds an earlier one') do
  app = Mrbmacs::DapTestApplication.new
  app.instance_variable_set(:@dap_lang, 'mruby')
  app.buffer_list = [Mrbmacs::Buffer.new('*dap*')]

  app.dap_session_separator

  assert_equal ['--- new session (mruby) ---'], app.outputs
end

assert('dap_session_separator is not needed for the first session') do
  app = Mrbmacs::DapTestApplication.new
  app.instance_variable_set(:@dap_lang, 'mruby')
  app.buffer_list = [Mrbmacs::Buffer.new('main.rb')]

  app.dap_session_separator

  assert_equal [], app.outputs
end
