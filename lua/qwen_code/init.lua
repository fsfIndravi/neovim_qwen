local M = {}

-- Configuration options
local config = {
  qwen_cli_path = "qwen",
  chat_branches = {},
  current_branch = "main",
  invisible_mode = false, -- New option for invisible mode
  chat_history = {}, -- Track chat history
  chat_buffer = nil, -- Buffer for custom chat UI
  input_buffer = nil, -- Buffer for input in invisible mode
}

-- Function to execute Qwen CLI command
local function execute_qwen_cmd(cmd, callback)
  -- Split the command to check if the first part (executable) exists
  local cmd_parts = vim.split(cmd, " ")
  local executable = cmd_parts[1]
  
  -- Check if the executable exists (cross-platform)
  if vim.fn.executable(executable) ~= 1 then
    vim.notify("Qwen CLI executable not found: " .. executable .. ". Please install the qwen CLI or configure the correct path.", vim.log.levels.ERROR)
    return nil
  end

  local handle = io.popen(cmd)
  if handle then
    local result = handle:read("*a")
    handle:close()
    if callback then
      callback(result)
    end
    return result
  else
    vim.notify("Failed to execute Qwen CLI command: " .. cmd, vim.log.levels.ERROR)
    return nil
  end
end

-- Function to execute Qwen CLI command asynchronously
local function execute_qwen_cmd_async(cmd, callback)
  -- Split the command to check if the first part (executable) exists
  local cmd_parts = vim.split(cmd, " ")
  local executable = cmd_parts[1]
  
  -- Check if the executable exists (cross-platform)
  local success = false
  if vim.fn.executable(executable) == 1 then
    success = true
  end
  
  if not success then
    vim.notify("Qwen CLI executable not found: " .. executable .. ". Please install the qwen CLI or configure the correct path.", vim.log.levels.ERROR)
    return
  end

  vim.system({cmd}, {text = true}, function(obj)
    if obj.code == 0 then
      if callback then
        callback(obj.stdout)
      end
    else
      vim.notify("Qwen CLI command failed: " .. cmd .. "\nError: " .. (obj.stderr or "Unknown error"), vim.log.levels.ERROR)
    end
  end)
end

-- Function to view file diffs
function M.view_diffs()
  execute_qwen_cmd_async(config.qwen_cli_path .. " diff", function(output)
    if output and output ~= "" then
      local diff_lines = vim.split(output, "\n")
      vim.cmd("botright new")
      vim.api.nvim_buf_set_option(0, "buftype", "nofile")
      vim.api.nvim_buf_set_option(0, "bufhidden", "hide")
      vim.api.nvim_buf_set_option(0, "swapfile", false)
      vim.api.nvim_buf_set_lines(0, 0, -1, false, diff_lines)
      vim.api.nvim_buf_set_option(0, "modifiable", false)
      vim.api.nvim_buf_set_option(0, "filetype", "diff")
      vim.cmd("setlocal nowrap")
      vim.cmd("normal! gg")
    else
      vim.notify("No differences found", vim.log.levels.INFO)
    end
  end)
end

-- Function to create a checkpoint
function M.create_checkpoint(name)
  local checkpoint_name = name or os.date("checkpoint_%Y%m%d_%H%M%S")
  execute_qwen_cmd_async(config.qwen_cli_path .. " checkpoint create " .. checkpoint_name, function(output)
    vim.notify("Checkpoint created: " .. checkpoint_name, vim.log.levels.INFO)
  end)
end

-- Function to restore from a checkpoint
function M.restore_checkpoint(name)
  if not name or name == "" then
    vim.ui.select(M.list_checkpoints(), {
      prompt = "Select checkpoint to restore:",
    }, function(choice)
      if choice then
        execute_qwen_cmd_async(config.qwen_cli_path .. " checkpoint restore " .. choice, function(output)
          vim.notify("Restored from checkpoint: " .. choice, vim.log.levels.INFO)
        end)
      end
    end)
    return
  end
  
  execute_qwen_cmd_async(config.qwen_cli_path .. " checkpoint restore " .. name, function(output)
    vim.notify("Restored from checkpoint: " .. name, vim.log.levels.INFO)
  end)
end

