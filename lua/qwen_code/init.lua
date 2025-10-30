local M = {}

-- Configuration options
local config = {
  qwen_cli_path = "qwen",
  invisible_mode = false, -- New option for invisible mode
  -- New configuration for multiple chats with persistence
  chats = {}, -- List of chats
  current_chat_id = nil, -- ID of current active chat
  current_branch_id = nil, -- ID of current active branch within chat
  chat_buffers = {}, -- Map of chat IDs to buffer IDs
  branch_buffers = {}, -- Map of branch IDs to buffer IDs
  input_buffer = nil, -- Buffer for input in invisible mode
  chat_selection_buffer = nil, -- Buffer for chat selection
  storage_path = vim.fn.stdpath('data') .. '/qwen_chats.json', -- Path for persistent storage
}

-- Persistent storage functions
local storage = {}

-- Function to save chats to persistent storage
function storage.save_chats()
  local file = io.open(config.storage_path, 'w')
  if file then
    local serialized = vim.fn.json_encode(config.chats)
    file:write(serialized)
    file:close()
    return true
  else
    vim.notify("Failed to save chats to " .. config.storage_path, vim.log.levels.ERROR)
    return false
  end
end

-- Function to load chats from persistent storage
function storage.load_chats()
  local file = io.open(config.storage_path, 'r')
  if file then
    local content = file:read('*a')
    file:close()
    
    if content and content ~= '' then
      local success, data = pcall(vim.fn.json_decode, content)
      if success and data then
        config.chats = data
        return true
      else
        vim.notify("Failed to parse chat data from " .. config.storage_path, vim.log.levels.ERROR)
        return false
      end
    end
  end
  return false
end

-- Function to create a new chat
function storage.create_chat(name)
  local chat_id = os.date("%Y%m%d_%H%M%S") .. "_" .. math.random(1000, 9999)
  local chat_name = name or "Chat " .. os.date("%Y-%m-%d %H:%M:%S")
  
  config.chats[chat_id] = {
    id = chat_id,
    name = chat_name,
    created_at = os.date('%Y-%m-%d %H:%M:%S'),
    history = {}, -- Chat history
    branches = { -- Chat-specific branches
      main = {
        id = "main",
        name = "main",
        history = {},
        created_at = os.date('%Y-%m-%d %H:%M:%S'),
        parent = nil
      }
    },
    current_branch = "main"
  }
  
  config.current_chat_id = chat_id
  storage.save_chats()
  return chat_id
end

-- Function to delete a chat
function storage.delete_chat(chat_id)
  if config.chats[chat_id] then
    config.chats[chat_id] = nil
    if config.current_chat_id == chat_id then
      config.current_chat_id = nil
      -- Set to another chat if available
      for id, _ in pairs(config.chats) do
        config.current_chat_id = id
        break
      end
    end
    storage.save_chats()
    return true
  end
  return false
end

-- Function to get all chat IDs
function storage.get_chat_list()
  local chat_list = {}
  for id, chat in pairs(config.chats) do
    table.insert(chat_list, {id = id, name = chat.name, created_at = chat.created_at})
  end
  return chat_list
end

-- Function to get current chat
function storage.get_current_chat()
  if config.current_chat_id and config.chats[config.current_chat_id] then
    return config.chats[config.current_chat_id]
  end
  return nil
end

-- Function to switch to a chat
function storage.switch_chat(chat_id)
  if config.chats[chat_id] then
    config.current_chat_id = chat_id
    return true
  end
  return false
end

-- Function to add message to current chat
function storage.add_message_to_current_chat(prompt, response)
  local chat = storage.get_current_chat()
  if not chat then
    -- Create a default chat if none exists
    storage.create_chat()
    chat = storage.get_current_chat()
  end
  
  if chat then
    local message = {
      id = os.date("%Y%m%d_%H%M%S") .. "_" .. math.random(1000, 9999),
      prompt = prompt,
      response = response or "Processing...",
      timestamp = os.date('%Y-%m-%d %H:%M:%S'),
      branch = chat.current_branch
    }
    
    table.insert(chat.history, message)
    
    -- Also add to the current branch's history
    if chat.branches[chat.current_branch] then
      table.insert(chat.branches[chat.current_branch].history, message)
    end
    
    storage.save_chats()
    return message.id
  end
  
  return nil
end

-- Function to get current chat history
function storage.get_current_chat_history()
  local chat = storage.get_current_chat()
  if chat then
    if chat.branches[chat.current_branch] then
      return chat.branches[chat.current_branch].history
    else
      return chat.history
    end
  end
  return {}
