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

class DapSourceBufferForTest
  def directory
    '/work'
  end
end

# knows which files exist and answers the source root prompt from a list
class DapSourceRootTestApplication < Mrbmacs::DapTestApplication
  attr_accessor :files, :answers, :asked

  def initialize
    super
    @files = []
    @answers = []
    @asked = []
    @current_buffer = DapSourceBufferForTest.new
  end

  def dap_file_exist?(path)
    @files.include?(path)
  end

  def read_dir_name(prompt, default_directory = nil)
    @asked << [prompt, default_directory]
    @answers.shift
  end
end

def build_source_root_app(program = '/w/mruby/build/termbox/bin/app')
  app = DapSourceRootTestApplication.new
  app.instance_variable_set(:@dap_program, program)
  app.files = ['/w/mruby/src/vm.c', '/w/mruby/src/class.c']
  app
end

assert('dap_resolve_source_path leaves an absolute path alone') do
  app = build_source_root_app

  assert_equal '/abs/a.c', app.dap_resolve_source_path('/abs/a.c')
  assert_equal [], app.asked
end

assert('dap_resolve_source_path asks with the guessed root as the initial answer') do
  app = build_source_root_app
  app.answers = ['/w/mruby/']

  assert_equal '/w/mruby/src/vm.c', app.dap_resolve_source_path('src/vm.c')
  assert_equal [['source root of src/vm.c: ', '/w/mruby']], app.asked
end

assert('dap_resolve_source_path remembers the root for the session') do
  app = build_source_root_app
  app.answers = ['/w/mruby']

  app.dap_resolve_source_path('src/vm.c')
  assert_equal '/w/mruby/src/class.c', app.dap_resolve_source_path('src/class.c')
  assert_equal 1, app.asked.size
end

assert('dap_resolve_source_path asks again after a cancel') do
  app = build_source_root_app
  app.answers = [nil, '/w/mruby']

  assert_nil app.dap_resolve_source_path('src/vm.c')
  assert_equal '/w/mruby/src/vm.c', app.dap_resolve_source_path('src/vm.c')
  assert_equal 2, app.asked.size
end

assert('dap_resolve_source_path starts from the buffer directory without a guess') do
  app = build_source_root_app(nil)
  app.answers = ['/w/mruby']

  app.dap_resolve_source_path('src/vm.c')
  assert_equal '/work', app.asked[0][1]
end

assert('dap_resolve_source_path asks again when the remembered root does not hold the file') do
  app = build_source_root_app
  app.answers = ['/w/mruby', '/w/other']

  app.dap_resolve_source_path('src/vm.c')
  resolved = app.dap_resolve_source_path('mrbgems/a.c')
  assert_equal 2, app.asked.size
  assert_equal '/w/other/mrbgems/a.c', resolved
end

assert('the process event keeps the path of the debuggee') do
  app, = setup_dap_test_application

  app.dap_process_event('process', { 'name' => '/w/mruby/build/termbox/bin/app', 'systemProcessId' => 7 })

  assert_equal '/w/mruby/build/termbox/bin/app', app.instance_variable_get(:@dap_program)
end

assert('dap_source_to_open opens a file that exists') do
  app = build_source_root_app
  app.files << '/w/mruby/src/main.c'

  assert_equal '/w/mruby/src/main.c', app.dap_source_to_open('/w/mruby/src/main.c')
  assert_equal [], app.outputs
end

assert('dap_source_to_open does not open the made-up path of a frame without debug information') do
  app = build_source_root_app

  assert_nil app.dap_source_to_open('/w/mruby/build/termbox/bin/app`mrb_eqq_m')
  assert_equal ['[Source] file not found: /w/mruby/build/termbox/bin/app`mrb_eqq_m'], app.outputs
end

assert('dap_source_to_open does not open a path the user pointed at wrongly') do
  app = build_source_root_app
  app.answers = ['/w/elsewhere']

  assert_nil app.dap_source_to_open('src/missing.c')
  assert_equal ['[Source] file not found: /w/elsewhere/src/missing.c'], app.outputs
end

assert('dap_source_to_open opens nothing when the source root prompt is cancelled') do
  app = build_source_root_app
  app.answers = [nil]

  assert_nil app.dap_source_to_open('src/vm.c')
  assert_equal [], app.outputs
end
