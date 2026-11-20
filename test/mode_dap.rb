assert('dap_method') do
  assert_equal :dap_launch, Mrbmacs::DapMode.dap_method('launch')
  assert_equal :dap_launch, Mrbmacs::DapMode.dap_method('l')
  assert_equal :dap_continue, Mrbmacs::DapMode.dap_method('con')
  assert_equal :dap_run, Mrbmacs::DapMode.dap_method('confi')
  assert_equal :dap_restart, Mrbmacs::DapMode.dap_method('restart')
end

assert('DapMode uses a container LexerProfile') do
  mode = Mrbmacs::DapMode.new

  assert_equal Mrbmacs::DAP_LEXER_PROFILE, mode.lexer_profile
  assert_nil mode.lexer_profile.lexer
  assert_equal :default, mode.lexer_profile.styles[Mrbmacs::DAP_STYLE_DEFAULT]
  assert_equal :markup_link, mode.lexer_profile.styles[Mrbmacs::DAP_STYLE_FILE]
  assert_equal :number, mode.lexer_profile.styles[Mrbmacs::DAP_STYLE_NUMBER]
  assert_equal :warning, mode.lexer_profile.styles[Mrbmacs::DAP_STYLE_PATTERN]
  assert_equal :string, mode.lexer_profile.styles[Mrbmacs::DAP_STYLE_STRING]
  assert_equal :comment, mode.lexer_profile.styles[Mrbmacs::DAP_STYLE_PROMPT]
end

assert('requires_session? tells the commands that need a session') do
  assert_false Mrbmacs::DapMode.requires_session?('help')
  assert_false Mrbmacs::DapMode.requires_session?('h')
  %w[launch attach run p continue step next finish scopes variables evaluate quit exit detach disconnect
     terminate restart show break delete].each do |command|
    assert_true Mrbmacs::DapMode.requires_session?(command), command
  end
  assert_false Mrbmacs::DapMode.requires_session?('nosuchcommand')
end

assert('command_name resolves abbreviations') do
  assert_equal 'launch', Mrbmacs::DapMode.command_name('l')
  assert_equal 'help', Mrbmacs::DapMode.command_name('help')
  assert_nil Mrbmacs::DapMode.command_name('nosuchcommand')
end

assert('dap_run_command reports the missing session for the commands that need one') do
  app = Mrbmacs::DapRunCommandTestApplication.new

  %w[p continue quit attach].each { |command| app.dap_run_command([command, 'x']) }

  assert_equal ['no debug session (start with M-x dap)'] * 4, app.outputs
  assert_nil app.help_count
end

assert('dap_run_command lets help through without a session') do
  app = Mrbmacs::DapRunCommandTestApplication.new

  app.dap_run_command(['help'])

  assert_equal 1, app.help_count
  assert_equal [], app.outputs
end

assert('dap_run_command keeps saying unknown command for a command that does not exist') do
  app = Mrbmacs::DapRunCommandTestApplication.new

  app.dap_run_command(['nosuchcommand'])

  assert_equal ['unknown command'], app.outputs
end

assert('dap_run_command runs the command when there is a session') do
  app = Mrbmacs::DapRunCommandTestApplication.new
  client = Mrbmacs::DapTestClient.new
  app.dap_client = client

  app.dap_run_command(['continue'])

  assert_equal [[:send_request, 'continue', { 'threadId' => nil }]], client.calls
  assert_equal [], app.outputs
end

assert('dap_run_command ignores an empty command') do
  app = Mrbmacs::DapRunCommandTestApplication.new

  app.dap_run_command([nil])

  assert_equal [], app.outputs
end