end

-- Function to create a new branch in current chat
function storage.create_branch_in_current_chat(name)
  local chat = storage.get_current_chat()
  if not chat then return nil end
  
  local branch_name = name or "branch_" .. os.date("%H%M%S")
  local branch_id = os.date("%Y%m%d_%H%M%S") .. "_" .. math.random(1000, 9999)
  
  -- Copy messages from current branch to the new branch
  local source_branch = chat.branches[chat.current_branch] or {history = {}}
  local new_history = {}
  for _, msg in ipairs(source_branch.history) do
    table.insert(new_history, vim.deepcopy(msg))
  end
  
  chat.branches[branch_id] = {
    id = branch_id,
    name = branch_name,
    history = new_history,
    created_at = os.date('%Y-%m-%d %H:%M:%S'),
    parent = chat.current_branch
  }
  
  storage.save_chats()
  return branch_id
end

-- Function to switch branch in current chat
function storage.switch_branch_in_current_chat(branch_id)
  local chat = storage.get_current_chat()
  if chat and chat.branches[branch_id] then
    chat.current_branch = branch_id
    return true
  end
  return false
end

-- Function to get current chat's branches
function storage.get_current_chat_branches()
  local chat = storage.get_current_chat()
  if chat then
    local branches = {}
    for id, branch in pairs(chat.branches) do
      table.insert(branches, {id = id, name = branch.name, created_at = branch.created_at})
    end
    return branches
  end
  return {}
end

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
  -- Determine if cmd is a string or table and handle accordingly
  local cmd_array
  local executable
  
  if type(cmd) == "string" then
    -- Split the command to check if the first part (executable) exists
    local cmd_parts = vim.split(cmd, " ", {trimempty = true})
    executable = cmd_parts[1]
    cmd_array = {executable, unpack(cmd_parts, 2)}
  elseif type(cmd) == "table" then
    cmd_array = cmd
    executable = cmd[1]
  else
    vim.notify("Invalid command type passed to execute_qwen_cmd_async", vim.log.levels.ERROR)
    return
  end
  
  -- Check if the executable exists (cross-platform)
  local success = false
  if vim.fn.executable(executable) == 1 then
    success = true
  end
  
  if not success then
    vim.notify("Qwen CLI executable not found: " .. executable .. ". Please install the qwen CLI or configure the correct path.", vim.log.levels.ERROR)
    return
  end

  vim.system(cmd_array, {text = true}, function(obj)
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

-- Function to branch current Qwen chat (DEPRECATED - use per-chat branches)
function M.branch_chat(name)
  vim.notify("This function is deprecated. Use per-chat branches with <leader>qb in chat window.", vim.log.levels.WARN)
  return M.create_branch_in_current_chat(name)
end

-- Function to list available chat branches (DEPRECATED - use per-chat branches)
function M.list_chat_branches()
  return storage.get_current_chat_branches()
end

-- Function to switch to a different chat branch (DEPRECATED - use per-chat branches)
function M.switch_chat_branch(name)
  vim.notify("This function is deprecated. Use per-chat branches with <leader>qB in chat window.", vim.log.levels.WARN)
  return M.switch_branch_in_current_chat()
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

-- Function to create chat selection window
local function create_chat_selection_window()
  -- Close any existing chat buffers before showing chat list
  for chat_id, buffers in pairs(config.chat_buffers) do
    if buffers and (buffers.left and vim.api.nvim_buf_is_valid(buffers.left) or buffers.right and vim.api.nvim_buf_is_valid(buffers.right)) then
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        local buf = vim.api.nvim_win_get_buf(win)
        if buf and ((buffers.left and buf == buffers.left) or (buffers.right and buf == buffers.right)) then
          pcall(vim.api.nvim_win_close, win, true) -- Use pcall to avoid errors if window already closed
        end
      end
    end
  end
  
  if config.chat_selection_buffer and type(config.chat_selection_buffer) == "number" and vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
    -- If buffer exists, just show it
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_get_buf(win) == config.chat_selection_buffer then
        vim.api.nvim_set_current_win(win)
        return
      end
    end
    -- Buffer exists but not visible, open it in a new window
    vim.cmd("botright split")
    vim.api.nvim_win_set_buf(0, config.chat_selection_buffer)
    return
  end
  
  -- Create new chat selection buffer
  config.chat_selection_buffer = vim.api.nvim_create_buf(false, true) -- not listed, scratch
  
  vim.api.nvim_buf_set_option(config.chat_selection_buffer, "buftype", "nofile")
  vim.api.nvim_buf_set_option(config.chat_selection_buffer, "bufhidden", "hide")
  vim.api.nvim_buf_set_option(config.chat_selection_buffer, "swapfile", false)
  vim.api.nvim_buf_set_option(config.chat_selection_buffer, "modifiable", true)
  vim.api.nvim_buf_set_option(config.chat_selection_buffer, "filetype", "qwen_chats")
  
  -- Open in a new window
  vim.cmd("botright 20vsplit")
  vim.api.nvim_win_set_buf(0, config.chat_selection_buffer)
  vim.cmd("setlocal wrap")
  vim.cmd("setlocal linebreak")
  vim.cmd("setlocal nospell")
  vim.cmd("setlocal cursorline") -- Highlight current line
  
  -- Add buffer mappings for chat selection
  vim.api.nvim_buf_set_keymap(config.chat_selection_buffer, 'n', '<CR>', '<Cmd>lua require("qwen_code").select_chat_from_list()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Select chat from list"
  })
  
  vim.api.nvim_buf_set_keymap(config.chat_selection_buffer, 'n', 'd', '<Cmd>lua require("qwen_code").delete_chat_from_list()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Delete selected chat"
  })
  
  vim.api.nvim_buf_set_keymap(config.chat_selection_buffer, 'n', 'n', '<Cmd>lua require("qwen_code").create_new_chat_from_list()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Create new chat"
  })
  
  vim.api.nvim_buf_set_keymap(config.chat_selection_buffer, 'n', 'q', '<Cmd>close<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Close chat selection window"
  })
  
  -- Display chat list
  M.display_chat_list()
