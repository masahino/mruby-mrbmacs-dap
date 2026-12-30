module Mrbmacs
  # Dap commands
  class Application
    def dap_launch(args = [])
      program = args[0]
      program_args = args[1..]
      if program.nil?
        inputs = read_file_name('program: ', @current_buffer.directory).split(/\s+/)
        program = inputs[0]
        program_args = inputs[1..] unless inputs[1].nil?
      end
      @dap_launch_arguments = { 'program' => program, 'args' => program_args }
      @dap_client.launch(@dap_launch_arguments)
    end

    def dap_attach(args = [])
      process = args[0]
      return if process.nil?

      args = {}
      if process.to_i != 0
        args['pid'] = process.to_i
      elsif process.include?(':')
        (args['program'], pid) = process.split(':')
        args['pid'] = pid.to_i
      else
        args['program'] = process
      end
      @dap_client.attach(args)
    end

    def dap_restart(_args = [])
      if @dap_client.adapter_capabilities['supportsRestartRequest']
        @dap_client.restart({ 'arguments' => @dap_launch_arguments })
      else
        dap_output('restart Request not supported')
      end
    end

    def dap_run(_args = [])
      if @dap_client.adapter_capabilities['supportsConfigurationDoneRequest']
        @dap_client.configurationDone
      else
        dap_output('configurationDone Request not supported')
      end
    end

    def dap_command(command)
      dap_clear_current_position
      dap_reset_stack
      @dap_client.send_request(command, { 'threadId' => @dap_thread_id })
    end

    def dap_step(_args = [])
      dap_command('stepIn')
    end

    def dap_next(_args = [])
      dap_command('next')
    end

    def dap_continue(_args = [])
      dap_command('continue')
    end

    def dap_pause(_args = [])
      if @frame.view_win.sci_autoc_active
        @frame.view_win.sci_autoc_cancel
      else
        dap_command('pause')
      end
    end

    def dap_finish(_args = [])
      dap_command('stepOut')
    end

    # The call stack (DAP stackTrace). DAP has no request that selects a frame: the client keeps the
    # selected one and passes its id to scopes and evaluate. Frame ids are valid only while the
    # debuggee stays stopped, so the stack is dropped when it runs on or stops again. next, step and
    # finish take no frame: they act on the thread, whichever frame is selected.
    def dap_reset_stack
      @dap_stack = nil
      @dap_frame_index = 0
      @dap_variable_names = nil
    end

    def dap_backtrace(args = [])
      levels = nil
      unless args[0].nil?
        levels = dap_frame_number(args[0])
        if levels.nil? || levels == 0
          dap_output 'usage: bt [N]'
          return
        end
      end
      body = dap_stack_trace(levels)
      return if body.nil?

      frames = body['stackFrames']
      @dap_stack = frames if levels.nil?
      # an adapter may answer with more frames than asked for
      frames = frames[0, levels] unless levels.nil?
      selected = @dap_frame_index || 0
      frames.each_with_index { |frame, i| dap_output dap_frame_line(frame, i, i == selected) }
      dap_output '(more frames follow: bt shows all)' if !levels.nil? && dap_more_frames?(body, levels)
    end

    def dap_frame(args = [])
      number = args[0].nil? ? nil : dap_frame_number(args[0])
      if number.nil?
        dap_output 'usage: frame N'
        return
      end
      dap_select_frame(number, "no frame ##{number}")
    end

    def dap_up(_args = [])
      dap_select_frame((@dap_frame_index || 0) + 1, 'no outer frame')
    end

    def dap_down(_args = [])
      dap_select_frame((@dap_frame_index || 0) - 1, 'no inner frame')
    end

    def dap_select_frame(index, out_of_range)
      if @dap_stack.nil?
        body = dap_stack_trace
        return if body.nil?

        @dap_stack = body['stackFrames']
      end
      if index < 0 || index >= @dap_stack.size
        dap_output out_of_range
        return
      end

      @dap_frame_index = index
      frame = @dap_stack[index]
      @dap_frame_id = frame['id']
      dap_show_frame_position(frame)
      dap_output dap_frame_line(frame, index, true)
    end

    # The body of a stackTrace response for the stopped thread (all frames without levels), or nil
    # after saying why there is none.
    def dap_stack_trace(levels = nil)
      if @dap_thread_id.nil?
        dap_output 'no stack (the debuggee has not stopped)'
        return nil
      end

      arguments = { 'threadId' => @dap_thread_id }
      arguments['levels'] = levels unless levels.nil?
      body = nil
      @dap_client.stackTrace(arguments) do |res|
        @logger.info JSON.generate(res)
        if res['success']
          body = res['body']
        else
          dap_output "[Error] stackTrace: #{dap_error_reason(res)}"
        end
      end
      if !body.nil? && body['stackFrames'].empty?
        dap_output 'no stack'
        return nil
      end
      body
    end

    def dap_more_frames?(body, levels)
      return body['totalFrames'] > levels unless body['totalFrames'].nil?

      body['stackFrames'].size >= levels
    end

    # A frame number or a count typed by the user, nil when it is not one.
    def dap_frame_number(text)
      number = text.to_i
      number >= 0 && number.to_s == text ? number : nil
    end

    def dap_breakpoint(args = [])
      return if args == []

      bp_str = args[0]
      if bp_str.index(':').nil?
        @dap_client.add_function_breakpoint(bp_str)
      else
        source = DAP::Type::Source.new(bp_str.split(':')[0])
        line = bp_str.split(':')[1].to_i
        @dap_client.add_breakpoint(source.path, line)
        #        bp = DAP::Type::SourceBreakpoint.new(bp_str.split(':')[1].to_i)
        #        @dap_client.setBreakpoints({ 'source' => source, 'breakpoints' => [bp] })
      end
    end

    def dap_delete_breakpoint(_args = [])
      @frame.edit_win_list.each do |win|
        win.sci.sci_marker_delete_all(Mrbmacs::MARKERN_BREAKPOINT)
      end
      @frame.refresh_all
      @dap_client.delete_all_function_breakpoints
      @dap_client.delete_all_source_breakpoints
    end

    def dap_scopes(_args = [])
      @dap_client.scopes({ 'frameId' => @dap_frame_id }) unless @dap_frame_id.nil?
    end

    def dap_evaluate(args = [])
      return if args == []

      expression = args.join(' ')
      @dap_client.evaluate({ 'expression' => expression, 'frameId' => @dap_frame_id })
    end

    def dap_variables(args = [])
      return if args == []

      @dap_client.variables({ 'variablesReference' => args[0].to_i })
    end

    # The names p can show in the selected frame, for completion. They are read once per frame and
    # kept until the debuggee runs on (the proxy asks the debuggee once for each mruby variable).
    def dap_variable_names
      return [] if @dap_client.nil? || @dap_frame_id.nil?

      @dap_variable_names ||= {}
      # a failure (nil) is not kept
      @dap_variable_names[@dap_frame_id] ||= dap_read_variable_names(@dap_frame_id)
      @dap_variable_names[@dap_frame_id] || []
    end

    # nil when the frame has no variables. Nothing is printed: the buffer holds the line being typed.
    def dap_read_variable_names(frame_id)
      names = nil
      @dap_client.scopes({ 'frameId' => frame_id }) do |scopes_res|
        next if scopes_res['success'] == false

        names = []
        scopes_res['body']['scopes'].each do |scope|
          # register groups ('General Purpose Registers') are not names to give to p
          next if scope['presentationHint'] == 'registers'

          @dap_client.variables({ 'variablesReference' => scope['variablesReference'] }) do |vars_res|
            next if vars_res['success'] == false

            vars_res['body']['variables'].each { |var| names << var['name'] }
          end
        end
      end
      names.nil? ? nil : names.uniq.sort
    end

    def dap_p(args = [])
      return if args == []

      if @dap_frame_id.nil?
        dap_output '[Error] p: no frame selected'
        return
      end

      name = args[0]
      found = false
      searched = false # every scope of the frame was looked at
      @dap_client.scopes({ 'frameId' => @dap_frame_id }) do |scopes_res|
        if scopes_res['success'] == false
          # e.g. a frame that has no variables
          dap_output "[Error] scopes: #{dap_error_reason(scopes_res)}"
          next
        end

        searched = true
        scopes_res['body']['scopes'].each do |scope|
          @dap_client.variables({ 'variablesReference' => scope['variablesReference'] }) do |vars_res|
            if vars_res['success'] == false
              dap_output "[Error] variables: #{dap_error_reason(vars_res)}"
              searched = false
              next
            end

            vars_res['body']['variables'].each do |var|
              next unless var['name'] == name

              found = true
              dap_output dap_variable_text(var)
            end
          end
        end
      end
      # not said when a scope could not be read: the variable may be there
      dap_output "[Error] p: no variable '#{name}' in the selected frame" if searched && !found
    end

    # Prints every local variable of the selected frame.
    def dap_locals(_args = [])
      if @dap_frame_id.nil?
        dap_output '[Error] locals: no frame selected'
        return
      end

      @dap_client.scopes({ 'frameId' => @dap_frame_id }) do |scopes_res|
        if scopes_res['success'] == false
          # e.g. a frame that has no variables
          dap_output "[Error] scopes: #{dap_error_reason(scopes_res)}"
          next
        end

        scope = scopes_res['body']['scopes'].find { |s| s['presentationHint'] == 'locals' }
        if scope.nil?
          dap_output 'no local variables'
          next
        end

        @dap_client.variables({ 'variablesReference' => scope['variablesReference'] }) do |vars_res|
          if vars_res['success'] == false
            dap_output "[Error] variables: #{dap_error_reason(vars_res)}"
            next
          end

          vars = vars_res['body']['variables']
          dap_output 'no local variables' if vars.empty?
          vars.each { |var| dap_output dap_variable_text(var) }
        end
      end
    end

    def dap_variable_text(var)
      type = var['type'].nil? ? '' : " (#{var['type']})" # DAP leaves the type optional
      "#{var['name']} = #{var['value']}#{type}"
    end

    def dap_show(args = [])
      return if args == []

      @frame.view_win.sci_newline
      if 'capabilities'.start_with? args[0]
        @dap_client.adapter_capabilities.each do |key, value|
          dap_output "#{key}: #{value}"
        end
      end
    end

    def dap_no_session?
      return false unless @dap_client.nil?

      dap_output DapMode::NO_SESSION_MESSAGE
      true
    end

    def dap_capability?(name)
      !@dap_client.nil? && @dap_client.adapter_capabilities[name] == true
    end

    # The terminate request: asks the debuggee to shut down. The session goes on until disconnect.
    def dap_terminate(_args = [])
      return if dap_no_session?

      unless dap_capability?('supportsTerminateRequest')
        dap_output 'terminate is not supported by the debug adapter (use disconnect or quit)'
        return
      end
      @dap_client.terminate
    end

    def dap_modules(_args = [])
      dap_output 'Not implemented'
    end

    # The disconnect request ends the session. By default the adapter terminates a debuggee it has
    # launched and leaves one it has attached to.
    def dap_disconnect(_args = [])
      return if dap_no_session?

      dap_end_session({})
    end

    # Not a DAP request: disconnect and leave the debuggee running (terminateDebuggee: false).
    def dap_detach(_args = [])
      return if dap_no_session?

      unless dap_capability?('supportTerminateDebuggee')
        dap_output 'detach is not supported by the debug adapter (supportTerminateDebuggee)'
        return
      end
      dap_end_session({ 'terminateDebuggee' => false })
    end

    # Not a DAP request: Stop of the session. A graceful terminate first when the adapter supports it,
    # then disconnect, which leaves an attached debuggee alone.
    def dap_quit(_args = [])
      return if dap_no_session?

      dap_request_graceful_terminate if dap_capability?('supportsTerminateRequest')
      dap_end_session({})
    end

    def dap_request_graceful_terminate
      @dap_client.send_request('terminate', {}) do |response|
        @logger.info "terminate: #{response['success'] == false ? response['message'] : 'accepted'}"
      end
    rescue EOFError
      @logger.info 'EOF before the terminate response'
    end

    # The adapter shuts itself down after the disconnect, so it may close the connection before the
    # response arrives: that counts as disconnected too.
    def dap_end_session(arguments)
      done = false
      begin
        @dap_client.send_request('disconnect', arguments) do |response|
          done = true
          dap_output(response['success'] == false ? "[Disconnect] #{response['message']}" : '[Disconnected]')
        end
      rescue EOFError
        @logger.info 'EOF before the disconnect response'
      end
      dap_output '[Disconnected]' unless done
      dap_stop_adapter
      dap_session_ended('[Session ended]')
    end

    def dap_help(_args = [])
      grouped = DapMode::DAP_COMMAND_MAP.keys.group_by do |c|
        handler = DapMode::DAP_COMMAND_MAP[c][0]
        handler || c
      end

      labels = grouped.values.map { |commands| commands.join(' | ') }
      max_len = labels.map(&:length).max

      grouped.each_value do |commands|
        label = commands.join(' | ')
        help = DapMode::DAP_COMMAND_MAP[commands.first][1]

        tmp_str = "#{label}#{' ' * (max_len - label.length)} -- #{help}\n"
        @frame.view_win.sci_append_text(tmp_str.length, tmp_str)
      end
    end

    def dap_helpX(_args = [])
      commands = DapMode::DAP_COMMAND_MAP.keys
      max_len = commands.max_by(&:length).length
      commands.each do |c|
        tmp_str = "#{c}#{' ' * (max_len - c.length)} -- #{DapMode::DAP_COMMAND_MAP[c][1]}\n"
        @frame.view_win.sci_append_text(tmp_str.length, tmp_str)
      end
    end
  end
end
