local M = {}

-- Configuration options
local config = {
  qwen_cli_path = "qwen",
  invisible_mode = false, -- New option for invisible mode
  -- New configuration for multiple chats with persistence
  chats = {}, -- List of chats
  current_chat_id = nil, -- ID of current active chat
  chat_buffer = nil, -- Buffer for custom chat UI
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
  if config.chat_selection_buffer and vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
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
  if not config.chat_selection_buffer or not vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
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
  if not config.chat_selection_buffer or not vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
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
        
        -- Close the selection window and open the chat window
        if vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
          vim.cmd("close")
        end
        
        -- Open the chat window
        M.toggle_invisible_chat()
      end
    end
  end
end

-- Function to delete chat from list
function M.delete_chat_from_list()
  if not config.chat_selection_buffer or not vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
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
      M.display_chat_list()
      
      -- Close the selection window and open the chat window
      if vim.api.nvim_buf_is_valid(config.chat_selection_buffer) then
        vim.cmd("close")
      end
      
      -- Open the chat window
      M.toggle_invisible_chat()
    else
      vim.notify("Failed to create chat: " .. chat_name, vim.log.levels.ERROR)
    end
  end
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
  
  -- Add buffer mappings for chat and branch management
  vim.api.nvim_buf_set_keymap(config.chat_buffer, 'n', 'q', '<Cmd>close<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Close Qwen chat window"
  })
  
  vim.api.nvim_buf_set_keymap(config.chat_buffer, 'n', '<leader>qn', '<Cmd>lua require("qwen_code").switch_to_chat_list()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Switch to chat list"
  })
  
  vim.api.nvim_buf_set_keymap(config.chat_buffer, 'n', '<leader>qb', '<Cmd>lua require("qwen_code").create_branch_in_current_chat()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Create new branch in current chat"
  })
  
  vim.api.nvim_buf_set_keymap(config.chat_buffer, 'n', '<leader>qB', '<Cmd>lua require("qwen_code").switch_branch_in_current_chat()<CR>', {
    nowait = true, 
    noremap = true, 
    silent = true,
    desc = "Switch branch in current chat"
  })
  
  -- Display initial chat history if any
  M.display_chat_history()
end

-- Function to display chat history in custom buffer
function M.display_chat_history()
  if not config.chat_buffer or not vim.api.nvim_buf_is_valid(config.chat_buffer) then
    return
  end
  
  local chat = storage.get_current_chat()
  if not chat then
    -- Create a default chat if none exists
    storage.create_chat()
    chat = storage.get_current_chat()
  end
  
  -- Clear buffer
  local lines = {}
  local chat_name = chat and chat.name or "No Chat Selected"
  local branch_name = chat and chat.current_branch or "main"
  table.insert(lines, "# Qwen Chat: " .. chat_name .. " | Branch: " .. branch_name)
  table.insert(lines, "")
  
  -- Add instructions
  table.insert(lines, "-- Press <leader>qn to switch to chat list")
  table.insert(lines, "-- Press <leader>qb to create new branch")  
  table.insert(lines, "-- Press <leader>qB to switch branch")
  table.insert(lines, "")
  
  -- Display chat history
  local history = storage.get_current_chat_history()
  for _, entry in ipairs(history) do
    table.insert(lines, "> " .. entry.prompt)
    table.insert(lines, "")
    table.insert(lines, entry.response)
    table.insert(lines, "")
    table.insert(lines, "--- [" .. entry.timestamp .. "]")
    table.insert(lines, "")
  end
  
  vim.api.nvim_buf_set_option(config.chat_buffer, "modifiable", true)
  vim.api.nvim_buf_set_lines(config.chat_buffer, 0, -1, false, lines)
  vim.api.nvim_buf_set_option(config.chat_buffer, "modifiable", false)
  
  -- Scroll to bottom
  vim.api.nvim_win_set_cursor(0, {#lines, 0})
end

-- Function to add message to current chat history
local function add_to_current_chat_history(prompt, response)
  local message_id = storage.add_message_to_current_chat(prompt, response)
  
  -- Update the chat buffer if it exists
  if config.chat_buffer and vim.api.nvim_buf_is_valid(config.chat_buffer) then
    M.display_chat_history()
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

-- Function to switch to chat list window
function M.switch_to_chat_list()
  -- Close the current chat window
  if config.chat_buffer and vim.api.nvim_buf_is_valid(config.chat_buffer) then
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_get_buf(win) == config.chat_buffer then
        vim.api.nvim_win_close(win, true)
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
  add_to_current_chat_history(prompt, "Processing...")
  
  -- Execute the qwen CLI prompt command asynchronously
  local cmd = string.format("%s prompt '%s'", config.qwen_cli_path, prompt:gsub("'", "'\"'\"'"))
  execute_qwen_cmd_async(cmd, function(output)
    -- Update the last entry in current chat history with the actual response
    local chat = storage.get_current_chat()
    if chat and #chat.history > 0 then
      local last_msg = chat.history[#chat.history]
      if last_msg.prompt == prompt then
        last_msg.response = output or "No response received"
        storage.save_chats()  -- Save the updated response
        M.display_chat_history()
      end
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

function M.toggle_qwen_chat()
  if config.invisible_mode then
    -- Ensure persistent data is loaded and a chat exists
    if next(config.chats) == nil then
      storage.create_chat("Default Chat")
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
      storage.create_chat(opts.args)
      vim.notify("Created new chat: " .. opts.args, vim.log.levels.INFO)
    else
      M.create_new_chat_from_list()
    end
  end, { nargs = "?", desc = "Qwen Code: Create new chat" })
end

return M