end

-- Function to display chat list in selection buffer
function M.display_chat_list()
  if not config.chat_selection_buffer or type(config.chat_selection_buffer) ~= "number" or not vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
    return
  end
  
  local lines = {"# Qwen Chats", ""}
  local chats = storage.get_chat_list()
  
  for i, chat in ipairs(chats) do
    local marker = " "
    if config.current_chat_id == chat.id then
      marker = "*"
    end
    table.insert(lines, string.format("%s %d. %s [%s]", marker, i, chat.name, chat.id:sub(1, 8)))
  end
  
  if #chats == 0 then
    table.insert(lines, "No chats available. Press 'n' to create a new chat.")
  end
  
  vim.api.nvim_buf_set_option(config.chat_selection_buffer, "modifiable", true)
  vim.api.nvim_buf_set_lines(config.chat_selection_buffer, 0, -1, false, lines)
  vim.api.nvim_buf_set_option(config.chat_selection_buffer, "modifiable", false)
end

-- Function to select chat from list
function M.select_chat_from_list()
  if not config.chat_selection_buffer or type(config.chat_selection_buffer) ~= "number" or not vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
    vim.notify("Chat selection buffer not available", vim.log.levels.ERROR)
    return
  end
  
  local current_line = vim.api.nvim_win_get_cursor(0)[1]
  local lines = vim.api.nvim_buf_get_lines(config.chat_selection_buffer, 0, -1, false)
  
  if current_line > 2 and current_line <= #lines then -- Skip header lines
    local line_content = lines[current_line]
    local chats = storage.get_chat_list()
    
    if current_line - 2 <= #chats then
      local chat = chats[current_line - 2]
      if chat then
        storage.switch_chat(chat.id)
        vim.notify("Switched to chat: " .. chat.name, vim.log.levels.INFO)
        
        -- Update the display to show the selection
        M.display_chat_list()
        
        -- Close the selection window
        if vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
          vim.cmd("close")
          config.chat_selection_buffer = nil -- Clear the buffer reference
        end
        
        -- Open the chat in two-column UI
        config.current_chat_id = chat.id
        M.create_chat_buffer_with_layout(chat.id)
      end
    end
  end
end

-- Function to delete chat from list
function M.delete_chat_from_list()
  if not config.chat_selection_buffer or type(config.chat_selection_buffer) ~= "number" or not vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
    vim.notify("Chat selection buffer not available", vim.log.levels.ERROR)
    return
  end
  
  local current_line = vim.api.nvim_win_get_cursor(0)[1]
  local lines = vim.api.nvim_buf_get_lines(config.chat_selection_buffer, 0, -1, false)
  
  if current_line > 2 and current_line <= #lines then -- Skip header lines
    local line_content = lines[current_line]
    local chats = storage.get_chat_list()
    
    if current_line - 2 <= #chats then
      local chat = chats[current_line - 2]
      if chat then
        -- Confirm deletion
        local choice = vim.fn.confirm("Delete chat '" .. chat.name .. "'?", "&Yes\n&No", 2)
        if choice == 1 then
          if storage.delete_chat(chat.id) then
            vim.notify("Chat deleted: " .. chat.name, vim.log.levels.INFO)
            M.display_chat_list()
          else
            vim.notify("Failed to delete chat: " .. chat.name, vim.log.levels.ERROR)
          end
        end
      end
    end
  end