-- Function to list available checkpoints
function M.list_checkpoints()
  local output = execute_qwen_cmd(config.qwen_cli_path .. " checkpoint list")
  if output then
    local checkpoints = {}
    for line in output:gmatch("[^\r\n]+") do
      if line ~= "" then
        table.insert(checkpoints, vim.trim(line))
      end
    end
    return checkpoints
  end
  return {}
end

-- Function to send visual selection to Qwen prompt with user edits
function M.send_visual_selection_to_qwen()
  -- Save current visual selection
  local start_pos = vim.fn.getpos("'<")
  local end_pos = vim.fn.getpos("'>")
  local start_line = start_pos[2]
  local start_col = start_pos[3]
  local end_line = end_pos[2]
  local end_col = end_pos[3]

  -- Get the selected text
  local lines = vim.fn.getline(start_line, end_line)
  if #lines == 1 then
    -- Single line selection
    lines[1] = string.sub(lines[1], start_col, end_col)
  else
    -- Multi-line selection
    lines[1] = string.sub(lines[1], start_col)
    lines[#lines] = string.sub(lines[#lines], 1, end_col)
  end

  local selected_text = table.concat(lines, "\n")

  -- Create a scratch buffer for the user to edit
  vim.cmd("botright new")
  vim.api.nvim_buf_set_option(0, "buftype", "nofile")
  vim.api.nvim_buf_set_option(0, "bufhidden", "hide")
  vim.api.nvim_buf_set_option(0, "swapfile", false)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(selected_text, "\n"))
  vim.api.nvim_buf_set_option(0, "filetype", "markdown")
  vim.api.nvim_buf_set_option(0, "modifiable", true)

  -- Set up a command to send the edited content to qwen
  vim.api.nvim_buf_create_user_command(0, "SendToQwen", function()
    local edited_lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local edited_text = table.concat(edited_lines, "\n")
    
    -- Close the scratch buffer
    vim.cmd("bd!")
    
    -- Open a new terminal to run qwen with the content
    vim.cmd("botright terminal")
    local current_buf = vim.api.nvim_get_current_buf()
    vim.fn.chansend(vim.api.nvim_buf_get_option(current_buf, 'channel'), 
      config.qwen_cli_path .. " prompt '" .. edited_text:gsub("'", "'\"'\"'") .. "'\n")
  end, {})

  -- Add instructions
  vim.api.nvim_buf_set_lines(0, 0, 0, false, {"Edit the content below and then run :SendToQwen"})
end

-- Function to branch current Qwen chat
function M.branch_chat(name)
  local branch_name = name or os.date("branch_%Y%m%d_%H%M%S")
  
  -- Store the current branch state before creating a new one
  local previous_branch = config.current_branch
  local previous_branch_data = config.chat_branches[previous_branch]
  
  -- Store the current chat context
  config.chat_branches[branch_name] = {
    name = branch_name,
    timestamp = os.time(),
    parent_branch = previous_branch, -- Track which branch this was created from
    previous_branch_data = previous_branch_data  -- Store the previous branch's data
  }
  
  config.current_branch = branch_name
  vim.notify("Created and switched to chat branch: " .. branch_name, vim.log.levels.INFO)
end

-- Function to list available chat branches
function M.list_chat_branches()
  local branches = {}
  for name, _ in pairs(config.chat_branches) do
    table.insert(branches, name)
  end
  return branches
end

-- Function to switch to a different chat branch
function M.switch_chat_branch(name)
  if not name or name == "" then
    local branches = M.list_chat_branches()
    if #branches == 0 then
      vim.notify("No chat branches available", vim.log.levels.INFO)
      return
    end
    
    vim.ui.select(branches, {
      prompt = "Select chat branch to switch to:",
    }, function(choice)
      if choice then
        -- Store the current branch state before switching
        local previous_branch = config.current_branch
        local previous_branch_data = config.chat_branches[previous_branch]
        
        -- Update the branch data to include where we're coming from
        if config.chat_branches[choice] then
          config.chat_branches[choice].previous_branch = previous_branch
          config.chat_branches[choice].previous_branch_data = previous_branch_data
        end
        
        config.current_branch = choice
        vim.notify("Switched to chat branch: " .. choice, vim.log.levels.INFO)
      end
    end)
    return
  end
  
  if config.chat_branches[name] then
    -- Store the current branch state before switching
    local previous_branch = config.current_branch
    local previous_branch_data = config.chat_branches[previous_branch]
    
    -- Update the target branch data to include where we're coming from
    config.chat_branches[name].previous_branch = previous_branch
    config.chat_branches[name].previous_branch_data = previous_branch_data
    
    config.current_branch = name
    vim.notify("Switched to chat branch: " .. name, vim.log.levels.INFO)
  else
    vim.notify("Chat branch '" .. name .. "' does not exist", vim.log.levels.WARN)
  end
