module Mrbmacs
  # DAP response
  class Application
    def dap_output_stacktrace(body)
      indent = ''
      body['stackFrames'].each_with_index do |sf, i|
        if i == 0
          indent = '*'
        else
          indent = ' '
        end
        # dap_output "#{indent}frameId = #{sf['id']}: #{sf['name']} #{sf['source']['path']}:#{sf['line']}"
        dap_output "[Stopped] #{sf['id']}: #{sf['name']} #{dap_frame_location(sf)}"
      end
    end

    # One line of the call stack; * marks the selected frame.
    def dap_frame_line(stackframe, index, selected)
      "#{selected ? '*' : ' '} ##{index}  #{stackframe['name']}  #{dap_frame_location(stackframe)}"
    end

    def dap_show_frame_position(stackframe)
      path = stackframe.dig('source', 'path')
      if path.nil? || stackframe['line'].nil?
        # e.g. a C function without debug information: there is no line to show, only the frame
        dap_clear_current_position
      else
        dap_show_current_pos(path, stackframe['line'] - 1)
      end
    end

    def dap_frame_location(stackframe)
      path = stackframe.dig('source', 'path')
      return '(no source information)' if path.nil?

      "#{path}:#{stackframe['line']}"
    end

    def dap_output_variables_response(message)
      return if message['body'].nil?

      message['body']['variables'].each do |v|
        dap_output "#{v['name']} = #{v['value']} (#{v['type']})"
      end
    end

    def dap_output_breakpoints_response(message)
      dap_mark_all_breakpoints
      bps = message['body']['breakpoints']
      bps.each do |bp|
        if bp.key?('id') && bp.key?('source') && bp.key?('line')
          dap_output("[Breakpoints] #{bp['id']}: #{bp['source']['path']}:#{bp['line']}#{dap_pending_text(bp)}")
        end
      end
    end

    # What to add for a breakpoint the adapter could not set (yet).
    def dap_pending_text(breakpoint)
      return '' unless breakpoint['verified'] == false

      " (pending: #{breakpoint['message'] || 'no matching code found yet'})"
    end

    def dap_output_response(message)
      case message['command']
      when 'setBreakpoints', 'setFunctionBreakpoints'
        dap_output_breakpoints_response(message)
      when 'variables'
        dap_output_variables_response(message)
      when 'continue'
        # none
      else
        # dap_output(message['body']) unless message['body'].nil?
        @logger.info message['body']
      end
    end

    # Why a request failed, as one line: the text for the user (body.error.format, with its {name}
    # placeholders filled), else the short message. The whole response is in the log
    # (dap_process_message).
    def dap_error_reason(message)
      error = message.dig('body', 'error') || {}
      text = error['format']
      text = message['message'] if text.nil? || text.empty?
      text = text.to_s
      (error['variables'] || {}).each do |name, value|
        text = text.gsub("{#{name}}") { value.to_s }
      end
      reason = text.split("\n").reject(&:empty?).join(' ')
      reason.empty? ? 'failed' : reason
    end

    def dap_process_response(message)
     # dap_output JSON.pretty_generate message
      if message['success']
        # dap_output '[response] success'
        dap_output_response(message)
      else
        dap_output "[Error] #{message['command']}: #{dap_error_reason(message)}"
      end
      dap_prompt
    end
  end
end