end

-- Function to create new chat from list
function M.create_new_chat_from_list()
  -- Prompt for chat name
  local chat_name = vim.fn.input("Enter chat name: ", "New Chat " .. os.date("%Y-%m-%d %H:%M:%S"))
  if chat_name ~= "" then
    local chat_id = storage.create_chat(chat_name)
    if chat_id then
      vim.notify("Created new chat: " .. chat_name, vim.log.levels.INFO)
      
      -- Update the display to show the new chat
      M.display_chat_list()
      
      -- Close the selection window and open the new chat in two-column UI
      if config.chat_selection_buffer and type(config.chat_selection_buffer) == "number" and vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
        vim.cmd("close")
        config.chat_selection_buffer = nil -- Clear the buffer reference
      end
      
      -- Set the new chat as current and open in two-column UI
      config.current_chat_id = chat_id
      M.create_chat_buffer_with_layout(chat_id)
    else
      vim.notify("Failed to create chat: " .. chat_name, vim.log.levels.ERROR)
    end
  end
end

-- OLD FUNCTION REMOVED - REPLACED BY 2-COLUMN SYSTEM
-- Function to create custom chat buffer UI
-- This function is deprecated in favor of the 2-column system
-- Use create_chat_buffer_with_layout() instead

-- OLD FUNCTION REMOVED - REPLACED BY 2-COLUMN SYSTEM
-- Function to display chat history in custom buffer
-- This function is deprecated in favor of the 2-column system
-- Use M.display_chat_conversations() and M.display_conversation_response() instead

-- Function to capture and store current file state before a conversation
local function capture_file_state_before_conversation(chat_id)
  -- In a real implementation, this would store the current file state
  -- associated with the chat for later diff comparison
  local chat = config.chats[chat_id]
  if chat then
    if not chat.file_states then
      chat.file_states = {}
    end
    
    -- Store a timestamp reference for the current file state
    local state_id = os.date("%Y%m%d_%H%M%S") .. "_" .. math.random(1000, 9999)
    chat.file_states[state_id] = {
      timestamp = os.date('%Y-%m-%d %H:%M:%S'),
      -- In a real implementation, we would store actual file contents here
    }
    return state_id
  end
  return nil
end

-- Function to add message to current chat history
local function add_to_current_chat_history(prompt, response)
  -- Capture file state before the conversation
  local state_before = capture_file_state_before_conversation(config.current_chat_id)
  
  -- Add message to the current chat's history
  local message_id = storage.add_message_to_current_chat(prompt, response)
  
  -- For the new 2-column UI, we need to update the left column to show the new conversation
  if config.current_chat_id and config.chat_buffers[config.current_chat_id] then
    M.display_chat_conversations(config.current_chat_id)
  end
  
  return message_id
end

-- Function to create a new branch in the current chat
function M.create_branch_in_current_chat()
  local chat = storage.get_current_chat()
  if not chat then
    vim.notify("No active chat to create branch in", vim.log.levels.WARN)
    return
  end
  
  local branch_name = vim.fn.input("Enter branch name: ", "Branch " .. os.date("%H:%M:%S"))
  if branch_name ~= "" then
    local branch_id = storage.create_branch_in_current_chat(branch_name)
    if branch_id then
      vim.notify("Created new branch: " .. branch_name, vim.log.levels.INFO)
      M.display_chat_history() -- Refresh display to show new branch
    else
      vim.notify("Failed to create branch: " .. branch_name, vim.log.levels.ERROR)
    end
  end
end

-- Function to switch branch in current chat
function M.switch_branch_in_current_chat()
  local chat = storage.get_current_chat()
  if not chat then
    vim.notify("No active chat to switch branch in", vim.log.levels.WARN)
    return
  end
  
  local branches = storage.get_current_chat_branches()
  if #branches == 0 then
    vim.notify("No branches available in current chat", vim.log.levels.INFO)
    return
  end
  
  -- Create a selection list
  local branch_list = {}
  local branch_ids = {}
  for i, branch in ipairs(branches) do
    table.insert(branch_list, string.format("%d. %s", i, branch.name))
    table.insert(branch_ids, branch.id)
  end
  
  vim.ui.select(branch_list, {
    prompt = "Select branch to switch to:"
  }, function(choice, idx)
    if choice and idx then
      local selected_branch_id = branch_ids[idx]
      if storage.switch_branch_in_current_chat(selected_branch_id) then
        vim.notify("Switched to branch: " .. branches[idx].name, vim.log.levels.INFO)
        M.display_chat_history() -- Refresh display to show new branch
      end
    end
  end)