end

-- Function to merge a branch into the current branch
function M.merge_chat_branch(from_branch, to_branch)
  to_branch = to_branch or config.current_branch
  if not config.chat_branches[from_branch] then
    vim.notify("Source branch '" .. from_branch .. "' does not exist", vim.log.levels.WARN)
    return
  end
  
  -- In a real implementation, this would merge the chat history
  vim.notify("Merged branch '" .. from_branch .. "' into '" .. to_branch .. "'", vim.log.levels.INFO)
end

-- Function to select a branch (alias for switch with better naming)
function M.select_branch()
  local branches = M.list_chat_branches()
  if #branches == 0 then
    vim.notify("No chat branches available", vim.log.levels.INFO)
    return
  end
  
  vim.ui.select(branches, {
    prompt = "Select chat branch to switch to:",
  }, function(choice)
    if choice then
      -- Store the current branch state before switching
      local previous_branch = config.current_branch
      local previous_branch_data = config.chat_branches[previous_branch]
      
      -- Update the target branch data to include where we're coming from
      if config.chat_branches[choice] then
        config.chat_branches[choice].previous_branch = previous_branch
        config.chat_branches[choice].previous_branch_data = previous_branch_data
      end
      
      config.current_branch = choice
      vim.notify("Switched to chat branch: " .. choice, vim.log.levels.INFO)
    end
  end)
end

-- Function to create a branch from a specific checkpoint
function M.branch_from_checkpoint(checkpoint_name)
  if not checkpoint_name or checkpoint_name == "" then
    local checkpoints = M.list_checkpoints()
    if #checkpoints == 0 then
      vim.notify("No checkpoints available to branch from", vim.log.levels.INFO)
      return
    end
    
    vim.ui.select(checkpoints, {
      prompt = "Select checkpoint to branch from:",
    }, function(choice)
      if choice then
        local branch_name = choice .. "_" .. os.date("%H%M%S")
        M.create_checkpoint_and_branch(choice, branch_name)
      end
    end)
    return
  end
  
  -- Validate that the checkpoint exists
  local checkpoints = M.list_checkpoints()
  local checkpoint_exists = false
  for _, cp in ipairs(checkpoints) do
    if cp == checkpoint_name then
      checkpoint_exists = true
      break
    end
  end
  
  if not checkpoint_exists then
    vim.notify("Checkpoint '" .. checkpoint_name .. "' does not exist", vim.log.levels.WARN)
    return
  end
  
  -- Create a branch based on the checkpoint name
  local branch_name = checkpoint_name .. "_" .. os.date("%H%M%S")
  M.create_checkpoint_and_branch(checkpoint_name, branch_name)
end

-- Function to create a checkpoint and branch from it
function M.create_checkpoint_and_branch(checkpoint_name, branch_name)
  -- Store the current branch state before switching
  local previous_branch = config.current_branch
  local previous_branch_data = config.chat_branches[previous_branch]
  
  -- In a real implementation, this would restore the checkpoint, 
  -- create a new branch, and potentially save the chat history at that point
  execute_qwen_cmd_async(config.qwen_cli_path .. " checkpoint restore " .. checkpoint_name, function(output)
    if output and not string.find(output, "error") then
      -- Store the previous branch information in the new branch data
      config.chat_branches[branch_name] = {
        name = branch_name,
        timestamp = os.time(),
        parent_checkpoint = checkpoint_name,
        parent_branch = previous_branch,
        previous_branch_data = previous_branch_data  -- Store the previous branch's data
      }
      
      config.current_branch = branch_name
      vim.notify("Created branch '" .. branch_name .. "' from checkpoint '" .. checkpoint_name .. "'", vim.log.levels.INFO)
    else
      vim.notify("Failed to restore from checkpoint '" .. checkpoint_name .. "'", vim.log.levels.ERROR)
    end
  end)
end

