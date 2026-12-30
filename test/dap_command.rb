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

assert('dap_breakpoint adds a function breakpoint to those the client keeps') do
  app, client = setup_dap_test_application

  app.dap_breakpoint(['foo'])
  app.dap_breakpoint(['bar'])

  assert_equal [[:add_function_breakpoint, 'foo'], [:add_function_breakpoint, 'bar']], client.calls
end

# a frame whose edit windows record the deletion of the breakpoint markers
class DapBreakpointFrameForTest < DapMarkerFrameForTest
  def refresh_all; end
end

assert('dap_delete_breakpoint deletes the function and source breakpoints the client keeps') do
  app, client = setup_dap_test_application
  window = DapMarkerWindowForTest.new
  app.instance_variable_set(:@frame, DapBreakpointFrameForTest.new(window))

  app.dap_delete_breakpoint

  assert_equal [[:delete_all_function_breakpoints], [:delete_all_source_breakpoints]], client.calls
  assert_equal [Mrbmacs::MARKERN_BREAKPOINT], window.deleted_markers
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

##
## The call stack: bt, frame, up, down
##

def dap_stack_frames
  [{ 'id' => 100, 'name' => 'inner', 'source' => { 'path' => '/work/inner.c' }, 'line' => 10 },
   { 'id' => 101, 'name' => 'middle', 'source' => { 'path' => '/work/middle.c' }, 'line' => 20 },
   { 'id' => 102, 'name' => 'outer' }]
end

def setup_dap_stack_application(body = nil)
  app, client = setup_dap_test_application
  body = { 'stackFrames' => dap_stack_frames, 'totalFrames' => 3 } if body.nil?
  client.stack_trace_response = { 'success' => true, 'body' => body }
  app.instance_variable_set(:@dap_thread_id, 7)
  app.dap_reset_stack
  [app, client]
end

assert('dap_backtrace shows every frame and marks the selected one') do
  app, client = setup_dap_stack_application

  app.dap_backtrace([])

  assert_equal [[:stackTrace, { 'threadId' => 7 }]], client.calls
  assert_equal ['* #0  inner  /work/inner.c:10',
                '  #1  middle  /work/middle.c:20',
                '  #2  outer  (no source information)'], app.outputs
end

assert('dap_backtrace N asks for N frames, cuts a longer answer and says that more follow') do
  app, client = setup_dap_stack_application

  app.dap_backtrace(['2'])

  assert_equal [[:stackTrace, { 'threadId' => 7, 'levels' => 2 }]], client.calls
  assert_equal ['* #0  inner  /work/inner.c:10',
                '  #1  middle  /work/middle.c:20',
                '(more frames follow: bt shows all)'], app.outputs
end

assert('dap_backtrace N says nothing more when the stack is not longer') do
  app, = setup_dap_stack_application

  app.dap_backtrace(['3'])

  assert_equal 3, app.outputs.size
end

assert('dap_backtrace rejects a count that is not a positive number') do
  app, client = setup_dap_stack_application

  app.dap_backtrace(['0'])
  app.dap_backtrace(['x'])
  app.dap_backtrace(['-1'])

  assert_equal ['usage: bt [N]', 'usage: bt [N]', 'usage: bt [N]'], app.outputs
  assert_equal [], client.calls
end

assert('dap_backtrace says so before the debuggee has stopped') do
  app, client = setup_dap_test_application

  app.dap_backtrace([])

  assert_equal ['no stack (the debuggee has not stopped)'], app.outputs
  assert_equal [], client.calls
end

assert('dap_backtrace shows a failed response as one line') do
  app, client = setup_dap_stack_application
  client.stack_trace_response = { 'success' => false, 'message' => 'notStopped' }

  app.dap_backtrace([])

  assert_equal ['[Error] stackTrace: notStopped'], app.outputs
end

assert('dap_frame selects a frame: its id is used from then on and its position is shown') do
  app, = setup_dap_stack_application

  app.dap_frame(['1'])

  assert_equal 101, app.instance_variable_get(:@dap_frame_id)
  assert_equal ['/work/middle.c', 19], app.shown_position
  assert_equal ['* #1  middle  /work/middle.c:20'], app.outputs
end

assert('dap_up and dap_down move one frame and stop at the ends, reading the stack once') do
  app, client = setup_dap_stack_application

  app.dap_down([])
  app.dap_up([])
  app.dap_up([])
  app.dap_up([])
  app.dap_down([])

  assert_equal ['no inner frame',
                '* #1  middle  /work/middle.c:20',
                '* #2  outer  (no source information)',
                'no outer frame',
                '* #1  middle  /work/middle.c:20'], app.outputs
  assert_equal 101, app.instance_variable_get(:@dap_frame_id)
  assert_equal 1, client.calls.size
end

assert('dap_frame rejects a missing or wrong number') do
  app, = setup_dap_stack_application

  app.dap_frame([])
  app.dap_frame(['a'])
  app.dap_frame(['9'])

  assert_equal ['usage: frame N', 'usage: frame N', 'no frame #9'], app.outputs