end

-- Function to create a new chat buffer with 2-column layout and input window
function M.create_chat_buffer_with_layout(chat_id)
  -- Create the left column (conversation list)
  local left_buf = vim.api.nvim_create_buf(false, true) -- not listed, scratch
  
  vim.api.nvim_buf_set_option(left_buf, "buftype", "nofile")
  vim.api.nvim_buf_set_option(left_buf, "bufhidden", "hide")
  vim.api.nvim_buf_set_option(left_buf, "swapfile", false)
  vim.api.nvim_buf_set_option(left_buf, "modifiable", false)
  vim.api.nvim_buf_set_option(left_buf, "filetype", "qwen_chat_list")
  
  -- Create the right column (content display)
  local right_buf = vim.api.nvim_create_buf(false, true) -- not listed, scratch
  
  vim.api.nvim_buf_set_option(right_buf, "buftype", "nofile")
  vim.api.nvim_buf_set_option(right_buf, "bufhidden", "hide")
  vim.api.nvim_buf_set_option(right_buf, "swapfile", false)
  vim.api.nvim_buf_set_option(right_buf, "modifiable", true)  -- Users can edit content
  vim.api.nvim_buf_set_option(right_buf, "filetype", "qwen_chat_content")
  
  -- Create the bottom input window
  local input_buf = vim.api.nvim_create_buf(false, true) -- not listed, scratch
  
  vim.api.nvim_buf_set_option(input_buf, "buftype", "prompt")
  vim.api.nvim_buf_set_option(input_buf, "bufhidden", "hide")
  vim.api.nvim_buf_set_option(input_buf, "swapfile", false)
  vim.api.nvim_buf_set_option(input_buf, "modifiable", true)
  vim.api.nvim_buf_set_option(input_buf, "filetype", "qwen_input")
  
  -- Create a new tabpage for the chat
  vim.cmd("tabnew")
  
  -- First create the left and right panels side by side
  vim.cmd("botright 30vsplit")
  vim.api.nvim_win_set_buf(0, left_buf)
  
  vim.cmd("vertical resize 30")
  vim.cmd("vsplit")
  vim.api.nvim_win_set_buf(0, right_buf)
  vim.cmd("vertical resize 50")
  
  -- Now split the entire layout horizontally to add the input window at the bottom
  vim.cmd("wincmd t")  -- Go to the top-left window
  vim.cmd("wincmd J")  -- Move current window to the bottom (this combines the top area with input area)
  
  -- Now we need to create the bottom input window
  vim.cmd("botright 3split")  -- Create a 3-line bottom split for input
  vim.api.nvim_win_set_buf(0, input_buf)
  
  -- Store buffer references
  config.chat_buffers[chat_id] = {
    left = left_buf,
    right = right_buf,
    input = input_buf
  }
  
  -- Set keymaps for left column
  vim.api.nvim_buf_set_keymap(left_buf, 'n', '<CR>', '<Cmd>lua require("qwen_code").select_conversation_from_left_column()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Select conversation from left column"
  })
  
  vim.api.nvim_buf_set_keymap(left_buf, 'n', 'q', '<Cmd>close<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Close chat window"
  })
  
  -- Add buffer mappings for chat and branch management
  vim.api.nvim_buf_set_keymap(right_buf, 'n', '<leader>qn', '<Cmd>lua require("qwen_code").switch_to_chat_list()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Switch to chat list"
  })
  
  vim.api.nvim_buf_set_keymap(right_buf, 'n', '<leader>qb', '<Cmd>lua require("qwen_code").create_branch_in_current_chat()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Create new branch in current chat"
  })
  
  vim.api.nvim_buf_set_keymap(right_buf, 'n', '<leader>qB', '<Cmd>lua require("qwen_code").switch_branch_in_current_chat()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Switch branch in current chat"
  })
  
  -- Add buffer mappings for input window
  vim.api.nvim_buf_set_keymap(input_buf, 'n', '<CR>', '<Cmd>lua require("qwen_code").send_input_from_bottom_window()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Send input from bottom window"
  })
  
  vim.api.nvim_buf_set_keymap(input_buf, 'i', '<CR>', '<C-o>:lua require("qwen_code").send_input_from_bottom_window()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Send input from bottom window"
  })
  
  vim.api.nvim_buf_set_keymap(input_buf, 'n', '<C-c>', '<Cmd>lua vim.api.nvim_buf_set_lines(0, 0, -1, false, {""})<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Clear input window"
  })
  
  -- Load initial content
  M.display_chat_conversations(chat_id)
  
  -- Initialize the input buffer with a prompt
  vim.api.nvim_buf_set_lines(input_buf, 0, -1, false, {"Enter your prompt here..."})
  vim.api.nvim_buf_call(input_buf, function()
    vim.cmd("startinsert")
  end)
  
  return left_buf, right_buf, input_buf