-- Function to create custom chat buffer UI
local function create_custom_chat_buffer()
  if config.chat_buffer and vim.api.nvim_buf_is_valid(config.chat_buffer) then
    -- If buffer exists, just show it
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_get_buf(win) == config.chat_buffer then
        vim.api.nvim_set_current_win(win)
        return
      end
    end
    -- Buffer exists but not visible, open it in a new window
    vim.cmd("botright split")
    vim.api.nvim_win_set_buf(0, config.chat_buffer)
    return
  end
  
  -- Create new buffer
  config.chat_buffer = vim.api.nvim_create_buf(false, true) -- not listed, scratch
  
  vim.api.nvim_buf_set_option(config.chat_buffer, "buftype", "nofile")
  vim.api.nvim_buf_set_option(config.chat_buffer, "bufhidden", "hide")
  vim.api.nvim_buf_set_option(config.chat_buffer, "swapfile", false)
  vim.api.nvim_buf_set_option(config.chat_buffer, "modifiable", true)
  vim.api.nvim_buf_set_option(config.chat_buffer, "filetype", "qwen_chat")
  
  -- Open in a new window
  vim.cmd("botright vnew")
  vim.api.nvim_win_set_buf(0, config.chat_buffer)
  vim.cmd("setlocal wrap")
  vim.cmd("setlocal linebreak")
  vim.cmd("setlocal nospell")
  
  -- Add buffer mappings
  vim.api.nvim_buf_set_keymap(config.chat_buffer, 'n', 'q', '<Cmd>close<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Close Qwen chat window"
  })
  
  -- Display initial chat history if any
  M.display_chat_history()
end

