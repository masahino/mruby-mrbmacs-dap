module Mrbmacs
  # DAP command
  module Command
    describe_command :dap, 'Start a debugging session.'

    def dap(lang = nil)
      lang = dap_select_lang if lang.nil?
      if @config.ext['dap'][lang].nil?
        message 'unkonwn debugger type'
        return
      end

      @dap_lang = lang
      target = dap_get_target(@dap_lang)
      dap_config = @config.ext['dap'][@dap_lang]
      @dap_client = @ext.data['dap'][@dap_lang]
      dap_session_separator
      @dap_client.add_adapter_args(target) if target != ''
      dap_setup_client_callbacks
      @dap_last_event = ''
      @dap_program = nil
      @dap_source_root = nil
      @dap_thread_id = nil
      dap_reset_stack
      @dap_last_command = nil
      @dap_breakpoints = {}
      # dap_switch_buffer(DAPExtension::DAP_BUFFER_NAME)
      # @current_buffer.docpointer = @frame.view_win.sci_get_docpointer
      @dap_client.start_debug_adapter({ 'adapterID' => dap_config[:type] })
      return if @dap_client.io.nil?

      dap_prompt
      add_io_read_event(@dap_client.io) do |app, io|
        app.dap_read_message(io)
      end
    end
  end

  # DAP
  class Application
    attr_accessor :dap_client

    def dap_completion
      input_text = ''
    end

    def dap_mark_breakpoints(filename)
      return if @dap_client.nil?
      return if @dap_client.source_breakpoints[filename].nil?

      @frame.edit_win_list.each do |win|
        next if win.buffer.filename != filename

        @dap_client.source_breakpoints[filename].each do |line|
          add_breakpoint_marker(win.sci, line - 1) unless breakpoint_marker_exists?(win.sci, line - 1)
        end
        win.refresh
      end
    end

    def dap_mark_all_breakpoints
      @dap_client.source_breakpoints.each_key do |filename|
        dap_mark_breakpoints(filename)
      end
    end

    def dap_switch_buffer(buffer_name)
      return if @current_buffer.name == buffer_name

      setup_result_buffer(buffer_name)
    end

    def dap_output(message)
      dap_switch_buffer(DAPExtension::DAP_BUFFER_NAME)
      @current_buffer.docpointer = @frame.view_win.sci_get_docpointer
      message = JSON.pretty_generate(message) if message.is_a? Hash
      @frame.view_win.sci_del_line_left
      @frame.view_win.sci_insert_text(@frame.view_win.sci_get_length, "#{message}\n")
      @frame.view_win.sci_goto_pos(@frame.view_win.sci_get_length)
    end

    def dap_beginning_of_line
      @frame.view_win.sci_home
      @frame.view_win.sci_goto_pos(@frame.view_win.sci_get_current_pos + @current_buffer.mode.prompt.length)
    end

    # The prompt stays after the session has ended: the mode line then says so, and the commands that
    # need a session answer that there is none.
    def dap_prompt
      dap_insert_prompt
      dap_set_status(@dap_client.nil? ? 'ended' : @dap_last_event)
    end

    def dap_insert_prompt
      dap_switch_buffer(DAPExtension::DAP_BUFFER_NAME)
      @current_buffer.docpointer = @frame.view_win.sci_get_docpointer
      @frame.view_win.sci_del_line_left
      @frame.view_win.sci_insert_text(@frame.view_win.sci_get_length, @current_buffer.mode.prompt)
      @frame.view_win.sci_goto_pos(@frame.view_win.sci_get_length)
    end

    # What the mode line of the *dap* buffer shows after the debugger type.
    def dap_set_status(status)
      @current_buffer.additional_info = "#{@dap_lang}:#{status}"
    end

    # The ended session stays in the buffer as a record, and says how to start the next one.
    def dap_session_ended(label)
      dap_output "#{label} start a new session with M-x dap"
      dap_prompt
    end

    # A new session in a buffer that holds an earlier one starts with a separator line.
    def dap_session_separator
      return if Mrbmacs.get_buffer_from_name(@buffer_list, DAPExtension::DAP_BUFFER_NAME).nil?

      dap_output "--- new session (#{@dap_lang}) ---"
    end

    # A request that waits for its response gives up after a while, and what it received in the
    # meantime (events, other responses) is handed over once the request has finished.
    def dap_setup_client_callbacks
      @dap_client.on_timeout = lambda { |command, seconds|
        dap_output "[Timeout] #{command} (#{seconds}s)"
      }
      @dap_client.on_pending = lambda { |message|
        dap_process_message(message)
      }
    end

    # Reads what has arrived without waiting: nil means a message is still on its way.
    def dap_read_message(_io)
      begin
        message = @dap_client.poll_message
      rescue EOFError
        dap_stop_adapter
        dap_session_ended('[Adapter exited]')
        return
      end
      return if message.nil?

      dap_process_message(message)
    end

    def dap_process_message(message)
      # dap_output Time.now.to_s
      @logger.info JSON.generate(message)
      case message['type']
      when 'response'
        dap_process_response(message)
      when 'event'
        dap_process_event(message['event'], message['body'])
      else
        dap_output "unknown DAP message [#{message['type']}]"
      end
    end

    # The arrow of the current position: it shows where the debuggee is stopped, so it goes when
    # the debuggee runs on and when the session or the debuggee ends.
    def dap_clear_current_position
      return if @frame.nil?

      @frame.edit_win_list.each do |win|
        win.sci.sci_marker_delete_all(Mrbmacs::MARKERN_CURRENT)
        win.refresh
      end
    end

    # lldb returns the source path as the compiler got it. Code built by mruby is compiled in the
    # root of the mruby tree with a relative name ("src/vm.c", compile directory "."), and nothing in
    # the binary or in the DAP response says where that root is. The root is guessed from the path of
    # the debuggee, the user confirms it (the guess is the initial answer), and it is remembered for
    # the session. nil: the user cancelled, so no file is opened and the next stop asks again.
    def dap_resolve_source_path(path)
      return path if path.nil? || path.start_with?('/') || path.start_with?('~')

      unless @dap_source_root.nil?
        resolved = dap_join_path(@dap_source_root, path)
        return resolved if dap_file_exist?(resolved)
      end
      root = read_dir_name("source root of #{path}: ", dap_guess_source_root(path) || @current_buffer.directory)
      return nil if root.nil?

      @dap_source_root = root
      dap_join_path(root, path)
    end

    # The nearest directory above the debuggee that holds the relative path, or nil.
    def dap_guess_source_root(path)
      return nil if @dap_program.nil?

      dir = File.dirname(@dap_program)
      loop do
        return dir if dap_file_exist?(dap_join_path(dir, path))

        parent = File.dirname(dir)
        return nil if parent == dir

        dir = parent
      end
    end

    def dap_join_path(dir, path)
      "#{dir.chomp('/')}/#{path}"
    end

    def dap_file_exist?(path)
      File.exist?(path)
    end

    # The file to open for a stop, or nil. find_file makes a new empty buffer for a name that does not
    # exist, which is wrong here: a frame without debug information has a made-up path (lldb: the
    # module and the function, "/bin/app`func"), and a cancelled or wrong source root leaves a path
    # that is not there.
    def dap_source_to_open(path)
      resolved = dap_resolve_source_path(path)
      return nil if resolved.nil?
      return resolved if dap_file_exist?(resolved)

      dap_output "[Source] file not found: #{resolved}"
      nil
    end

    def dap_show_current_pos(path, line)
      return if path.nil?

      dap_clear_current_position
      path = dap_source_to_open(path)
      return if path.nil?

      split_window if @frame.edit_win_list.size == 1
      other_window
      find_file(path)
      pos = @frame.view_win.sci_position_from_line(line)
      @frame.view_win.sci_goto_pos(pos)
      @frame.view_win.sci_marker_add(line, Mrbmacs::MARKERN_CURRENT)
      recenter
    end

    def dap_toggle_breakpoint(position = nil)
      lang = @current_buffer.mode.name
      position = @frame.view_win.sci_get_current_pos if position.nil?
      line = @frame.view_win.sci_line_from_position(position)
      if breakpoint_marker_exists?(@frame.view_win, line)
        remove_breakpoint_marker(@frame.view_win, line)
        update_dap_clients(:delete_breakpoint, @current_buffer.filename, line + 1, lang)
      else
        add_breakpoint_marker(@frame.view_win, line)
        update_dap_clients(:add_breakpoint, @current_buffer.filename, line + 1, lang)
      end
    end

    def dap_select_lang
      lang = @current_buffer.mode.name
      lang_list = @config.ext['dap'].keys
      lang = '' unless lang_list.include? lang
      @frame.echo_gets('debugger type: ', lang) do |input_text|
        [lang_list.join(@frame.echo_win.sci_autoc_get_separator.chr), input_text.length]
      end
    end

    def dap_get_target(type)
      if @config.ext['dap'][type][:require_target]
        read_file_name('target :', @current_buffer.directory, @current_buffer.basename)
      else
        ''
      end
    end

    def dap_stop_adapter
      dap_clear_current_position
      return if @dap_client.nil?

      del_io_read_event(@dap_client.io) unless @dap_client.io.nil?
      @dap_client.stop_adapter
      @dap_client = nil
    end

    def breakpoint_marker_exists?(win, line)
      ((win.sci_marker_get(line) >> Mrbmacs::MARKERN_BREAKPOINT) & 0x01) == 1
    end

    def add_breakpoint_marker(win, line)
      win.sci_marker_add(line, Mrbmacs::MARKERN_BREAKPOINT)
    end

    def remove_breakpoint_marker(win, line)
      win.sci_marker_delete(line, Mrbmacs::MARKERN_BREAKPOINT)
    end

    def update_dap_clients(action, filename, line, lang)
      @config.ext['dap'].each do |dap_lang, value|
        if value[:langs].include? lang
          @ext.data['dap'][dap_lang].send(action, filename, line)
        end
      end
    end
  end
end