end

-- Function to display chat conversations in left column
function M.display_chat_conversations(chat_id)
  local chat = config.chats[chat_id]
  if not chat then return end
  
  local buffers = config.chat_buffers[chat_id]
  if not buffers or not vim.api.nvim_buf_is_valid(buffers.left) then return end
  
  local lines = {"# " .. chat.name, ""}
  
  -- Get the current branch to display conversations from
  local branch_id = config.current_branch_id or chat.current_branch or "main"
  local branch = chat.branches[branch_id]
  if not branch then return end
  
  -- Add conversation previews to the left column
  for i, msg in ipairs(branch.history) do
    -- Extract first few words of the prompt for display
    -- Replace any newlines with spaces to prevent buffer line errors
    local clean_prompt = string.gsub(msg.prompt, "\n", " ")
    local preview = clean_prompt:sub(1, 50)  -- Take first 50 characters
    if #clean_prompt > 50 then
      preview = preview .. "..."
    end
    
    table.insert(lines, string.format("[%d] %s", i, preview))
  end
  
  if #branch.history == 0 then
    table.insert(lines, "No conversations yet")
  end
  
  vim.api.nvim_buf_set_option(buffers.left, "modifiable", true)
  vim.api.nvim_buf_set_lines(buffers.left, 0, -1, false, lines)
  vim.api.nvim_buf_set_option(buffers.left, "modifiable", false)
end

-- Function to select conversation from left column
function M.select_conversation_from_left_column()
  local chat_id = config.current_chat_id
  if not chat_id then
    vim.notify("No active chat", vim.log.levels.WARN)
    return
  end
  
  local chat = config.chats[chat_id]
  if not chat then return end
  
  local buffers = config.chat_buffers[chat_id]
  if not buffers or not vim.api.nvim_buf_is_valid(buffers.left) then return end
  
  local current_line = vim.api.nvim_win_get_cursor(0)[1]
  local lines = vim.api.nvim_buf_get_lines(buffers.left, 0, -1, false)
  
  -- Skip header lines and find the selected conversation
  if current_line > 2 then  -- Skip "# Chat Name" and blank line
    local line_content = lines[current_line]
    local conv_num = line_content:match("%[([%d]+)%]")
    
    if conv_num then
      local idx = tonumber(conv_num)
      local branch_id = config.current_branch_id or chat.current_branch or "main"
      local branch = chat.branches[branch_id]
      
      if branch and branch.history[idx] then
        local selected_msg = branch.history[idx]
        M.display_conversation_response(chat_id, idx, selected_msg)
      end
    end
  end
end

-- Function to display conversation response in right column
function M.display_conversation_response(chat_id, index, message)
  local chat = config.chats[chat_id]
  if not chat then return end
  
  local buffers = config.chat_buffers[chat_id]
  if not buffers or not vim.api.nvim_buf_is_valid(buffers.right) then return end
  
  local lines = {"# Conversation " .. index, ""}
  table.insert(lines, "> " .. message.prompt)
  table.insert(lines, "")
  table.insert(lines, message.response)
  table.insert(lines, "")
  
  -- Check if there's any diff from this interaction to display
  local diff_output = get_diff_for_conversation(chat_id, index, message)
  if diff_output and diff_output ~= "" then
    table.insert(lines, "# File Changes:")
    table.insert(lines, "")
    for line in diff_output:gmatch("[^\r\n]+") do
      table.insert(lines, line)
    end
    table.insert(lines, "")
  end
  
  vim.api.nvim_buf_set_option(buffers.right, "modifiable", true)
  vim.api.nvim_buf_set_lines(buffers.right, 0, -1, false, lines)
  vim.api.nvim_buf_set_option(buffers.right, "modifiable", true)  -- Keep modifiable for user edits
end