-- Function to display chat history in custom buffer
function M.display_chat_history()
  if not config.chat_buffer or not vim.api.nvim_buf_is_valid(config.chat_buffer) then
    return
  end
  
  -- Clear buffer
  local lines = {}
  table.insert(lines, "# Qwen Chat - Branch: " .. config.current_branch)
  table.insert(lines, "")
  
  -- Display chat history
  for _, entry in ipairs(config.chat_history) do
    table.insert(lines, "> " .. entry.prompt)
    table.insert(lines, "")
    table.insert(lines, entry.response)
    table.insert(lines, "")
    table.insert(lines, "---")
    table.insert(lines, "")
  end
  
  vim.api.nvim_buf_set_option(config.chat_buffer, "modifiable", true)
  vim.api.nvim_buf_set_lines(config.chat_buffer, 0, -1, false, lines)
  vim.api.nvim_buf_set_option(config.chat_buffer, "modifiable", false)
  
  -- Scroll to bottom
  vim.api.nvim_win_set_cursor(0, {#lines, 0})
end

-- Function to add message to chat history
local function add_to_chat_history(prompt, response)
  local entry = {
    prompt = prompt,
    response = response or "Processing...",
    timestamp = os.date('%Y-%m-%d %H:%M:%S')
  }
  
  table.insert(config.chat_history, entry)
  
  -- Update the chat buffer if it exists
  if config.chat_buffer and vim.api.nvim_buf_is_valid(config.chat_buffer) then
    M.display_chat_history()
  end
end

-- Function to create input buffer for invisible mode
local function create_input_buffer()
  if config.input_buffer and vim.api.nvim_buf_is_valid(config.input_buffer) then
    -- If buffer exists, just show it
    vim.api.nvim_buf_set_option(config.input_buffer, "modifiable", true)
    vim.api.nvim_buf_set_lines(config.input_buffer, 0, -1, false, {""})
    vim.api.nvim_buf_set_option(config.input_buffer, "modifiable", false)
    vim.api.nvim_set_current_buf(config.input_buffer)
    vim.cmd("startinsert")
    return
  end
  
  -- Create new input buffer
  config.input_buffer = vim.api.nvim_create_buf(false, true) -- not listed, scratch
  
  vim.api.nvim_buf_set_option(config.input_buffer, "buftype", "prompt")
  vim.api.nvim_buf_set_option(config.input_buffer, "bufhidden", "wipe")
  vim.api.nvim_buf_set_option(config.input_buffer, "swapfile", false)
  vim.api.nvim_buf_set_option(config.input_buffer, "filetype", "qwen_input")
  
  -- Set up command to submit the prompt
  vim.api.nvim_buf_create_user_command(config.input_buffer, "SubmitPrompt", function()
    local lines = vim.api.nvim_buf_get_lines(config.input_buffer, 0, -1, false)
    local prompt = table.concat(lines, "\n"):gsub("^%s+", ""):gsub("%s+$", "") -- trim whitespace
    if prompt ~= "" then
      M.send_prompt_invisible(prompt)
      vim.cmd("bdelete!")
    end
  end, {})
  
  -- Set Enter to submit and Esc to close
  vim.api.nvim_buf_set_keymap(config.input_buffer, 'i', '<CR>', '<C-o>:SubmitPrompt<CR>', {
    nowait = true,
    noremap = true,
    silent = true
  })
  
  vim.api.nvim_buf_set_keymap(config.input_buffer, 'n', '<CR>', ':SubmitPrompt<CR>', {
    nowait = true,
    noremap = true,
    silent = true
  })
  
  vim.api.nvim_buf_set_keymap(config.input_buffer, 'n', '<Esc>', ':bdelete!<CR>', {
    nowait = true,
    noremap = true,
    silent = true
  })
  
  vim.api.nvim_buf_set_lines(config.input_buffer, 0, -1, false, {""})
  vim.cmd("botright 10split")
  vim.api.nvim_win_set_buf(0, config.input_buffer)
  vim.cmd("startinsert")
end

-- Function to send prompt in invisible mode
function M.send_prompt_invisible(prompt)
  -- Add user prompt to history with temporary response
  add_to_chat_history(prompt, "Processing...")
  
  -- Execute the qwen CLI prompt command asynchronously
  local cmd = string.format("%s prompt '%s'", config.qwen_cli_path, prompt:gsub("'", "'\"'\"'"))
  execute_qwen_cmd_async(cmd, function(output)
    -- Update the last entry in chat history with the actual response
    if #config.chat_history > 0 then
      config.chat_history[#config.chat_history].response = output or "No response received"
      M.display_chat_history()
    end
  end)
end

-- Function to toggle invisible mode chat UI
function M.toggle_invisible_chat()
  if config.invisible_mode then
    create_custom_chat_buffer()
  else
    -- Close any existing chat buffer
    if config.chat_buffer and vim.api.nvim_buf_is_valid(config.chat_buffer) then
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        if vim.api.nvim_win_get_buf(win) == config.chat_buffer then
          vim.api.nvim_win_close(win, true)
        end
      end
    end
    M.toggle_qwen_chat() -- Use traditional terminal method
  end
end

-- Function to open input for invisible mode (for sending prompts)
function M.open_invisible_input()
  if config.invisible_mode then
    create_input_buffer()
  else
    vim.notify("Invisible mode is not enabled. Use :QwenSetup with invisible_mode=true", vim.log.levels.WARN)
  end
end

-- Function to toggle terminal window with Qwen chat
local qwen_terminal_buf = nil

function M.toggle_qwen_chat()
  if config.invisible_mode then
    M.toggle_invisible_chat()
  else
    -- Find and close any existing Qwen chat terminals first to ensure fresh interface
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_option(buf, 'buftype') == 'terminal' then
        -- Check if this buffer was marked as our Qwen chat terminal
        local success, is_qwen_chat = pcall(function()
          return vim.api.nvim_buf_get_var(buf, "is_qwen_chat")
        end)
        
        if success and is_qwen_chat then
          -- Close any windows showing this buffer
          for _, win in ipairs(vim.api.nvim_list_wins()) do
            if vim.api.nvim_win_get_buf(win) == buf then
              vim.api.nvim_win_close(win, true)
            end
          end
          -- Delete the buffer to ensure we get a fresh terminal
          pcall(vim.api.nvim_buf_delete, buf, {force = true})
        end
      end
    end

    -- Create a new terminal window to ensure fresh Qwen chat interface
    vim.cmd("botright terminal")
    
    -- Get the current buffer (which should be the new terminal)
    qwen_terminal_buf = vim.api.nvim_get_current_buf()
    
    -- Send the qwen chat command to the terminal
    local chat_cmd = config.qwen_cli_path .. " chat\n"
    vim.fn.chansend(vim.api.nvim_buf_get_option(qwen_terminal_buf, 'channel'), chat_cmd)
    
    -- Set buffer options to make it behave properly as a terminal
    vim.api.nvim_buf_set_option(qwen_terminal_buf, "buftype", "terminal")
    vim.api.nvim_buf_set_option(qwen_terminal_buf, "bufhidden", "hide")
    -- Mark this buffer as our Qwen chat terminal by setting a custom variable
    vim.api.nvim_buf_set_var(qwen_terminal_buf, "is_qwen_chat", true)
    -- Enter insert mode to ensure terminal receives user input properly for chat
    vim.cmd("startinsert")
  end
end

-- Setup function to configure the plugin
function M.setup(opts)
  opts = opts or {}
  config.qwen_cli_path = opts.qwen_cli_path or config.qwen_cli_path
  config.invisible_mode = opts.invisible_mode or config.invisible_mode
  
  -- Set up default keymaps if not disabled
  if opts.disable_keymaps ~= true then
    vim.keymap.set("n", "<leader>qd", M.view_diffs, { desc = "Qwen Code: View file diffs" })
    vim.keymap.set("n", "<leader>qc", M.create_checkpoint, { desc = "Qwen Code: Create checkpoint" })
    vim.keymap.set("n", "<leader>qr", M.restore_checkpoint, { desc = "Qwen Code: Restore checkpoint" })
    vim.keymap.set("v", "<leader>qp", M.send_visual_selection_to_qwen, { desc = "Qwen Code: Send visual selection to Qwen" })
    vim.keymap.set("n", "<leader>qb", M.branch_chat, { desc = "Qwen Code: Branch current chat" })
    vim.keymap.set("n", "<leader>qs", M.switch_chat_branch, { desc = "Qwen Code: Switch chat branch" })
    vim.keymap.set("n", "<leader>qt", M.toggle_qwen_chat, { desc = "Qwen Code: Toggle Qwen chat" })
    
    -- Add keymaps for invisible mode if enabled
    if config.invisible_mode then
      vim.keymap.set("n", "<leader>qo", M.open_invisible_input, { desc = "Qwen Code: Open invisible input" })
    end
  end
  
  -- Set up commands
  vim.api.nvim_create_user_command("QwenDiff", M.view_diffs, {})
  vim.api.nvim_create_user_command("QwenCheckpoint", function(opts)
    if opts.args == "" then
      M.create_checkpoint()
    else
      M.create_checkpoint(opts.args)
    end
  end, { nargs = "?" })
  vim.api.nvim_create_user_command("QwenRestore", function(opts)
    if opts.args == "" then
      M.restore_checkpoint()
    else
      M.restore_checkpoint(opts.args)
    end
  end, { nargs = "?" })
  vim.api.nvim_create_user_command("QwenBranch", function(opts)
    if opts.args == "" then
      M.branch_chat()
    else
      M.branch_chat(opts.args)
    end
  end, { nargs = "?" })
  vim.api.nvim_create_user_command("QwenBranchFrom", function(opts)
    if opts.args == "" then
      M.branch_from_checkpoint()
    else
      M.branch_from_checkpoint(opts.args)
    end
  end, { nargs = "?" })
  vim.api.nvim_create_user_command("QwenSwitch", function(opts)
    if opts.args == "" then
      M.switch_chat_branch()
    else
      M.switch_chat_branch(opts.args)
    end
  end, { nargs = "?" })
  vim.api.nvim_create_user_command("QwenSelectBranch", function(opts)
    if opts.args == "" then
      M.select_branch()
    else
      M.switch_chat_branch(opts.args)
    end
  end, { nargs = "?" })
  vim.api.nvim_create_user_command("QwenSetup", function(opts)
    if opts.fargs and opts.fargs[1] then
      local mode = opts.fargs[1]
      if mode == "invisible" or mode == "true" then
        config.invisible_mode = true
        vim.notify("Qwen Code: Invisible mode enabled", vim.log.levels.INFO)
      elseif mode == "normal" or mode == "false" then
        config.invisible_mode = false
        vim.notify("Qwen Code: Normal mode enabled", vim.log.levels.INFO)
      end
      
      -- Update keymap for input if invisible mode is enabled
      if config.invisible_mode then
        vim.keymap.set("n", "<leader>qo", M.open_invisible_input, { desc = "Qwen Code: Open invisible input" })
      end
    end
  end, { 
    nargs = "?",
    complete = function(arg, line, pos)
      return { "invisible", "normal", "true", "false" }
    end
  })
  vim.api.nvim_create_user_command("QwenInvisibleInput", M.open_invisible_input, { desc = "Qwen Code: Open invisible input" })
  vim.api.nvim_create_user_command("QwenInvisibleChat", M.toggle_invisible_chat, { desc = "Qwen Code: Toggle invisible chat" })
end

return M