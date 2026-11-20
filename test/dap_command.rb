assert('dap_launch stores and sends launch arguments') do
  app, client = setup_dap_test_application

  app.dap_launch(['a.out', 'first', 'second'])

  arguments = { 'program' => 'a.out', 'args' => ['first', 'second'] }
  assert_equal [[:launch, arguments]], client.calls
  assert_equal arguments, app.instance_variable_get(:@dap_launch_arguments)
end

assert('dap_launch can launch again on the same client after terminated') do
  app, client = setup_dap_test_application

  app.dap_launch(['a.out'])
  app.dap_process_event('terminated', {})
  app.dap_launch(['a.out'])

  expected = [:launch, { 'program' => 'a.out', 'args' => [] }]
  assert_equal [expected, expected], client.calls
  assert_equal 0, app.stop_count
end

assert('dap_attach sends an integer pid from a process completion candidate') do
  app, client = setup_dap_test_application

  app.dap_attach(['a.out:37526'])

  assert_equal [[:attach, { 'program' => 'a.out', 'pid' => 37526 }]], client.calls
end

assert('dap_attach sends an integer pid when given only a pid') do
  app, client = setup_dap_test_application

  app.dap_attach(['37526'])

  assert_equal [[:attach, { 'pid' => 37526 }]], client.calls
end

assert('dap_attach sends a program name when given only a name') do
  app, client = setup_dap_test_application

  app.dap_attach(['a.out'])

  assert_equal [[:attach, { 'program' => 'a.out' }]], client.calls
end

assert('dap_restart sends the saved launch arguments') do
  app, client = setup_dap_test_application
  launch_arguments = { 'program' => 'a.out', 'args' => ['first'] }
  app.instance_variable_set(:@dap_launch_arguments, launch_arguments)
  client.adapter_capabilities['supportsRestartRequest'] = true

  app.dap_restart

  assert_equal [[:restart, { 'arguments' => launch_arguments }]], client.calls
end

assert('dap_restart reports an unsupported restart request') do
  app, client = setup_dap_test_application

  app.dap_restart

  assert_equal [], client.calls
  assert_equal ['restart Request not supported'], app.outputs
end

assert('dap_run sends configurationDone when supported') do
  app, client = setup_dap_test_application
  client.adapter_capabilities['supportsConfigurationDoneRequest'] = true

  app.dap_run

  assert_equal [[:configurationDone]], client.calls
end

assert('dap_run reports an unsupported configurationDone request') do
  app, client = setup_dap_test_application

  app.dap_run

  assert_equal [], client.calls
  assert_equal ['configurationDone Request not supported'], app.outputs
end

assert('dap_disconnect sends a plain disconnect and ends the session') do
  app, client = setup_dap_test_application

  app.dap_disconnect

  assert_equal [[:send_request, 'disconnect', {}]], client.calls
  assert_equal ['[Disconnected]', '[Session ended] start a new session with M-x dap'], app.outputs
  assert_equal 1, app.stop_count
end

assert('dap_detach disconnects without terminating the debuggee') do
  app, client = setup_dap_test_application
  client.adapter_capabilities = { 'supportTerminateDebuggee' => true }

  app.dap_detach

  assert_equal [[:send_request, 'disconnect', { 'terminateDebuggee' => false }]], client.calls
  assert_equal ['[Disconnected]', '[Session ended] start a new session with M-x dap'], app.outputs
  assert_equal 1, app.stop_count
end

assert('dap_detach does nothing when the adapter cannot keep the debuggee') do
  app, client = setup_dap_test_application

  app.dap_detach

  assert_equal [], client.calls
  assert_equal ['detach is not supported by the debug adapter (supportTerminateDebuggee)'], app.outputs
  assert_equal 0, app.stop_count
end

assert('dap_terminate sends the terminate request when the adapter supports it') do
  app, client = setup_dap_test_application
  client.adapter_capabilities = { 'supportsTerminateRequest' => true }

  app.dap_terminate

  assert_equal [[:terminate]], client.calls
  assert_equal 0, app.stop_count
end

assert('dap_terminate explains that the adapter does not support it') do
  app, client = setup_dap_test_application

  app.dap_terminate

  assert_equal [], client.calls
  assert_equal ['terminate is not supported by the debug adapter (use disconnect or quit)'], app.outputs
end

assert('dap_quit only disconnects when the adapter has no terminate request') do
  app, client = setup_dap_test_application

  app.dap_quit

  assert_equal [[:send_request, 'disconnect', {}]], client.calls
  assert_equal 1, app.stop_count
end

assert('dap_quit terminates gracefully before it disconnects') do
  app, client = setup_dap_test_application
  client.adapter_capabilities = { 'supportsTerminateRequest' => true }

  app.dap_quit

  assert_equal [[:send_request, 'terminate', {}], [:send_request, 'disconnect', {}]], client.calls
  assert_equal ['[Disconnected]', '[Session ended] start a new session with M-x dap'], app.outputs
  assert_equal 1, app.stop_count
end

assert('dap_quit goes on to disconnect when the terminate request is refused') do
  app, client = setup_dap_test_application
  client.adapter_capabilities = { 'supportsTerminateRequest' => true }
  client.responses['terminate'] = { 'success' => false, 'message' => 'vetoed' }

  app.dap_quit

  assert_equal [[:send_request, 'terminate', {}], [:send_request, 'disconnect', {}]], client.calls
  assert_equal 1, app.stop_count
end

assert('dap_disconnect counts an EOF before the response as disconnected and logs it') do
  app, client = setup_dap_test_application
  client.eof_commands = ['disconnect']

  app.dap_disconnect

  assert_equal ['[Disconnected]', '[Session ended] start a new session with M-x dap'], app.outputs
  assert_include app.logger.messages, 'EOF before the disconnect response'
  assert_equal 1, app.stop_count
end

assert('dap_disconnect reports a failed response and still stops the adapter') do
  app, client = setup_dap_test_application
  client.responses['disconnect'] = { 'success' => false, 'message' => 'timeout' }

  app.dap_disconnect

  assert_equal ['[Disconnect] timeout', '[Session ended] start a new session with M-x dap'], app.outputs
  assert_equal 1, app.stop_count
end

assert('the session commands explain that there is no session') do
  app = Mrbmacs::DapTestApplication.new

  %i[dap_disconnect dap_detach dap_quit dap_terminate].each { |command| app.__send__(command) }

  assert_equal ['no debug session (start with M-x dap)'] * 4, app.outputs
  assert_equal 0, app.stop_count
end

assert('quit, exit and detach are DAP mode commands') do
  assert_equal :dap_quit, Mrbmacs::DapMode.dap_method('quit')
  assert_equal :dap_quit, Mrbmacs::DapMode.dap_method('exit')
  assert_equal :dap_detach, Mrbmacs::DapMode.dap_method('detach')
  assert_equal :dap_disconnect, Mrbmacs::DapMode.dap_method('disconnect')
end

assert('stepping clears the arrow of the current position') do
  app = Mrbmacs::DapClearCountApplication.new
  client = Mrbmacs::DapTestClient.new
  app.dap_client = client

  app.dap_next

  assert_equal 1, app.clear_count
  assert_equal [[:send_request, 'next', { 'threadId' => nil }]], client.calls
end