-- Function to store diff after a conversation
local function store_diff_after_conversation(chat_id, conversation_index, diff_output)
  local chat = config.chats[chat_id]
  if chat and chat.branches[chat.current_branch] then
    local branch = chat.branches[chat.current_branch]
    if branch.history[conversation_index] then
      branch.history[conversation_index].diff = diff_output
    end
  end
end

-- Function to send input from bottom window
function M.send_input_from_bottom_window()
  -- Find the current chat ID that corresponds to the active input window
  local current_input_buf = vim.api.nvim_get_current_buf()
  local chat_id = nil
  
  for id, buffers in pairs(config.chat_buffers) do
    if buffers.input == current_input_buf then
      chat_id = id
      break
    end
  end
  
  if not chat_id then
    vim.notify("No active chat found for input", vim.log.levels.ERROR)
    return
  end
  
  -- Get the input text
  local lines = vim.api.nvim_buf_get_lines(current_input_buf, 0, -1, false)
  local input_text = table.concat(lines, "\n"):gsub("^%s+", ""):gsub("%s+$", "") -- trim
  
  if input_text == "" or input_text == "Enter your prompt here..." then
    vim.notify("Please enter a valid prompt", vim.log.levels.WARN)
    return
  end
  
  -- Clear the input buffer
  vim.api.nvim_buf_set_lines(current_input_buf, 0, -1, false, {""})
  
  -- Add the prompt to the chat history
  local msg_index = add_to_current_chat_history(input_text, "Processing...")
  
  -- Execute the qwen CLI prompt command asynchronously
  -- Build command as a table to avoid shell parsing issues
  local cmd = {config.qwen_cli_path, "prompt", input_text}
  execute_qwen_cmd_async(cmd, function(output)
    -- Update the response for the conversation
    local chat = storage.get_current_chat()
    if chat then
      local branch = chat.branches[chat.current_branch]
      if branch and branch.history[msg_index] then
        local last_msg = branch.history[msg_index]
        if last_msg.prompt == input_text then
          last_msg.response = output or "No response received"
          
          -- Get diff after the interaction
          execute_qwen_cmd_async(config.qwen_cli_path .. " diff", function(diff_output)
            if diff_output then
              last_msg.diff = diff_output
              store_diff_after_conversation(config.current_chat_id, msg_index, diff_output)
            end
            
            storage.save_chats()  -- Save the updated response and diff
            -- Update the left column to reflect the updated conversation
            if config.chat_buffers[config.current_chat_id] then
              M.display_chat_conversations(config.current_chat_id)
            end
          end)
        end
      end
    end
  end)
end

-- Helper function to get diff for a specific conversation
local function get_diff_for_conversation(chat_id, index, message)
  -- Return the diff stored with this conversation if it exists
  local chat = config.chats[chat_id]
  if chat and chat.branches[chat.current_branch] then
    local branch = chat.branches[chat.current_branch]
    if branch.history[index] and branch.history[index].diff then
      return branch.history[index].diff
    end
  end
  return ""
end

