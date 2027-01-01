module Mrbmacs
  class DapResponseTestApplication < DapTestApplication
    attr_reader :marked_breakpoints

    def dap_mark_all_breakpoints
      @marked_breakpoints = true
    end
  end
end

assert('dap_output_response displays setBreakpoints locations') do
  app = Mrbmacs::DapResponseTestApplication.new
  message = {
    'command' => 'setBreakpoints',
    'body' => {
      'breakpoints' => [{
        'id' => 1,
        'source' => { 'path' => '/tmp/test.c' },
        'line' => 9
      }]
    }
  }

  app.dap_output_response(message)

  assert_true app.marked_breakpoints
  assert_equal ['[Breakpoints] 1: /tmp/test.c:9'], app.outputs
end

assert('dap_output_response tells which breakpoints the adapter could not set') do
  app = Mrbmacs::DapResponseTestApplication.new
  source = { 'path' => '/tmp/test.c' }
  message = {
    'command' => 'setBreakpoints',
    'body' => {
      'breakpoints' => [
        { 'id' => 1, 'source' => source, 'line' => 9, 'verified' => true },
        { 'id' => 2, 'source' => source, 'line' => 10, 'verified' => false },
        { 'id' => 3, 'source' => source, 'line' => 11, 'verified' => false, 'message' => 'not in the program' }
      ]
    }
  }

  app.dap_output_response(message)

  assert_equal ['[Breakpoints] 1: /tmp/test.c:9',
                '[Breakpoints] 2: /tmp/test.c:10 (pending: no matching code found yet)',
                '[Breakpoints] 3: /tmp/test.c:11 (pending: not in the program)'], app.outputs
end

assert('dap_output_variables_response displays variables') do
  app, = setup_dap_test_application
  message = {
    'body' => {
      'variables' => [{ 'name' => 'total', 'value' => '6', 'type' => 'int' }]
    }
  }

  app.dap_output_variables_response(message)

  assert_equal ['total = 6 (int)'], app.outputs
end

assert('dap_process_response displays a failed response as one line') do
  app, = setup_dap_test_application
  message = { 'command' => 'next', 'success' => false, 'message' => 'failed' }

  app.dap_process_response(message)

  assert_equal ['[Error] next: failed'], app.outputs
  assert_equal 1, app.prompt_count
end

assert('dap_error_reason prefers body.error.format and fills its placeholders') do
  app, = setup_dap_test_application
  message = { 'command' => 'evaluate', 'success' => false, 'message' => 'short',
              'body' => { 'error' => { 'id' => 1, 'format' => 'no {what} named {name} ({name})',
                                       'variables' => { 'what' => 'variable', 'name' => 'x' } } } }

  assert_equal 'no variable named x (x)', app.dap_error_reason(message)
end

assert('dap_error_reason falls back to message when there is no format') do
  app, = setup_dap_test_application

  assert_equal 'notStopped', app.dap_error_reason({ 'success' => false, 'message' => 'notStopped' })
  assert_equal 'notStopped',
               app.dap_error_reason({ 'success' => false, 'message' => 'notStopped',
                                      'body' => { 'error' => { 'id' => 1, 'format' => '' } } })
end

assert('dap_error_reason says failed when the response gives no reason') do
  app, = setup_dap_test_application

  assert_equal 'failed', app.dap_error_reason({ 'success' => false })
  assert_equal 'failed', app.dap_error_reason({ 'success' => false, 'body' => {} })
end

assert('dap_error_reason joins a reason of several lines') do
  app, = setup_dap_test_application
  message = { 'success' => false, 'message' => "error: bad expression\n\n1 error generated.\n" }

  assert_equal 'error: bad expression 1 error generated.', app.dap_error_reason(message)
end
