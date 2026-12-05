module Mrbmacs
  class DapTestLogger
    attr_reader :messages

    def initialize
      @messages = []
    end

    def info(message)
      @messages << message
    end
  end

  class DapTestClient
    attr_accessor :adapter_capabilities, :message, :stack_trace_response, :on_timeout, :on_pending,
                  :responses, :eof_commands, :io
    attr_reader :calls, :source_breakpoints

    def initialize
      @adapter_capabilities = {}
      @calls = []
      @source_breakpoints = {}
      @responses = {}
      @eof_commands = []
    end

    # a synchronous request: the response of the command comes from responses, EOF from eof_commands
    def send_request(command, arguments = {})
      @calls << [:send_request, command, arguments]
      raise EOFError if @eof_commands.include?(command)

      response = @responses[command] || { 'success' => true }
      yield response if block_given?
    end

    def terminate
      @calls << [:terminate]
    end

    def stop_adapter
      @calls << [:stop_adapter]
    end

    def launch(arguments)
      @calls << [:launch, arguments]
    end

    def attach(arguments)
      @calls << [:attach, arguments]
    end

    def restart(arguments)
      @calls << [:restart, arguments]
    end

    def configurationDone
      @calls << [:configurationDone]
    end

    def initialized
      @calls << [:initialized]
    end

    def add_function_breakpoint(name)
      @calls << [:add_function_breakpoint, name]
    end

    def delete_all_function_breakpoints
      @calls << [:delete_all_function_breakpoints]
    end

    def delete_all_source_breakpoints
      @calls << [:delete_all_source_breakpoints]
    end

    def update_adapter_capabilities(capabilities)
      @calls << [:update_adapter_capabilities, capabilities]
      @adapter_capabilities.merge!(capabilities)
    end

    def stackTrace(arguments)
      @calls << [:stackTrace, arguments]
      yield @stack_trace_response
    end

    def poll_message
      @message
    end

    def wait_message
      @message
    end
  end

  class DapTestApplication < Application
    attr_reader :outputs, :prompt_count, :stop_count, :shown_position, :statuses
    attr_accessor :dap_last_event

    def initialize
      @outputs = []
      @prompt_count = 0
      @stop_count = 0
      @logger = DapTestLogger.new
    end

    def logger
      @logger
    end

    def dap_output(message)
      @outputs << message
    end

    def dap_prompt
      @prompt_count += 1
    end

    def dap_stop_adapter
      @stop_count += 1
    end

    def dap_show_current_pos(path, line)
      @shown_position = [path, line]
    end

    def dap_set_status(status)
      @statuses = [] if @statuses.nil?
      @statuses << status
    end
  end
end

def setup_dap_test_application
  app = Mrbmacs::DapTestApplication.new
  client = Mrbmacs::DapTestClient.new
  app.dap_client = client
  [app, client]
end

# an edit window that only records what happens to its current-position marker
class DapMarkerWindowForTest
  attr_reader :deleted_markers, :refresh_count

  def initialize
    @deleted_markers = []
    @refresh_count = 0
  end

  def sci
    self
  end

  def sci_marker_delete_all(marker)
    @deleted_markers << marker
  end

  def refresh
    @refresh_count += 1
  end
end

class DapMarkerFrameForTest
  attr_reader :edit_win_list

  def initialize(*windows)
    @edit_win_list = windows
  end
end

module Mrbmacs
  # counts the clearing of the current-position arrow instead of touching windows
  class DapClearCountApplication < DapTestApplication
    attr_reader :clear_count

    def dap_clear_current_position
      @clear_count = (@clear_count || 0) + 1
    end
  end

  # the real dap_stop_adapter, with the parts that need a frame replaced
  class DapStopAdapterTestApplication < Application
    attr_reader :deleted_io, :order

    def initialize
      @order = []
    end

    def dap_clear_current_position
      @order << :clear
    end

    def del_io_read_event(io)
      @order << :del_io
      @deleted_io = io
    end
  end
end

module Mrbmacs
  # counts the commands that would be run, to see which ones the session check lets through
  class DapRunCommandTestApplication < DapTestApplication
    attr_reader :help_count

    def dap_help(_args = [])
      @help_count = (@help_count || 0) + 1
    end
  end

  # the real dap_prompt, with the insertion of the prompt replaced by a counter
  class DapPromptTestApplication < Application
    attr_reader :inserted_count, :statuses
    attr_accessor :dap_last_event

    def initialize
    end

    def dap_insert_prompt
      @inserted_count = (@inserted_count || 0) + 1
    end

    def dap_set_status(status)
      @statuses = [] if @statuses.nil?
      @statuses << status
    end
  end
end