-- Function to switch to chat list window
function M.switch_to_chat_list()
  -- Close all chat buffers
  for chat_id, buffers in pairs(config.chat_buffers) do
    if buffers and buffers.left and vim.api.nvim_buf_is_valid(buffers.left) then
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        local buf = vim.api.nvim_win_get_buf(win)
        if buf == buffers.left or buf == buffers.right then
          pcall(vim.api.nvim_win_close, win, true) -- Use pcall to avoid errors if window already closed
        end
      end
    end
  end
  
  -- Open the chat selection window
  create_chat_selection_window()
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
  -- Add user prompt to current chat history with temporary response
  local msg_index = add_to_current_chat_history(prompt, "Processing...")
  
  -- Execute the qwen CLI prompt command asynchronously
  local cmd = {config.qwen_cli_path, "prompt", prompt}
  execute_qwen_cmd_async(cmd, function(output)
    -- Update the last entry in current chat history with the actual response
    local chat = storage.get_current_chat()
    if chat then
      local branch = chat.branches[chat.current_branch]
      if branch and #branch.history > 0 then
        local last_msg = branch.history[#branch.history]
        if last_msg.prompt == prompt then
          last_msg.response = output or "No response received"
          
          -- Get diff after the interaction
          execute_qwen_cmd_async(config.qwen_cli_path .. " diff", function(diff_output)
            if diff_output then
              last_msg.diff = diff_output
              store_diff_after_conversation(config.current_chat_id, #branch.history, diff_output)
            end
            
            storage.save_chats()  -- Save the updated response and diff
            -- Update the left column to reflect the updated conversation
            if config.chat_buffers[config.current_chat_id] then
              M.display_chat_conversations(config.current_chat_id)
            end
          end)
        end
      end
    end
  end)
end

-- Function to toggle invisible mode chat UI
function M.toggle_invisible_chat()
  if config.invisible_mode then
    -- Ensure we have a current chat
    if not config.current_chat_id then
      if next(config.chats) == nil then
        storage.create_chat("Default Chat")
      end
      -- Set the first available chat as current
      for chat_id, _ in pairs(config.chats) do
        config.current_chat_id = chat_id
        break
      end
    end
    
    if config.current_chat_id then
      -- Create the two-column chat UI
      M.create_chat_buffer_with_layout(config.current_chat_id)
    else
      vim.notify("No chat available", vim.log.levels.WARN)
    end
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
    -- Ensure we have a current chat
    if not storage.get_current_chat() then
      storage.create_chat("Default Chat")
    end
    create_input_buffer()
  else
    vim.notify("Invisible mode is not enabled. Use :QwenSetup with invisible_mode=true", vim.log.levels.WARN)
  end
end

-- Function to toggle terminal window with Qwen chat
local qwen_terminal_buf = nil

-- Function to toggle terminal window with Qwen chat
local qwen_terminal_buf = nil

function M.toggle_qwen_chat()
  if config.invisible_mode then
    -- Ensure persistent data is loaded and a chat exists
    if next(config.chats) == nil then
      storage.create_chat("Default Chat")
    end
    
    -- Make sure we have a current chat selected
    if not config.current_chat_id then
      -- Select the first available chat if none is selected
      for chat_id, _ in pairs(config.chats) do
        config.current_chat_id = chat_id
        break
      end
    end
    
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
  
  -- Load persistent chat data
  storage.load_chats()
  
  -- If no chats exist, create a default one
  if next(config.chats) == nil then
    storage.create_chat("Default Chat")
  end
  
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
      vim.keymap.set("n", "<leader>qc", M.create_new_chat_from_list, { desc = "Qwen Code: Create new chat" })
      vim.keymap.set("n", "<leader>ql", M.switch_to_chat_list, { desc = "Qwen Code: Switch to chat list" })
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
  vim.api.nvim_create_user_command("QwenChatList", function(opts)
    create_chat_selection_window()
  end, { desc = "Qwen Code: Show chat list" })
  vim.api.nvim_create_user_command("QwenNewChat", function(opts)
    if opts.args and opts.args ~= "" then
      local chat_id = storage.create_chat(opts.args)
      vim.notify("Created new chat: " .. opts.args, vim.log.levels.INFO)
      
      -- If in invisible mode, open the new chat in the two-column UI
      if config.invisible_mode then
        config.current_chat_id = chat_id
        create_chat_buffer_with_layout(chat_id)
      end
    else
      M.create_new_chat_from_list()
    end
  end, { nargs = "?", desc = "Qwen Code: Create new chat" })
  
  -- New command to open current chat in two-column UI
  vim.api.nvim_create_user_command("QwenOpenChat", function(opts)
    if config.current_chat_id then
      M.create_chat_buffer_with_layout(config.current_chat_id)
    else
      vim.notify("No active chat. Create a new chat first.", vim.log.levels.WARN)
    end
  end, { desc = "Qwen Code: Open current chat in two-column UI" })
  
  -- Command to create a new branch in the current chat
  vim.api.nvim_create_user_command("QwenNewBranch", function(opts)
    local branch_name = opts.args ~= "" and opts.args or nil
    if config.current_chat_id then
      local branch_id = storage.create_branch_in_current_chat(branch_name)
      if branch_id then
        vim.notify("Created new branch in current chat", vim.log.levels.INFO)
      else
        vim.notify("Failed to create branch", vim.log.levels.ERROR)
      end
    else
      vim.notify("No active chat to create branch in", vim.log.levels.WARN)
    end
  end, { nargs = "?", desc = "Qwen Code: Create new branch in current chat" })
  
  -- Command to list branches in current chat
  vim.api.nvim_create_user_command("QwenListBranches", function(opts)
    if config.current_chat_id then
      local branches = storage.get_current_chat_branches()
      if #branches > 0 then
        local branch_list = {}
        for _, branch in ipairs(branches) do
          table.insert(branch_list, branch.name .. " (" .. branch.id:sub(1, 8) .. ")")
        end
        print("Branches in current chat:")
        for _, branch_info in ipairs(branch_list) do
          print("- " .. branch_info)
        end
      else
        print("No branches in current chat")
      end
    else
      vim.notify("No active chat", vim.log.levels.WARN)
    end
  end, { desc = "Qwen Code: List branches in current chat" })
end

return M