end

assert('dap_backtrace marks the frame selected by dap_frame') do
  app, = setup_dap_stack_application
  app.dap_frame(['2'])

  app.dap_backtrace([])

  assert_equal '  #0  inner  /work/inner.c:10', app.outputs[1]
  assert_equal '* #2  outer  (no source information)', app.outputs[3]
end

assert('running on drops the selected frame and the stack') do
  app, = setup_dap_stack_application
  app.dap_frame(['2'])

  app.dap_reset_stack

  assert_nil app.instance_variable_get(:@dap_stack)
  assert_equal 0, app.instance_variable_get(:@dap_frame_index)
end

assert('the new commands keep the abbreviations of the old ones') do
  assert_equal 'finish', Mrbmacs::DapMode.command_name('f')
  assert_equal 'break', Mrbmacs::DapMode.command_name('b')
  assert_equal 'delete', Mrbmacs::DapMode.command_name('d')
  assert_equal 'step', Mrbmacs::DapMode.command_name('s')
  assert_equal 'bt', Mrbmacs::DapMode.command_name('bt')
  assert_equal 'up', Mrbmacs::DapMode.command_name('u')
end

assert('dap_p says why the selected frame has no variables') do
  app, client = setup_dap_test_application
  app.instance_variable_set(:@dap_frame_id, 524286)
  def client.scopes(_arguments)
    yield({ 'success' => false, 'message' => 'variables of caller frames are not available yet' })
  end

  app.dap_p(['x'])

  assert_equal ['[Error] scopes: variables of caller frames are not available yet'], app.outputs
end

# a client whose frame has two scopes; the second one answers with vars2_res
def setup_dap_p_test_application(vars2_res)
  app, client = setup_dap_test_application
  app.instance_variable_set(:@dap_frame_id, 7)
  client.instance_variable_set(:@vars2_res, vars2_res)
  def client.scopes(_arguments)
    yield({ 'success' => true,
            'body' => { 'scopes' => [{ 'name' => 'Locals', 'variablesReference' => 1 },
                                     { 'name' => 'Globals', 'variablesReference' => 2 }] } })
  end

  def client.variables(arguments)
    if arguments['variablesReference'] == 1
      yield({ 'success' => true,
              'body' => { 'variables' => [{ 'name' => 'x', 'value' => '1', 'type' => 'int' },
                                          { 'name' => 'untyped', 'value' => '3' }] } })
    else
      yield @vars2_res
    end
  end
  app
end

assert('dap_p prints the value and the type of the variable it finds') do
  app = setup_dap_p_test_application({ 'success' => true, 'body' => { 'variables' => [] } })

  app.dap_p(['x'])

  assert_equal ['x = 1 (int)'], app.outputs
end

assert('dap_p prints only the value when the adapter gives no type') do
  app = setup_dap_p_test_application({ 'success' => true, 'body' => { 'variables' => [] } })

  app.dap_p(['untyped'])

  assert_equal ['untyped = 3'], app.outputs
end

assert('dap_p says that the selected frame has no such variable') do
  app = setup_dap_p_test_application({ 'success' => true,
                                       'body' => { 'variables' => [{ 'name' => 'y', 'value' => '2' }] } })

  app.dap_p(['nosuch'])

  assert_equal ["[Error] p: no variable 'nosuch' in the selected frame"], app.outputs
end

assert('dap_p says why a scope could not be read, and not that the variable is missing') do
  app = setup_dap_p_test_application({ 'success' => false, 'message' => 'timeout' })

  app.dap_p(['nosuch'])

  assert_equal ['[Error] variables: timeout'], app.outputs
end

assert('dap_p says that no frame is selected') do
  app, client = setup_dap_test_application

  app.dap_p(['x'])

  assert_equal ['[Error] p: no frame selected'], app.outputs
  assert_equal [], client.calls
end

# a client whose frame has a scope of locals (answered with locals_res) between two other scopes
def setup_dap_locals_test_application(locals_res)
  app, client = setup_dap_test_application
  app.instance_variable_set(:@dap_frame_id, 7)
  client.instance_variable_set(:@locals_res, locals_res)
  def client.scopes(_arguments)
    yield({ 'success' => true,
            'body' => { 'scopes' => [{ 'name' => 'Globals', 'variablesReference' => 1 },
                                     { 'name' => 'Locals', 'presentationHint' => 'locals',
                                       'variablesReference' => 2 },
                                     { 'name' => 'Registers', 'presentationHint' => 'registers',
                                       'variablesReference' => 3 }] } })
  end

  def client.variables(arguments)
    if arguments['variablesReference'] == 2
      yield @locals_res
    else
      yield({ 'success' => true, 'body' => { 'variables' => [{ 'name' => 'other', 'value' => '9' }] } })
    end
  end
  app
end

