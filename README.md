# Qwen Code Neovim Plugin

A Neovim plugin that integrates the Qwen Code CLI workflow into your editing experience.

## Features

- **View and Edit File Diffs**: See changes made by Qwen Code and manually edit them
- **Checkpoints**: Create and restore to checkpoints for your work
- **Visual Selection to Qwen Prompt**: Send selected code to Qwen with user edits
- **Chat Branching**: Branch and switch between different Qwen chat sessions

## Installation

### Using lazy.nvim

```lua
{
  'your-username/qwen_code.nvim',
  config = function()
    require('qwen_code').setup({
      qwen_cli_path = 'qwen',  -- Path to the qwen CLI command
      disable_keymaps = false, -- Set to true to disable default keymaps
    })
  end
}
```

### Using packer.nvim

```lua
use {
  'your-username/qwen_code.nvim',
  config = function()
    require('qwen_code').setup({
      qwen_cli_path = 'qwen',
      disable_keymaps = false,
    })
  end
}
```

## Key Mappings

| Mode | Key | Description |
|------|-----|-------------|
| Normal | `<leader>qd` | View file diffs from Qwen Code |
| Normal | `<leader>qc` | Create a checkpoint |
| Normal | `<leader>qr` | Restore from a checkpoint |
| Visual | `<leader>qp` | Send visual selection to Qwen prompt with user edits |
| Normal | `<leader>qb` | Branch current Qwen chat |
| Normal | `<leader>qs` | Switch to a different Qwen chat branch |

## Commands

| Command | Description | Arguments |
|---------|-------------|-----------|
| `:QwenDiff` | View file diffs | None |
| `:QwenCheckpoint [name]` | Create a checkpoint | Optional name |
| `:QwenRestore [name]` | Restore from a checkpoint | Optional name |
| `:QwenBranch [name]` | Create a new chat branch | Optional name |
| `:QwenBranchFrom [checkpointName]` | Create a new branch from a checkpoint | Optional checkpoint name |
| `:QwenSelectBranch [branchName]` | Select and switch to a chat branch | Optional branch name |
| `:QwenSwitch [name]` | Switch to a chat branch | Optional name |

## Usage Examples

### View and Edit File Diffs

Run `:QwenDiff` or press `<leader>qd` to see all file changes made by Qwen Code in a new split window. You can see the differences in a diff view and manually edit them if needed.

### Create and Restore Checkpoints

1. Use `:QwenCheckpoint` or `<leader>qc` to create a checkpoint with an auto-generated name
2. Use `:QwenCheckpoint my-work` to create a named checkpoint
3. Use `:QwenRestore` or `<leader>qr` to restore from the latest checkpoint
4. Use `:QwenRestore my-work` to restore from a named checkpoint

### Send Visual Selection to Qwen Prompt

1. Select code in visual mode
2. Press `<leader>qp` to open an editable scratch buffer with your selection
3. Edit the content as needed
4. Run `:SendToQwen` to send the edited content to Qwen CLI

### Branch Qwen Chat Sessions

1. Use `:QwenBranch` or `<leader>qb` to create a new chat branch
2. Use `:QwenSwitch` or `<leader>qs` to switch between different chat branches
3. This allows you to work on different aspects of a project simultaneously

## Configuration

The plugin can be configured by passing options to the setup function:

```lua
require('qwen_code').setup({
  qwen_cli_path = 'qwen',      -- Default: 'qwen'
  disable_keymaps = false,     -- Default: false
})
```

## Requirements

- Neovim >= 0.7.0
- Qwen Code CLI installed and available in your PATH

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.