assert('dap_locals prints the local variables only') do
  app = setup_dap_locals_test_application({ 'success' => true,
                                            'body' => { 'variables' => [
                                              { 'name' => 'count', 'value' => '3', 'type' => 'Integer' },
                                              { 'name' => 'untyped', 'value' => '4' }
                                            ] } })

  app.dap_locals

  assert_equal ['count = 3 (Integer)', 'untyped = 4'], app.outputs
end

assert('dap_locals says that there are no local variables') do
  app = setup_dap_locals_test_application({ 'success' => true, 'body' => { 'variables' => [] } })

  app.dap_locals

  assert_equal ['no local variables'], app.outputs
end

assert('dap_locals says that there are no local variables when the frame has no scope of locals') do
  app, client = setup_dap_test_application
  app.instance_variable_set(:@dap_frame_id, 7)
  def client.scopes(_arguments)
    yield({ 'success' => true, 'body' => { 'scopes' => [] } })
  end

  app.dap_locals

  assert_equal ['no local variables'], app.outputs
end

assert('dap_locals says why the variables could not be read') do
  app = setup_dap_locals_test_application({ 'success' => false, 'message' => 'timeout' })

  app.dap_locals

  assert_equal ['[Error] variables: timeout'], app.outputs
end

assert('dap_locals says why the selected frame has no variables') do
  app, client = setup_dap_test_application
  app.instance_variable_set(:@dap_frame_id, 524286)
  def client.scopes(_arguments)
    yield({ 'success' => false, 'message' => 'variables of caller frames are not available yet' })
  end

  app.dap_locals

  assert_equal ['[Error] scopes: variables of caller frames are not available yet'], app.outputs
end

assert('dap_locals says that no frame is selected') do
  app, client = setup_dap_test_application

  app.dap_locals

  assert_equal ['[Error] locals: no frame selected'], app.outputs
  assert_equal [], client.calls
end

assert('l still stands for launch and lo for locals') do
  assert_equal 'launch', Mrbmacs::DapMode.command_name('l')
  assert_equal 'locals', Mrbmacs::DapMode.command_name('lo')
end

# the frame, the current buffer and the mode that dap_completion uses
class DapCompletionFrameForTest
  attr_reader :shown

  def initialize(line)
    @line = line
  end

  def view_win
    self
  end

  def mode
    self
  end

  def prompt
    '(dap) '
  end

  def sci_get_curline
    [@line, @line.length]
  end

  def sci_autoc_get_separator
    9
  end

  def sci_autoc_show(length, list)
    @shown = [length, list]
  end
end

def setup_dap_variable_application
  app, client = setup_dap_test_application
  app.instance_variable_set(:@dap_frame_id, 524287)
  def client.scopes(arguments)
    @calls << [:scopes, arguments]
    yield({ 'success' => true,
            'body' => { 'scopes' => [{ 'variablesReference' => 1 },
                                     { 'variablesReference' => 2 },
                                     { 'variablesReference' => 3, 'presentationHint' => 'registers' }] } })
  end

  def client.variables(arguments)
    names = [%w[line app], ['@sci', 'app', '$?'], ['General Purpose Registers']][arguments['variablesReference'] - 1]
    yield({ 'success' => true, 'body' => { 'variables' => names.map { |name| { 'name' => name } } } })
  end
  [app, client]
end

def dap_complete(app, line)
  frame = DapCompletionFrameForTest.new(line)
  app.instance_variable_set(:@frame, frame)
  app.instance_variable_set(:@current_buffer, frame)
  app.dap_completion
  frame.shown
end

assert('dap_completion offers the variable names for p, sorted, without the registers and $?') do
  app, = setup_dap_variable_application

  assert_equal [0, "@sci\tapp\tline"], dap_complete(app, '(dap) p ')
  assert_equal [1, 'app'], dap_complete(app, '(dap) p a')
  assert_nil dap_complete(app, '(dap) p x')
end

assert('the variable names are read once for a frame until the debuggee runs on') do
  app, client = setup_dap_variable_application
  reads = -> { client.calls.select { |call| call[0] == :scopes }.size }

  app.dap_variable_names
  app.dap_variable_names
  assert_equal 1, reads.call

  app.instance_variable_set(:@dap_frame_id, 524288)
  app.dap_variable_names
  assert_equal 2, reads.call

  app.dap_reset_stack
  app.dap_variable_names
  assert_equal 3, reads.call
end

assert('dap_variable_names is empty and silent for a frame without variables') do
  app, client = setup_dap_test_application
  app.instance_variable_set(:@dap_frame_id, 524286)
  def client.scopes(_arguments)
    yield({ 'success' => false, 'message' => 'variables of caller frames are not available yet' })
  end

  assert_equal [], app.dap_variable_names
  assert_equal [], app.outputs
end

assert('dap_variable_names is empty before the first stop') do
  app, client = setup_dap_test_application

  assert_equal [], app.dap_variable_names
  assert_equal [], client.calls
end
